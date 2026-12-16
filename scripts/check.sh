#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/deps.sh macosx
tests/launchers.sh
scripts/zig.sh fmt --check src/*.zig
scripts/test.sh
scripts/build.sh
codesign --verify --deep --strict "build/corner/Shards & Silver.app"
scripts/ios.sh unsigned
test -x build/Xcode-iphoneos/Build/Products/Release-iphoneos/Shards.app/Shards
