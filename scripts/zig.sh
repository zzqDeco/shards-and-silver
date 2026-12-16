#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=0.17.1
if command -v zig >/dev/null && [[ $(zig version) == "$version" ]]; then exec zig "$@"; fi
package=zig-aarch64-macos-$version
cache=.deps/$package
digest=75f1bc7a1e9852f17ec9a0c1895f767c4ec56d46bc8a834920eece1d0359dd8d
bootstrap_zig() (
  mkdir -p .deps
  stage=$(mktemp -d .deps/zig.XXXXXX)
  trap 'rm -rf "$stage"' EXIT
  archive=.deps/zig.tar.xz
  if [[ ! -s $archive ]] || ! echo "$digest  $archive" | shasum -a 256 -c - >/dev/null; then
    archive=$stage/zig.tar.xz
    curl -fsSL --retry 3 "https://ziglang.org/download/$version/$package.tar.xz" -o "$archive"
    echo "$digest  $archive" | shasum -a 256 -c - >&2
  fi
  tar -xf "$archive" -C "$stage"
  (cd "$stage/$package" && shasum -a 256 zig > zig.sha256)
  if [[ -d $cache ]]; then
    # Older installs have no checksum. Verify them against the pinned archive.
    mv "$stage/$package/zig.sha256" "$cache/"
  else
    mv "$stage/$package" .deps/ || [[ -s $cache/zig.sha256 ]]
  fi
)
if [[ ! -s $cache/zig.sha256 ]]; then bootstrap_zig; fi
if [[ ! -x $cache/zig ]] || ! (cd "$cache" && shasum -a 256 -c zig.sha256 >/dev/null) ||
   [[ $("$cache/zig" version) != "$version" ]]; then
  echo "Invalid Zig cache. Move $cache aside and retry." >&2
  exit 1
fi
exec "$cache/zig" "$@"
