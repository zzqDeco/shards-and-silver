# A dedicated HTTPS endpoint for Shards & Silver

The game owns a Compose project named `shards-silver`. Its gateway is the
only published service. It accepts TLS over TCP 9445. The casual relay and
the ranked referee share a private Docker network with the gateway. The
ranked process is the only writer for the season directory. Updating any
unrelated application leaves these three containers and both networks alone.

## Before starting

Use existing, verified local images. The gateway needs Caddy 2.11.7 with
`/bin/sh`, `wget` and `sha256sum`. Both game images need `/shards-relay`.
The ranked image also needs its matching `/shards-referee`. Keep the
previous image IDs, Compose file and configuration for rollback.

Keep an environment file outside the repository. This example binds to
loopback for an isolated rehearsal. Replace each sample path and image.
For rehearsal, use a **separate empty test season** initialized with the
[offline storage tools](../server/RANKED.md#private-storage-and-backups).

```dotenv
GATE_IMAGE=local-gate:pinned
RANKED_IMAGE=local-ranked:pinned
RELAY_IMAGE=local-relay:pinned
SEASON_DIR=/srv/game/rehearsal/season
CERT_DIR=/srv/certificates/game.example.org
CERT_NAME=game.example.org
BIND_ADDRESS=127.0.0.1
HTTPS_PORT=19445
```

Mount only the certificate's own directory read-only. It must contain
`$CERT_NAME.crt` (including intermediates) and `$CERT_NAME.key` as readable
regular files for UID/GID `65532:65532` (the non-root user `gate` runs under,
with no elevated capabilities). Keep renewal with the existing issuer.

**Certbot / symlink note:** Do **not** bind-mount only `/etc/letsencrypt/live/<domain>`
as `$CERT_DIR`. Certbot stores relative symlinks (`../../archive/<domain>/...`)
inside `live/`, which become dangling inside `/run/tls`. Instead, have your
renewal deploy hook atomically install regular copies (`install` + `mv`) of
`fullchain.pem` and `privkey.pem` into `$CERT_DIR` as `$CERT_NAME.crt` and
`$CERT_NAME.key` readable by `65532:65532`, or mount the backing archive at the
matching relative path so symlink targets resolve inside the container.

The gateway hashes both `$CERT_NAME.crt` and `$CERT_NAME.key` every five
minutes, validates the Caddyfile and certificate pair, sends Caddy `SIGUSR1` on
a change, and advances its stored digest only after the loopback health check
succeeds. `stream_close_delay` is set to `3h5m` so active matches outlive
reloads. Monitor the certificate served on the public port through renewal. A
changed mount path requires recreating the gateway. Its admin API is disabled.

## Rehearsal and cutover

From this directory, give rehearsal its own project name so it cannot
reconcile a live project. Use separate invocations with a clean environment.
Compose shell variables override the environment file.

```sh
docker compose -p shards-staging --env-file "$STAGE_ENV" config -q
docker compose -p shards-staging --env-file "$STAGE_ENV" up -d --pull never --no-build --wait
python3 verify.py game.example.org --port 19445 --local
docker compose -p shards-staging --env-file "$STAGE_ENV" down
```

1. Confirm the live writer, the running image IDs, the season directory
   and the scheduled backup job. Back up the live season and verify a
   restore in a separate empty directory. Keep login and ledger data private.
2. Wait for no active sockets, games or held entries. Stop the previous
   relay and writer gracefully. Keep their containers. Verify the backup is
   current. Never initialize the production directory during a migration.
3. The production environment uses the original live season, the approved
   bind address and port 9445. Keep public ingress closed for the first check.
   Verify that only the ranked service mounts the season for writing.

```sh
docker compose --env-file "$LIVE_ENV" config -q
docker compose --env-file "$LIVE_ENV" up -d --pull never --no-build --wait
python3 verify.py game.example.org --local
```

4. After local validation, allow only the approved TCP port. From another
   machine run `python3 verify.py game.example.org`. Check account, game and
   backup health again. Switch clients to `wss://game.example.org:9445/shards/v1/play`.

The verifier expects an empty unauthenticated logout to return 401 by default.
For the 0.2.7 server that always acknowledges logout, add
`--idempotent-logout` to each invocation to require 204. The probe uses
empty forms, checks that the login endpoint receives a malformed bearer,
and verifies both WebSocket upgrades without sending a game hello. It
rejects a web page served in place of the game and keeps certificate
validation on even for loopback. Run full sign-in tests only on disposable
data. The probe never enters a game or creates an account.

## Updates and rollback

For a single-service change, use `docker compose --env-file "$LIVE_ENV" up -d
--pull never --no-deps --wait SERVICE` with the correct project and configuration.
Wait for an idle table before replacing a running service. Recreate `gate`
if its bind-mounted file changes. WebSocket connections can be interrupted.

On a failed cutover, withdraw only the newly added ingress rule by its ID,
stop admission and drain the game. Save another verified snapshot before
switching back to a compatible writer. Stop the new writer, verify it has
stopped, then restart the old processes against the **current** season.
Preserve new player activity. An older listener that lost its public route
will still need a working endpoint before players can reconnect. A gateway
rollback does not require a season restore. Keep private backups and the
rehearsal data separate.
