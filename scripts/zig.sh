#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
if command -v zig >/dev/null && [[ $(zig version) == 0.17.1 ]]; then exec zig "$@"; fi
localZig=.deps/zig-aarch64-macos-0.17.1/zig
if [[ ! -x $localZig ]]; then
  mkdir -p .deps
  curl -fsSL --retry 3 'https://ziglang.org/download/0.17.1/zig-aarch64-macos-0.17.1.tar.xz' -o .deps/zig.tar.xz
  echo "75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d  .deps/zig.tar.xz" | shasum -a256 -c -
  tar -xf .deps/zig.tar.xz -C .deps
fi
exec "$localZig" "$@"
