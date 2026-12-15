#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
d=build/${1:-macosx}
mkdir -p "$d"
scripts/zig.sh run src/generate.zig -lc -O ReleaseSmall > "$d/layout.tmp"
if ! cmp -s "$d/layout.tmp" "$d/layout.glsl"; then mv "$d/layout.tmp" "$d/layout.glsl"; fi
for f in shadow.vert world.vert world.frag ui.vert ui.frag; do
  if [[ "shaders/$f" -nt "$d/$f.spv" || "$d/layout.glsl" -nt "$d/$f.spv" || shaders/scene.glsl -nt "$d/$f.spv" ]]; then
    .deps/glsl/bin/glslang -I"$d" -V "shaders/$f" -o "$d/$f.spv"
  fi
done
python3 - "$d" <<'PY'
import pathlib,sys,struct
d=pathlib.Path(sys.argv[1])
out=""
for p in sorted(d.glob("*.spv")):
    words=struct.iter_unpack("<I",p.read_bytes())
    out+="static constexpr uint32_t "+p.stem.replace(".","_")+"[]={"+",".join(hex(v) for v, in words)+"};\n"
path=d/"spirv.h"
if not path.exists() or path.read_text()!=out: path.write_text(out)
PY
