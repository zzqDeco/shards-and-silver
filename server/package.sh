#!/bin/bash
# Prepare a self-contained Docker build context without touching a daemon.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../build
./referee.sh linux
out=$(mktemp -d ../build/relay-linux-amd64.XXXXXX)
export CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v1
go mod verify
go build -trimpath -buildvcs=false -o "$out/shards-relay" .
cp Dockerfile ../build/referee-linux/shards-referee "$out/"
mkdir "$out/notices"
cp ../LICENSE "$out/notices/Shards-and-Silver.txt"
cp ../.deps/JoltPhysics-5.7.0/LICENSE "$out/notices/JoltPhysics.txt"
ziglib=$(../scripts/zig.sh env | sed -n 's/.*\.lib_dir = "\(.*\)",/\1/p')
cp "$ziglib/libc/musl/COPYRIGHT" "$out/notices/musl.txt"
for lib in libcxx libcxxabi libunwind; do
    cp "$ziglib/$lib/LICENSE.TXT" "$out/notices/$lib.txt"
done
if [[ -f "$ziglib/../../LICENSE" ]]; then
    cp "$ziglib/../../LICENSE" "$out/notices/Zig.txt"
else
    cp "$ziglib/../LICENSE" "$out/notices/Zig.txt"
fi
goroot=$(go env GOROOT)
# Homebrew keeps the license one directory above libexec.
if [[ ! -f "$goroot/LICENSE" && $goroot == */libexec ]]; then goroot=${goroot%/libexec}; fi
cp "$goroot/LICENSE" "$out/notices/Go.txt"
cp "$(go list -m -f '{{.Dir}}' github.com/coder/websocket)/LICENSE.txt" "$out/notices/coder-websocket.txt"
(
    cd "$out"
    shasum -a 256 shards-relay shards-referee Dockerfile notices/* > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
echo "Linux amd64 bundle in $out"
