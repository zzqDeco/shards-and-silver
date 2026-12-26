#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="build/lan/Shards & Silver.app"
mkdir -p build/lan
stage=$(mktemp -d build/bundle.XXXXXX)
app="$stage/Shards & Silver.app"
base="$app/Contents"
mkdir -p "$base"/{MacOS,Frameworks,Resources}
cp macos/Info.plist "$base/"
if [[ -n ${SHARDS_ONLINE_URL:-} || -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
    python3 -B scripts/endpoint.py
fi
if [[ -n ${SHARDS_ONLINE_URL:-} ]]; then
    plutil -replace ShardsOnlineURL -string "$SHARDS_ONLINE_URL" "$base/Info.plist"
fi
if [[ -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
    plutil -replace ShardsPreviousOnlineURL -string "$SHARDS_PREVIOUS_ONLINE_URL" "$base/Info.plist"
fi
cp macos/Crest.icns "$base/Resources/"
cp -R ios/{en,zh-Hans}.lproj "$base/Resources/"
cp build/macosx/Shards "$base/MacOS/"
cp LICENSE ThirdPartyNotices.txt "$base/Resources/"
if [[ $(cat build/macosx/driver.txt) == kosmic ]]; then
    sdk=.deps/sdk/macOS
    cp -L "$sdk/lib/libvulkan.1.dylib" "$sdk/lib/libvulkan_kosmickrisp.dylib" "$base/Frameworks/"
    sed 's@../../../lib/@../Frameworks/@' "$sdk/share/vulkan/icd.d/libkosmickrisp_icd.json" > "$base/Resources/libkosmickrisp_icd.json"
else
    cp build/macosx/libMoltenVK.dylib "$base/Frameworks/"
    /usr/libexec/PlistBuddy -c "Set LSMinimumSystemVersion 14.0" "$base/Info.plist"
fi
codesign --force -s - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
if [[ -d "$out" ]];then mv "$out" "$stage/prior.app";fi
mv "$app" "$out"
# Only the prior generated app from this build is retired.
python3 -c 'import shutil,sys;shutil.rmtree(sys.argv[1])' "$stage"
echo "Built $out"
