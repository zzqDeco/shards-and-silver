#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-sim} in
  sim) platform=iphonesimulator; destination='generic/platform=iOS Simulator'; sign=(CODE_SIGNING_ALLOWED=NO) ;;
  unsigned) platform=iphoneos; destination='generic/platform=iOS'; sign=(CODE_SIGNING_ALLOWED=NO) ;;
  phone) platform=iphoneos; destination='generic/platform=iOS'; sign=(-allowProvisioningUpdates)
    if [[ -n ${PHONE_ID:-} ]];then destination="id=$PHONE_ID";fi ;;
  *) echo 'usage: scripts/ios.sh [sim|unsigned|phone]';exit 2 ;;
esac
mkdir -p build
if [[ ! -d Shards.xcodeproj ]];then xcodegen generate;fi
xcodebuild -project Shards.xcodeproj -scheme Shards -configuration Release -sdk "$platform" -destination "$destination" -derivedDataPath "$PWD/build/Xcode-$platform" "${sign[@]}" build
