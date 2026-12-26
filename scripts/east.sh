#!/bin/bash
# A static rules library. No web server, online accounts or network binding.
set -euo pipefail
cd "$(dirname "$0")/../server"
case $1 in
  macosx) os=darwin; target=arm64-apple-macos14.0 ;;
  iphoneos) os=ios; target=arm64-apple-ios17.0 ;;
  iphonesimulator) os=ios; target=arm64-apple-ios17.0-simulator ;;
  *) exit 2 ;;
esac
sdk=$(xcrun --sdk "$1" --show-sdk-path)
export GOOS=$os GOARCH=arm64 CGO_ENABLED=1 CC="$(xcrun --sdk "$1" -f clang)"
export CGO_CFLAGS="-isysroot $sdk -target $target" CGO_LDFLAGS="-isysroot $sdk -target $target"
mkdir -p "../build/$1"
go build -buildvcs=false -trimpath -buildmode=c-archive -o "../build/$1/libeast.a" ./lanhost
