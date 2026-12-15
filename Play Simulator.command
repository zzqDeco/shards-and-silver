#!/bin/bash
# Prefer this project's simulator. Never create, reset or erase a device here.
set -euo pipefail
cd "$(dirname "$0")"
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
else: sys.exit("请先在 Xcode 中启动一台 iOS 17 或更高版本的 iPhone 模拟器。")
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
echo '已打开「碎剑与银币」iPhone 模拟器版。'
