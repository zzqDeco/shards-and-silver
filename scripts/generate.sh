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
glsl,limits=(root/'generated.txt').read_text().split('// limits.h\n')
limits,geometry=limits.split('// geometry.h\n')
geometry,abi=geometry.split('// abi.h\n')
abi,probe=abi.split('// probe_abi.h\n')
probe,menu=probe.split('// touch_menu.h\n')
menu,constants=menu.split('// game_constants.h\n')
constants,wire=constants.split('// wire.go\n')
for name,code in [('layout.glsl',glsl),('scene_limits.h',limits),('abi.h',abi),
                  ('probe_abi.h',probe),('touch_menu.h',menu),
                  ('geometry.h',geometry),('game_constants.h',constants),('wire.go',wire)]:
    path=root/name
    if not path.exists() or path.read_text()!=code:
        path.write_text(code)
# Go-only builds use the checked-in file without installing Zig.
# The downloadable client source archive includes only the LAN dealer.
server=Path('server/wire.go')
if Path('server/main.go').is_file() and (not server.exists() or server.read_text()!=wire):
    sys.exit(f"Outdated server/wire.go. Review the protocol change and copy {root/'wire.go'} to {server}.")
PY
