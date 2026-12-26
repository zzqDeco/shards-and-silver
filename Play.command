#!/bin/bash
# Finder opens the Mac game. Other targets must be selected explicitly.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/usr/local/go/bin"

case ${1:-mac} in
  mac)
    app="build/lan/Shards & Silver.app"
    if [[ ! -x "$app/Contents/MacOS/Shards" ]]; then
      if [[ -x scripts/build.sh ]]; then
        if [[ -n ${SHARDS_ONLINE_URL:-} || -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
          export SHARDS_ONLINE_URL="${SHARDS_ONLINE_URL:-}"
          if [[ -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
            export SHARDS_PREVIOUS_ONLINE_URL
          fi
          python3 -B scripts/endpoint.py
        fi
        scripts/build.sh
      else
        # The Mac release contains the executable and fetches its runtime once.
        if [[ -z ${SHARDS_ONLINE_URL:-} ]]; then
          echo "Enter your host's game address, for example wss://games.example.org/shards/v1/play"
          IFS= read -r SHARDS_ONLINE_URL || exit 2
        fi
        export SHARDS_ONLINE_URL
        if [[ -n ${SHARDS_PREVIOUS_ONLINE_URL:-} ]]; then
          export SHARDS_PREVIOUS_ONLINE_URL
        fi
        python3 -B scripts/endpoint.py
        scripts/kosmic.sh
        scripts/bundle.sh
      fi
    fi
    exec open "$app"
    ;;
  sim|iphone)
    if [[ ! -x scripts/ios.sh ]]; then
      echo 'Use the source checkout or the iOS source archive for iPhone targets.' >&2
      exit 2
    fi
    target=$1
    shift
    if [[ $target == sim ]]; then exec scripts/"Play Simulator.command" "$@"; fi
    exec scripts/install-phone.sh "$@"
    ;;
  -h|--help) echo 'Usage: ./Play.command [mac | sim [game arguments...] | iphone]' ;;
  *) echo 'Expected mac, sim or iphone. Try ./Play.command --help.' >&2; exit 2 ;;
esac
