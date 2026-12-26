# Online tables

The default service runs casual games. The [ranked integration and review checklist](RANKED.md) describe the isolated ranked build, its rating rules and the services still required for public use.

## Casual relay

Table I matches **four players who chose the same game and map**. For Crest the first seat simulates the physics and scores the game. The relay assigns seats and checks the sender on each message. A dishonest host can still influence a casual Crest result. For Riichi East the service deals the tiles, validates each decision, keeps the other hands private and calculates the payments. Neither game uses ranked balances or ratings here.

## Test on a Mac

Run these commands from the repository root with Go 1.24 or newer and the usual game build tools. The relay uses the pinned [coder/websocket](https://github.com/coder/websocket) module. The game uses Foundation on both Apple platforms.

```sh
(cd server && go mod verify && go vet ./... && go test -race ./... && go build -o ../build/relay .)
scripts/build.sh test
scripts/replay.py --relay --bilingual --rematch
scripts/replay.py --relay --second --bilingual --rematch --leave
scripts/replay.py --relay-loss
```

Each replay runs its own process on a random loopback port and starts hidden game windows. The first two runs check practice, clean setup, all four seats, cancellations, totals and rematch. The third stops the service during matchmaking and verifies that practice and leaving the table still work. The client harness permits plain WebSockets only on IPv4 loopback. Go tests exercise WSS with the standard test server's local TLS fixture.

## Configure the game

Use the same public endpoint for all four clients. Release builds require `wss` with normal system trust and the path `/shards/v1/play`. Use a URL without user information, query strings or fragments. The endpoint is public build metadata. Keep secrets out of it.

```sh
export SHARDS_ONLINE_URL=wss://game.example.org/shards/v1/play
scripts/build.sh
scripts/ios.sh unsigned
```

The Mac bundle and iOS app store the endpoint in `ShardsOnlineURL`. When launching an executable directly, the environment takes precedence. Route `/shards/v1/account/` and `/shards/v1/ranked` to the [private account and ranked service](RANKED.md). A casual relay alone cannot sign a player in.

Sign in at the door before joining either table. Table II supports LAN Crest (2–4 players) and LAN Riichi East (4 players) via Bonjour discovery and nine-digit table codes. If the online service is busy or unreachable, Crest players can still practise. To rejoin the queue, leave and choose Casual again.

### External account seat lookup

Only `-accounts-socket` exposes `POST /shards/v1/account/active`. An external client with an existing play session sends its bearer in the authorization header and an empty JSON object (`{}`) with content type `application/json`. The authority verifies the session. The relay returns the caller’s live seat, for example `{"active":{"match":53,"layout":1,"role":2}}`, or `{}` if none is available. The client can then resume over the ranked WebSocket. The lookup never issues or returns credentials.

The relay allows four simultaneous lookups, a 128-byte body and a 4,096-byte authorization header. A rejected session returns HTTP 401. A busy relay returns 429 and an unavailable authority returns 503. Sign-in and session renewal remain with the external authority.

## Operations

Run `server/package.sh` to produce a Linux amd64 Docker build context under `build/`. With the game build dependencies already prepared, it packages the relay, the native referee, a scratch Dockerfile, checksums and license notices. No registry or daemon is required to prepare it.

The standalone binary defaults to `127.0.0.1:17861`. The container listens on port 17861 in its own namespace. Connect it only to a private proxy network, without a published host port. Use a non-root user, read-only filesystem, no capabilities and a bounded CPU and memory allowance. Only the proxy needs a public TLS listener. Keep the internal `GET /healthz` check private. It should return 204.

The following handler is exclusively for the casual service. See the [separate player routes](RANKED.md) before enabling game accounts. Place it ahead of any fallback after checking existing matcher order.

```caddyfile
@shards {
    method GET
    path /shards/v1/play
    header Upgrade websocket
}
handle @shards {
    reverse_proxy shards-relay:17861 {
        header_up -Cookie
        header_up -Authorization
        header_up -Proxy-Authorization
        stream_close_delay 3h5m
    }
}
```

Review the [Caddy WebSocket reload behavior](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#streaming) for **existing** handlers as well. A reload can disconnect their upgraded sessions. Save the existing configuration, validate the full candidate, and choose a quiet window. After a reload verify the previous routes and a complete match using the real HTTPS origin. To roll back, remove only this handler and matcher, validate and reload, then remove the dedicated relay container and image. Preserve any intervening configuration edits.

## Independent deployment

The merged [dedicated game gateway](../deploy/README.md) (`deploy/compose.yaml`,
`deploy/Caddyfile`, `deploy/edge.sh`) is the recommended production deployment.
It serves the account, ranked and casual routes together on TCP 9445 with a
non-root gateway container (`65532:65532`), `stream_close_delay 3h5m`, and a
private game network. Changes to a separate web application's proxy
configuration cannot remove these routes. If certificates come from Certbot,
install regular files into `$CERT_DIR` (or mount the real archive) rather than
mounting dangling `live/` symlinks—see [deploy/README.md](../deploy/README.md).

## Casual bounds and failure behavior

- Each service process can run one casual table. Up to three people can wait in each of three queues, one per Crest layout and one for all Riichi East seats. The visitor socket limit remains thirteen because it counts all four wire keys, including the legacy East key. A full table declines new admissions. The ranked listener reserves separate capacity for authenticated players and returning seats.
- The hello deadline is five seconds. A write has four seconds to finish. The connection budget is three hours including queue time. Leaving a casual match ends it for everyone. Casual tables have no recovery or persistent results.
- Each casual hello contains `SS`, protocol byte 11 and a [catalog key](../docs/table-games.md). A waiting message carries a count. A seating message assigns a role from 1 to 4. Crest still uses 44-byte moves and 1,684-byte snapshots. Its host sends each guest up to 18 periodic snapshots per second plus immediate events.
- Riichi uses a 512-byte private snapshot with the prefix `MJ`, format byte 1, map key, action serial and recipient seat. Only the recipient sees their rack, draw, furiten status and legal actions. Bytes 18–19 carry the time left in tenths. During a call, byte 26 carries the full window in seconds (zero on older six-second dealers). Each 44-byte reply begins with five fields comprising seat, map, action tag, serial and choice. The server accepts decisions only from pending seats. It ignores duplicate and expired decisions. See [the shared dealer](riichi/table.go), [online distribution](tiles.go) and the [client decoder](../src/riichi.zig).
- A ranked hello uses `SR` and key 255. Its 11-byte seating reply includes the concrete key after the match ID. Rejoin with `SU`, that key and the same match ID. This extension requires matching builds for ranked play. The service declines ranked requests naming a specific map before deducting an entry.
- Sustained game payload is limited to 120 KiB/s per direction across the table, with a half-second burst allowance. This excludes TLS, WebSocket, HTTP and network overhead. The relay skips updates when a receiver’s queue fills. Other seats keep receiving updates. A write timeout, an invalid packet or excess traffic still ends the table. The relay reports aggregate payload and duration when it closes.
- Casual admission is unauthenticated at the relay. Public visitors can occupy the single table. Keep this a small playtest.
