#!/bin/bash
# Use the configured Xcode development team and only the selected iPhone model.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
work=$(mktemp -d)
trap 'python3 -c "import shutil, sys; shutil.rmtree(sys.argv[1])" "$work"' EXIT
die() {
  if grep -qi 'maximum number of installed apps using a free developer profile' "$work/out"; then
    echo 'Free signing limit reached. No apps were removed.'
  elif grep -qiE 'device is locked|unlock your device|locked with' "$work/out"; then
    echo 'Unlock the iPhone and try again.'
  else
    echo "$1"
  fi
  exit 1
}
xcrun devicectl list devices --timeout 12 --json-output "$work/devices" >"$work/out" 2>&1 || die 'Could not list paired devices. Check Xcode.'
PHONE_ID=$(python3 - "$work/devices" <<'PY'
import json,sys
items=json.load(open(sys.argv[1]))['result']['devices']
matches=[d for d in items if d.get('hardwareProperties',{}).get('marketingName')=='iPhone 18 Pro Max'
         and d.get('connectionProperties',{}).get('pairingState')=='paired']
if len(matches)!=1:
    sys.exit('Expected exactly one paired iPhone 18 Pro Max. For other devices, select the target in Xcode.')
print(matches[0]['identifier'])
PY
)
export PHONE_ID
echo 'Building for iPhone with your local Xcode signing settings.'
scripts/ios.sh phone >"$work/out" 2>&1 || die 'Build failed. Check the signing team and device in Shards.xcodeproj.'
app=build/Xcode-iphoneos/Build/Products/Release-iphoneos/Shards.app
codesign --verify --deep --strict "$app" >"$work/out" 2>&1 || die 'Signature verification failed.'
echo 'Signature verified. Installing on the paired iPhone 18 Pro Max.'
xcrun devicectl device install app --device "$PHONE_ID" "$app" --timeout 75 >"$work/out" 2>&1 || die 'Installation failed. Check the connection, trust settings and Developer Mode.'
echo 'Installed.'
xcrun devicectl device process launch --device "$PHONE_ID" --timeout 20 games.emberhall.shardsandsilver.demo >"$work/out" 2>&1 || die 'Installed. Launch failed. Open Shards & Silver on your iPhone.'
echo 'Launched.'
