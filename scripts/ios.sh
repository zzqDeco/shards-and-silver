#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-sim} in
  sim) platform=iphonesimulator; destination='generic/platform=iOS Simulator'; sign=(CODE_SIGNING_ALLOWED=NO) ;;
  sim-test) platform=iphonesimulator; destination='generic/platform=iOS Simulator'
    sign=(CODE_SIGNING_ALLOWED=NO 'OTHER_CPLUSPLUSFLAGS=$(inherited) -DSHARDS_TEST') ;;
  unsigned) platform=iphoneos; destination='generic/platform=iOS'; sign=(CODE_SIGNING_ALLOWED=NO) ;;
  phone) platform=iphoneos; destination='generic/platform=iOS'; sign=(-allowProvisioningUpdates)
    if [[ -n ${PHONE_ID:-} ]];then destination="id=$PHONE_ID";fi ;;
  *) echo 'usage: scripts/ios.sh [sim|sim-test|unsigned|phone]';exit 2 ;;
esac
mkdir -p build
if [[ ! -d Shards.xcodeproj ]];then xcodegen generate;fi
derived="build/Xcode-$platform"
if [[ ${1:-} == sim-test ]]; then derived+="-tests"; fi
if [[ -n ${SHARDS_ONLINE_URL:-} || -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
  python3 -B scripts/endpoint.py
fi
if [[ -n ${SHARDS_ONLINE_URL:-} ]]; then sign+=("SHARDS_ONLINE_URL=$SHARDS_ONLINE_URL"); fi
if [[ -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then sign+=("SHARDS_PREVIOUS_ONLINE_URL=$SHARDS_PREVIOUS_ONLINE_URL"); fi
xcodebuild -project Shards.xcodeproj -scheme Shards -configuration Release -sdk "$platform" -destination "$destination" -derivedDataPath "$PWD/$derived" "${sign[@]}" build
