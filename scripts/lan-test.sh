#!/bin/bash
# Exercise the actual TCP path and both render loops using loopback only.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p captures
app=build/macosx/Shards
"$app" --window --lan-host-test >build/lan-host.log 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true' EXIT
sleep 1
if [[ ${1:-} == sim ]];then
    sim=${SIMULATOR_ID:-$(cat build/simulator-id)}
    bundle=games.emberhall.shardsandsilver.demo
    xcrun simctl install "$sim" build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
    xcrun simctl launch --terminate-running-process --console "$sim" "$bundle" --lan-guest-test --touch >build/lan-guest.log 2>&1 &
else
    "$app" --window --lan-guest-test --touch >build/lan-guest.log 2>&1 &
fi
guest=$!
trap 'kill "$host" "$guest" 2>/dev/null || true' EXIT
for ((i=0;i<180;i++));do
    if grep -q 'LAN tour complete' build/lan-guest.log && grep -q 'LAN tour complete' build/lan-host.log;then break;fi
    if ! kill -0 "$host" 2>/dev/null && ! kill -0 "$guest" 2>/dev/null;then break;fi
    sleep 1
done
sleep 1
if [[ ${1:-} == sim ]];then
    xcrun simctl terminate "$sim" "$bundle" > /dev/null 2>&1 || true
    appData=$(xcrun simctl get_app_container "$sim" "$bundle" data)
    cp "$appData/Library/Application Support/Ember/Shards/lan-guest.ppm" captures/
fi
grep -E '^LAN|^round [123] shots' build/lan-{host,guest}.log |cut -c1-125
grep -q 'LAN tour complete' build/lan-host.log
grep -q 'LAN tour complete' build/lan-guest.log
grep -q 'LAN guest shot accepted' build/lan-host.log
total=$(sed -n 's/.*round 3 shots=.*totals=//p' build/lan-host.log)
[[ -n "$total" ]]
grep -Fq "LAN guest final=$total " build/lan-guest.log
for f in captures/lan-*.ppm; do sips -s format png "$f" --out "${f%.ppm}.png" >/dev/null; done
echo "PASS host and guest agree"
