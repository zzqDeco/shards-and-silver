#!/bin/bash
# Prepare a self-contained Docker build context without touching a daemon.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../build
out=$(mktemp -d ../build/relay-linux-amd64.XXXXXX)
export CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v1
go mod verify
go build -trimpath -buildvcs=false -o "$out/shards-relay" .
cp Dockerfile "$out/"
mkdir "$out/notices"
cp "$(go env GOROOT)/LICENSE" "$out/notices/Go.txt"
cp "$(go list -m -f '{{.Dir}}' github.com/coder/websocket)/LICENSE.txt" "$out/notices/coder-websocket.txt"
(
    cd "$out"
    shasum -a 256 shards-relay Dockerfile notices/* > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
echo "Linux amd64 bundle in $out"
