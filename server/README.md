# Online tables

The default service runs casual games. The [ranked integration and review checklist](RANKED.md) describe the isolated ranked build, its rating rules and the services still required for public use.

## Casual relay

Table I can match **four players on the same layout**. Clients open outbound WebSockets. The first seat runs the existing physics simulation and decides scores. The relay assigns seats, restricts each client to its own messages and forwards the results to the other seats. An untrusted host can influence a result. Use this service for casual play only.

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

All players sign in at the door. Once inside, Table II uses LAN discovery and codes. If the queue is busy or unreachable, practice remains available. Leave and choose Casual again to retry.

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
        stream_close_delay 5m
    }
}
```

Review the [Caddy WebSocket reload behavior](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#streaming) for **existing** handlers as well. A reload can disconnect their upgraded sessions. Save the existing configuration, validate the full candidate, and choose a quiet window. After a reload verify the previous routes and a complete match using the real HTTPS origin. To roll back, remove only this handler and matcher, validate and reload, then remove the dedicated relay container and image. Preserve any intervening configuration edits.

## Independent deployment

The [dedicated game gateway](../deploy/README.md) serves the account,
ranked and casual routes together on TCP 9445. Its Compose project owns
the public listener and private game network. Changes to a separate web
application's proxy configuration cannot remove these routes.

## Casual bounds and failure behavior

- One active table per process, up to three waiting players per layout and twelve public WebSocket handlers including handshakes. A full table declines new admissions. Ranked service connections have separate limits.
- Each connection gets a five-second hello deadline, four seconds per data write and a 30-minute total session budget including queue time. A dropout ends the match. There is no casual reconnect, account, persistence or rating service.
- Each seat sends a four-byte hello containing `SS`, the numeric protocol version 11 and layout 0 or 1. Waiting messages carry a count. A seating message assigns role 1, 2, 3 or 4. Gameplay uses protocol 11 little-endian moves (44 bytes) and snapshots (1,684 bytes). The casual host sends each guest up to 18 periodic snapshots per second, plus immediate events. Protocol 10 clients require a matching older server.
- Sustained game payload is limited to 120 KiB/s per direction across the table, with a half-second burst allowance. This excludes TLS, WebSocket, HTTP and network overhead. The relay skips updates when a receiver’s queue fills. Other seats keep receiving updates. A write timeout, an invalid packet or excess traffic still ends the table. The relay reports aggregate payload and duration when it closes.
- There is no user authentication. Public visitors can occupy the single table. Keep this a small playtest. Reassess admission control and server-authoritative scoring before opening ranked play.
