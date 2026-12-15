#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/lan/Shards & Silver.app"
if [[ ! -x "$app/Contents/MacOS/Shards" ]]; then scripts/build.sh; fi
open "$app"
