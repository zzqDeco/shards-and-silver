#!/bin/bash
# Independent processes, real TCP and input events, local loopback only.
set -euo pipefail
cd "$(dirname "$0")/.."
table=
out=captures/v3
if [[ ${2:-} == second ]];then table=--second;out+=/left;fi
mkdir -p "$out"
app=build/macosx/Shards
if [[ ${1:-} == sim ]];then
    sim=${SIMULATOR_ID:-$(cat build/simulator-id)}
    bundle=games.emberhall.shardsandsilver.demo
    xcrun simctl install "$sim" build/Xcode-iphonesimulator/Build/Products/Release-iphonesimulator/Shards.app
fi
: >build/lan-host.log
"$app" --window --lan-host-test $table >>build/lan-host.log 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true' EXIT
until grep -q '^LAN lobby listening' build/lan-host.log;do
    kill -0 "$host"
    sleep 0.1
done
if [[ ${1:-} == sim ]];then
    xcrun simctl launch --terminate-running-process --console "$sim" "$bundle" --lan-guest-test --touch $table >build/lan-guest.log 2>&1 &
else
    "$app" --window --lan-guest-test --touch $table >build/lan-guest.log 2>&1 &
fi
guest=$!
trap 'kill "$host" "$guest" 2>/dev/null || true' EXIT
for ((i=0;i<360;i++));do
    if grep -q 'LAN tour complete' build/lan-guest.log && grep -q 'LAN tour complete' build/lan-host.log;then break;fi
    if ! kill -0 "$host" 2>/dev/null && ! grep -q 'LAN tour complete' build/lan-host.log;then break;fi
    if ! kill -0 "$guest" 2>/dev/null && ! grep -q 'LAN tour complete' build/lan-guest.log;then break;fi
    sleep 1
done
grep -E '^LAN|^round [123] shots' build/lan-{host,guest}.log
for role in host guest;do
    grep -q '^LAN tour complete' "build/lan-$role.log"
    grep -q "^vkCmdCopyImageToBuffer lan-$role.ppm " "build/lan-$role.log"
done
wait "$host"
if [[ ${1:-} == sim ]];then
    # UIKit keeps the app alive after SDL_main finishes.
    xcrun simctl terminate "$sim" "$bundle"
fi
wait "$guest"
trap - EXIT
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
python3 - "$table" <<'PY'
import pathlib,re,sys
def log(role):
    return pathlib.Path(f'build/lan-{role}.log').read_text()
host,guest=log('host'),log('guest')
table=int(sys.argv[1]=='--second')
for role,data in [('host',host),('guest',guest)]:
    assert f'LAN authenticated role={role} loopback=1 protocol=6' in data, role
    assert f'LAN table={table} bodies=23' in data, (role,table)
def shots(data,prefix):
    return re.findall(prefix+r' serial=(\d+) strike=([-\d.]+),([-\d.]+) spin=([-\d.]+)', data)
sent=shots(host,'LAN guest shot accepted')
seen=shots(guest,'LAN guest confirmed')
assert 'LAN guest help and drag cancellation verified at serial 1' in guest
assert 'LAN guest cleared serial=1 strike=0.0000,0.0000' in host, 'stale guest preview'
assert sent and sent==seen, (sent,seen)
released=re.findall(r'^tour release shot=(\d+) ',guest,re.M)
assert released==[x[0] for x in sent], ('lost or unexpected release',released,sent)
assert len(sent)==len({s for s,_,_,_ in sent}), 'duplicate release'
assert any(abs(float(spin))>0.01 and float(x)**2+float(z)**2>0.001 for _,x,z,spin in sent), 'no off-centre shot'
record=r'round (\d) shots=([0-3]/[0-3]/[0-3]) awards=([-\d,]+) totals=([\d/]+)'
rounds=re.findall('^'+record+'$',host,re.M)
mirror=re.findall('^LAN guest '+record+r' nearest=([-\d,]+) alive=(\d)$',guest,re.M)
assert [row[0] for row in rounds]==list('123'), rounds
assert rounds==[row[:4] for row in mirror], ('round mismatch',rounds,mirror)
if table==1:
    # Both humans exit on their first shot. The raven wins all three coins
    # without taking a turn once the pieces have settled.
    assert mirror[0]==('1','1/1/0','2,2,2','0/0/6','2,2,2','4'), mirror[0]
count=0
score=[0,0,0]
for number,shots,awards,totals,nearest,alive in mirror:
    assert awards==nearest, ('wrong nearest crest',number,awards,nearest)
    count+=sum(map(int,shots.split('/')))
    for value,owner in enumerate(map(int,awards.split(',')),1):
        if owner!=-1:
            assert int(alive)&(1<<owner), ('eliminated crest scored',number,owner)
            score[owner]+=value
    assert score==list(map(int,totals.split('/'))), ('wrong score',number,score,totals)
assert f"LAN guest final={rounds[-1][3]} shots={count}" in guest, 'score or shot count mismatch'
print(f'PASS table {table}, {len(sent)} guest releases, 3 round settlements and {count} shots agree')
PY
