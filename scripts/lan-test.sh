#!/bin/bash
# Independent processes, real TCP and input events, local loopback only.
set -euo pipefail
cd "$(dirname "$0")/.."
table=
out=captures/v2
if [[ ${2:-} == second ]];then table=--second;out+=/left;fi
mkdir -p "$out"
app=build/macosx/Shards
"$app" --window --lan-host-test $table >build/lan-host.log 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true' EXIT
sleep 1
if [[ ${1:-} == sim ]];then
    sim=${SIMULATOR_ID:-$(cat build/simulator-id)}
    bundle=games.emberhall.shardsandsilver.demo
    xcrun simctl install "$sim" build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
    xcrun simctl launch --terminate-running-process --console "$sim" "$bundle" --lan-guest-test --touch $table >build/lan-guest.log 2>&1 &
else
    "$app" --window --lan-guest-test --touch $table >build/lan-guest.log 2>&1 &
fi
guest=$!
trap 'kill "$host" "$guest" 2>/dev/null || true' EXIT
for ((i=0;i<360;i++));do
    if grep -q 'LAN tour complete' build/lan-guest.log && grep -q 'LAN tour complete' build/lan-host.log;then break;fi
    if ! kill -0 "$host" 2>/dev/null && ! kill -0 "$guest" 2>/dev/null;then break;fi
    sleep 1
done
grep -E '^LAN|^round [123] shots' build/lan-{host,guest}.log
for role in host guest;do
    grep -q '^LAN tour complete' "build/lan-$role.log"
    grep -q "^vkCmdCopyImageToBuffer lan-$role.ppm " "build/lan-$role.log"
done
if [[ ${1:-} == sim ]];then
    appData=$(xcrun simctl get_app_container "$sim" "$bundle" data)
    guestOut="$appData/Library/Application Support/Ember/Shards/${out#captures/}"
    cp "$guestOut/lan-guest.ppm" "$out/"
else
    guestOut="$out"
fi
awk '/^vkCmdCopyImageToBuffer guest-.*\.ppm /{print $2}' build/lan-guest.log | while read -r name;do
    sips -s format png "$guestOut/$name" --out "$out/${name%.ppm}.png" >/dev/null
done
for role in host guest;do
    sips -s format png "$out/lan-$role.ppm" --out "$out/lan-$role.png" >/dev/null
done
# A guest release is authoritative only when the host actually fires it. The
# guest must receive the same impact point and spin, once for each serial.
python3 - <<'PY'
import pathlib,re
def log(role):
    return pathlib.Path(f'build/lan-{role}.log').read_text()
host,guest=log('host'),log('guest')
def shots(data,prefix):
    return re.findall(prefix+r' serial=(\d+) strike=([-\d.]+),([-\d.]+) spin=([-\d.]+)', data)
sent=shots(host,'LAN guest shot accepted')
seen=shots(guest,'LAN guest confirmed')
assert 'LAN guest help and drag cancellation verified at serial 1' in guest
assert sent and sent==seen, (sent,seen)
assert len(sent)==len({s for s,_,_,_ in sent}), 'duplicate release'
assert any(abs(float(spin))>0.01 and float(x)**2+float(z)**2>0.001 for _,x,z,spin in sent), 'no off-centre shot'
rounds=re.findall(r'^round (\d) shots=(\d/\d/\d).* totals=([0-9/]+)',host,re.M)
assert [r for r,_,_ in rounds]==list('123'), rounds
count=sum(int(n) for _,shots,_ in rounds for n in shots.split('/'))
assert f"LAN guest final={rounds[-1][2]} shots={count}" in guest, 'score or shot count mismatch'
print(f'PASS {len(sent)} guest releases match, final score and all {count} shots agree')
PY
