#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
d=build/${1:-macosx}
mkdir -p "$d"
scripts/generate.sh "$d"
python3 -B scripts/pack_art.py "$d" "${@:2}"
shaders=(shadow.vert world.vert world.frag ui.vert ui.frag mesh_shadow.vert mesh_world.vert)
for f in "${shaders[@]}"; do
  src=${f#mesh_}
  if [[ "shaders/$src" -nt "$d/$f.spv" || "$d/layout.glsl" -nt "$d/$f.spv" ||
        shaders/scene.glsl -nt "$d/$f.spv" ||
        ( "$src" != "$f" && shaders/mesh.glsl -nt "$d/$f.spv" ) ||
        ( "$f" == world.frag && shaders/street.glsl -nt "$d/$f.spv" ) ]]; then
    args=(-I"$d" -V)
    if [[ "$src" != "$f" ]]; then args+=(-DINSTANCED=1); fi
    if [[ "$d" == build/riichi-study && "$f" == world.frag ]]; then args+=(-DRIICHI_STUDY=1); fi
    .deps/glsl/bin/glslang "${args[@]}" "shaders/$src" -o "$d/$f.spv"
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
