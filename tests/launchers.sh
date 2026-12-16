#!/bin/bash
# Exercise a throwaway source tree. No Xcode tools, devices or GUI are used.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$tmp"' EXIT
root="$tmp/game with spaces"
mkdir -p "$root/scripts" "$tmp/bin"
cp Play.command "$root"
cp scripts/endpoint.py scripts/*.command "$root/scripts"
export TRACE="$tmp/log" PATH="$tmp/bin:$PATH"
cat > "$tmp/bin/stub" <<'STUB'
#!/bin/bash
set -eu
name=${0##*/}
echo "$name $*" >> "$TRACE"
case "$name" in
  xcode-select) echo /dummy ;;
  xcrun) if [[ $1 == simctl && $2 == list ]]; then
    echo '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-3":[{"name":"Other","deviceTypeIdentifier":"iPhone","udid":"first","state":"Booted"},{"name":"Shards Demo","deviceTypeIdentifier":"iPhone","udid":"demo","state":"Shutdown"}]}}'
  fi ;;
esac
STUB
chmod +x "$tmp/bin/stub"
for cmd in xcode-select xcrun open; do ln -s stub "$tmp/bin/$cmd"; done
for f in build ios install-phone kosmic bundle; do cp "$tmp/bin/stub" "$root/scripts/$f.sh"; done
cd "$tmp"
unset SIMULATOR_ID
"$root/Play.command"
grep -q '^build.sh ' "$TRACE"
grep -qx 'open build/lan/Shards & Silver.app' "$TRACE"
"$root/scripts/Play Simulator.command" --touch
grep -qx 'ios.sh sim' "$TRACE"
grep -qx 'xcrun simctl launch --terminate-running-process demo games.emberhall.shardsandsilver.demo --touch' "$TRACE"
SIMULATOR_ID=first "$root/Play.command" sim
grep -q 'simctl install first ' "$TRACE"
if SIMULATOR_ID=missing "$root/Play.command" sim 2>/dev/null; then exit 1; fi
if "$root/Play.command" typo 2>/dev/null; then exit 1; fi
! grep -q '^install-phone' "$TRACE" || exit 1
"$root/scripts/Install iPhone.command"
grep -q '^install-phone.sh ' "$TRACE"
mv "$root/scripts/build.sh" "$tmp"
unset SHARDS_ONLINE_URL
for bad in "" "ws://example.org/shards/v1/play" "wss://me@example.org/shards/v1/play" "wss://example.org:99999/shards/v1/play" "wss://example.org/shards/v1/play?x=1"; do
  if "$root/Play.command" <<<"$bad" >/dev/null 2>&1; then exit 1; fi
done
if grep -q '^kosmic.sh ' "$TRACE"; then exit 1; fi
"$root/Play.command" <<<'wss://example.org/shards/v1/play'
SHARDS_ONLINE_URL=wss://localhost:9443/shards/v1/play "$root/Play.command" </dev/null
grep -q '^kosmic.sh ' "$TRACE"
grep -q '^bundle.sh ' "$TRACE"
echo 'PASS Mac source and archive, simulator selection and arguments, explicit iPhone handoff'
