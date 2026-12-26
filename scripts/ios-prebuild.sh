#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/local/go/bin:$PATH"
platform=${1:-$PLATFORM_NAME}
case $platform in
  iphoneos) target=aarch64-ios.17.0; fragment=ios-arm64 ;;
  iphonesimulator) target=aarch64-ios.17.0-simulator; fragment=ios-arm64_x86_64-simulator ;;
  *) exit 2 ;;
esac
# Xcode exports SDKROOT, which would otherwise also affect host tools.
unset SDKROOT MACOSX_DEPLOYMENT_TARGET
scripts/deps.sh "$platform"
scripts/libs.sh "$platform"
scripts/east.sh "$platform"
scripts/shaders.sh "$platform"
d=build/$platform
ln -sfn "$PWD/.deps/all/MoltenVK/MoltenVK/static/MoltenVK.xcframework/$fragment/libMoltenVK.a" "$d/libMoltenVK.a"
root=src/game.zig
if [[ ${OTHER_CPLUSPLUSFLAGS:-} == *-DSHARDS_TEST* ]]; then root=src/probe.zig; fi
scripts/zig.sh build-obj -target "$target" -O ReleaseFast -lc --dep collection -Mroot="$root" -Mcollection="$d/collection.zig" -femit-bin="$d/game.o"
