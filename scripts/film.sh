#!/bin/bash
# Frame-accurate Vulkan readback with the game's own 48 kHz audio mix.
set -euo pipefail
cd "$(dirname "$0")/.."
out=captures/v2
case "$*" in
  '') ;;
  --second) out+=/left ;;
  --reverse) out+=/reverse ;;
  *) echo "usage: scripts/film.sh [--second | --reverse]" >&2; exit 2 ;;
esac
seq="$out/sequence"
build/macosx/Shards --window --film "$@"
frames=$(( $(wc -l < "$seq/timeline.csv") - 1 ))
ffmpeg -nostdin -loglevel error -y -framerate 60 -i "$seq/%05d.ppm" \
    -f f32le -ar 48000 -ac 1 -i "$seq/mix.f32" -frames:v "$frames" \
    -pix_fmt yuv420p -preset veryfast -crf 16 -c:v libx264 -c:a aac -movflags +faststart "$out/gameplay.mp4"
cp "$seq/timeline.csv" "$out/timeline.csv"
for file in "$out"/[0-9]*.ppm;do
    sips -s format png "$file" --out "${file%.ppm}.png" >/dev/null
done
echo "$out/gameplay.mp4"
