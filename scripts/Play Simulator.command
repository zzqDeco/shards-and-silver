#!/bin/bash
# Prefer this project's simulator. Never create, reset or erase a device here.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
mkdir -p build
device=$(xcrun simctl list devices available -j | python3 -c '
import json,os,sys
devices=json.load(sys.stdin)["devices"]
for runtime,items in reversed(list(devices.items())):
    if ".iOS-" not in runtime or int(runtime.split(".iOS-")[1].split("-")[0])<17: continue
    for item in items:
        if "iPhone" in item.get("deviceTypeIdentifier",""):
            if (item["udid"]==os.getenv("SIMULATOR_ID") if os.getenv("SIMULATOR_ID") else item["name"]=="Shards Demo"):
                print(item["udid"])
                sys.exit(0)
            if item["state"]=="Booted": booted=item["udid"]
if "booted" in globals() and not os.getenv("SIMULATOR_ID"): print(booted)
else: sys.exit("Select an available iOS 17+ iPhone with SIMULATOR_ID or start one in Xcode.")
')
app=build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
if [[ ! -x "$app/Shards" ]]; then scripts/ios.sh sim; fi
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl launch --terminate-running-process "$device" games.emberhall.shardsandsilver.demo "$@" >/dev/null
developer=$(xcode-select -p)
if [[ -d "$developer/../Applications/DeviceHub.app" ]]; then
  open "$developer/../Applications/DeviceHub.app"
else
  open -a Simulator --args -CurrentDeviceUDID "$device"
fi
echo 'Opened Shards & Silver in the iPhone simulator.'
