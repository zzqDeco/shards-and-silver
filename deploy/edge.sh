#!/bin/sh
set -eu

# Only watch the public chain. A directory mount follows atomic renewals.
# USR1 reloads Caddy's files without opening its admin API.
config=/etc/caddy/Caddyfile
chain=/run/tls/${CERT_NAME:?}.crt
last=$(sha256sum "$chain")
(
    while sleep 300; do
        next=$(sha256sum "$chain") || continue
        [ "$last" != "$next" ] || continue
        caddy validate --config "$config" --adapter caddyfile >/dev/null || continue
        kill -USR1 1
        last=$next
    done
) &
exec caddy run --config "$config" --adapter caddyfile
