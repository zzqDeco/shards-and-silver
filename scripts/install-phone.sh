#!/bin/bash
# Use the configured Xcode development team and only the selected iPhone model.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
work=$(mktemp -d)
trap 'python3 -c "import shutil, sys; shutil.rmtree(sys.argv[1])" "$work"' EXIT
die() {
  if grep -qi 'maximum number of installed apps using a free developer profile' "$work/out"; then
    echo '设备的免费开发签名应用名额已满。没有移除任何应用。'
  elif grep -qiE 'device is locked|unlock your device|locked with' "$work/out"; then
    echo '设备已锁定。本次操作停止。'
  else
    echo "$1"
  fi
  exit 1
}
xcrun devicectl list devices --timeout 12 --json-output "$work/devices" >"$work/out" 2>&1 || die '无法获取配对设备，请检查 Xcode。'
PHONE_ID=$(python3 - "$work/devices" <<'PY'
import json,sys
items=json.load(open(sys.argv[1]))['result']['devices']
matches=[d for d in items if d.get('hardwareProperties',{}).get('marketingName')=='iPhone 18 Pro Max'
         and d.get('connectionProperties',{}).get('pairingState')=='paired']
if len(matches)!=1:
    sys.exit('未找到唯一配对的 iPhone 18 Pro Max。其他机型请在 Xcode 中选择设备。')
print(matches[0]['identifier'])
PY
)
export PHONE_ID
echo '正在使用本机 Xcode 签名配置构建 iPhone 版。'
scripts/ios.sh phone >"$work/out" 2>&1 || die '构建失败，请在 Shards.xcodeproj 中查看签名团队与设备状态。'
app=build/Xcode-iphoneos/Build/Products/Release-iphoneos/Shards.app
codesign --verify --deep --strict "$app" >"$work/out" 2>&1 || die '签名校验失败。'
echo '签名校验通过。正在安装到已配对的 iPhone 18 Pro Max。'
xcrun devicectl device install app --device "$PHONE_ID" "$app" --timeout 75 >"$work/out" 2>&1 || die '设备拒绝安装，请检查设备连接、信任状态和开发者模式。'
echo '已安装。'
xcrun devicectl device process launch --device "$PHONE_ID" --timeout 20 games.emberhall.shardsandsilver.demo >"$work/out" 2>&1 || die '安装完成但启动失败，请在手机桌面打开「碎剑与银币」。'
echo '已启动。'
