#!/bin/sh
set -eu

# Watch both the public chain and private key. A directory mount follows atomic renewals.
# USR1 reloads Caddy's files without opening its admin API.
config=/etc/caddy/Caddyfile
chain=/run/tls/${CERT_NAME:?}.crt
key=/run/tls/${CERT_NAME:?}.key
last=$(sha256sum "$chain" "$key")
(
    while sleep 300; do
        if ! next=$(sha256sum "$chain" "$key" 2>/dev/null); then
            continue
        fi
        if [ "$last" = "$next" ]; then
            continue
        fi
        if caddy validate --config "$config" --adapter caddyfile >/dev/null 2>&1; then
            if kill -USR1 1 2>/dev/null; then
                if sleep 1 && wget -q -T 3 -O /dev/null http://127.0.0.1:8080/ranked 2>/dev/null; then
                    last=$next
                fi
            fi
        fi
    done
) &
exec caddy run --config "$config" --adapter caddyfile
