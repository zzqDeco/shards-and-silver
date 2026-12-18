#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
d=build/${1:-macosx}
mkdir -p "$d"
scripts/generate.sh "$d"
python3 -B scripts/pack_art.py "$d"
shaders=(shadow.vert world.vert world.frag ui.vert ui.frag)
for f in "${shaders[@]}"; do
  if [[ "shaders/$f" -nt "$d/$f.spv" || "$d/layout.glsl" -nt "$d/$f.spv" ||
        shaders/scene.glsl -nt "$d/$f.spv" ||
        ( "$f" == world.frag && shaders/street.glsl -nt "$d/$f.spv" ) ]]; then
    .deps/glsl/bin/glslang -I"$d" -V "shaders/$f" -o "$d/$f.spv"
  fi
done
python3 - "$d" "${shaders[@]}" <<'PY'
import pathlib,sys,struct
d=pathlib.Path(sys.argv[1])
out=""
for name in sorted(sys.argv[2:]):
    p=d/(name+".spv")
    words=struct.iter_unpack("<I",p.read_bytes())
    out+="static constexpr uint32_t "+p.stem.replace(".","_")+"[]={"+",".join(hex(v) for v, in words)+"};\n"
path=d/"spirv.h"
if not path.exists() or path.read_text()!=out: path.write_text(out)
PY
