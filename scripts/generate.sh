#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
d=$1
mkdir -p "$d"
scripts/zig.sh run src/generate.zig -lc -O ReleaseSmall > "$d/generated.txt"
python3 - "$d" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
glsl,geometry=(root/'generated.txt').read_text().split('// geometry.h\n')
geometry,abi=geometry.split('// abi.h\n')
for name,code in [('layout.glsl',glsl),('abi.h',abi),('geometry.h',geometry)]:
    path=root/name
    if not path.exists() or path.read_text()!=code:
        path.write_text(code)
PY
