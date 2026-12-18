#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Check the native login probe's server dependency before building Jolt.
if [[ -f server/main.go || -n ${CI:-} ]]; then
    (cd server && go mod verify)
fi
scripts/deps.sh macosx
tests/launchers.sh
scripts/zig.sh fmt --check src/*.zig
scripts/test.sh
scripts/build.sh
mac="build/lan/Shards & Silver.app"
codesign --verify --deep --strict "$mac"
scripts/ios.sh unsigned
phone=build/Xcode-iphoneos/Build/Products/Release-iphoneos/Shards.app
test -x "$phone/Shards"
python3 tests/apple_bundles.py "$mac" "$phone"
