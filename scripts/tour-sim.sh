#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=${SIMULATOR_ID:-$(cat build/simulator-id)}
bundle=games.emberhall.shardsandsilver.demo
xcrun simctl install "$device" build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
: >build/tour-sim.log
xcrun simctl launch --terminate-running-process --console "$device" "$bundle" --tour --touch >build/tour-sim.log 2>&1 &
pid=$!
for ((i=0;i<180;i++));do
  if grep -q 'tour complete' build/tour-sim.log;then break;fi
  if ! kill -0 "$pid" 2>/dev/null;then break;fi
  sleep 1
done
grep -q 'tour complete' build/tour-sim.log
mkdir -p captures/sim
xcrun simctl io "$device" screenshot captures/sim/window.png
xcrun simctl terminate "$device" "$bundle" >/dev/null 2>&1 || true
wait "$pid" || true
appData=$(xcrun simctl get_app_container "$device" "$bundle" data)
find "$appData" -type f -name '*.ppm' -exec cp {} captures/sim/ \;
for f in captures/sim/*.ppm; do sips -s format png "$f" --out "${f%.ppm}.png" >/dev/null; done
