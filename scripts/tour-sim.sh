#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=${SIMULATOR_ID:-$(cat build/simulator-id)}
bundle=games.emberhall.shardsandsilver.demo
out=captures/v3/sim
log=build/tour-sim.log
mkdir -p "$out"
xcrun simctl install "$device" build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
: >"$log"
xcrun simctl launch --terminate-running-process --console "$device" "$bundle" --tour --touch >"$log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for ((i=0;i<360;i++));do
    if grep -q "tour complete" "$log" || ! kill -0 "$pid" 2>/dev/null;then break;fi
    sleep 1
done
grep -E '^(Vulkan device|window=|round [123] shots|tour complete)' "$log"
grep -q '^window=.*touch-tour=1' "$log"
grep -q 'tour complete .*replay=1 returned=1' "$log"
xcrun simctl io "$device" screenshot "$out/window.png" >/dev/null 2>&1
xcrun simctl terminate "$device" "$bundle"
wait "$pid" || true
trap - EXIT
appData=$(xcrun simctl get_app_container "$device" "$bundle" data)
src="$appData/Library/Application Support/Ember/Shards/v3"
# Only collect readbacks actually emitted by this run, never stale app data.
awk '/^vkCmdCopyImageToBuffer [0-9].*\.ppm /{print $2}' "$log" | while read -r name;do
    sips -s format png "$src/$name" --out "$out/${name%.ppm}.png" >/dev/null
done
for shot in 01-tavern 03c-wait 04e-raven-served 05-table 06-overhead 06a-drag 06b-cancel 06c-locked 06d-return 07-aim 08-release 10-impact 12-opponent 14-awards 16-finish 17-replay;do
    grep -Fq "vkCmdCopyImageToBuffer $shot.ppm " "$log"
done
echo "iPhone simulator readbacks in $out"
