#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
if [[ -f server/main.go ]]; then
  python3 -B scripts/table_catalog.py --check
  python3 -B -m unittest discover -s tests -p 'test_*.py'
else
  python3 -B tests/test_profile.py
  python3 -B tests/test_endpoint.py
fi
scripts/deps.sh macosx
scripts/libs.sh macosx
scripts/east.sh macosx
scripts/generate.sh build/macosx
python3 -B scripts/pack_art.py build/macosx
scripts/zig.sh test -lc --dep collection -Mroot=src/hud.zig -Mcollection=build/macosx/collection.zig
scripts/zig.sh test src/riichi.zig
scripts/zig.sh test -lc --dep collection -Mroot=src/riichi_ui.zig -Mcollection=build/macosx/collection.zig --test-filter riichi_ui
scripts/zig.sh test src/lesson.zig -lc
scripts/zig.sh test src/story_sound_test.zig -lc --test-filter story_sound_test
scripts/zig.sh test src/login_test.zig -lc --test-filter login_test
scripts/zig.sh test src/game_input.zig -lc --test-filter game_input
scripts/zig.sh test src/online_test.zig -lc --test-filter online_test build/macosx/libeast.a
scripts/zig.sh test src/ui.zig -lc
scripts/zig.sh test src/draw.zig -lc
scripts/zig.sh test -lc --dep collection -Mroot=src/motion_mixer_test.zig -Mcollection=build/macosx/collection.zig
scripts/zig.sh test -lc --dep collection -Mroot=src/effects.zig -Mcollection=build/macosx/collection.zig
scripts/zig.sh test -lc --dep collection -Mroot=src/world.zig -Mcollection=build/macosx/collection.zig --test-filter scene
scripts/build.sh study
scripts/zig.sh test -lc --dep collection -Mroot=src/riichi_study.zig -Mcollection=build/riichi-study/collection.zig --test-filter 'study ' --test-filter 'scene riichi' --test-filter 'scene indexed bank'
# test-logic runs checks.zig, including routes_test.zig against the real Jolt world.
scripts/zig.sh build-obj src/check_main.zig -target aarch64-macos.14.0 -O ReleaseFast -lc -femit-bin=build/logic.o
clang++ -O2 -std=c++17 -fno-rtti -DNDEBUG -DSHARDS_PROBES -DJPH_OBJECT_LAYER_BITS=16 -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE -I.deps/JoltPhysics-5.7.0 -Isrc -Ibuild/macosx -c src/physics.cpp -o build/test-physics.o
# Keep Jolt's release ABI above, but enable assertions in every test executable.
test_cxx=(clang++ -O2 -std=c++17 -UNDEBUG -Ibuild/macosx)
for name in logic bounce; do
  objects=(build/test-physics.o build/macosx/jolt/libJolt.a)
  if [[ $name == logic ]];then objects=(build/logic.o "${objects[@]}");fi
  "${test_cxx[@]}" -DSHARDS_PROBES -Isrc "tests/$name.cpp" "${objects[@]}" -o "build/test-$name"
  "build/test-$name"
done
scripts/zig.sh build-obj src/listener.zig -target aarch64-macos.14.0 -O ReleaseFast -lc -femit-bin=build/listener.o
"${test_cxx[@]}" -fobjc-arc -DSHARDS_TEST -I.deps tests/audio.mm build/listener.o -framework Foundation -framework CoreAudio -framework AudioToolbox -o build/test-audio
build/test-audio
"${test_cxx[@]}" tests/transport.cpp -o build/test-transport
build/test-transport
"${test_cxx[@]}" -fobjc-arc tests/relay.mm -framework Foundation -framework AppKit -o build/test-relay
build/test-relay
"${test_cxx[@]}" tests/fingers.cpp -o build/test-fingers
build/test-fingers
"${test_cxx[@]}" -Isrc src/font.cpp tests/font.cpp -framework CoreText -framework CoreGraphics -framework CoreFoundation -o build/test-font
build/test-font

# The downloadable iOS source archive contains only the client.
if [[ ! -f server/main.go && -z ${CI:-} ]]; then
  echo "Skipping loopback login test (requires the server source checkout)"
  exit 0
fi
server/referee.sh macosx
"${test_cxx[@]}" -fobjc-arc tests/player.mm -framework Foundation -framework AppKit -o build/player-probe
# Exercise registration, chapter saves and account switching outside real preferences.
lesson_dir=$(mktemp -d)
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$lesson_dir"' EXIT
SHARDS_ONLINE_URL=ws://127.0.0.1:1/shards/v1/play SHARDS_TEST_LOGIN_PATH="$lesson_dir" build/player-probe lessons
export SHARDS_REFEREE="$PWD/build/macosx/shards-referee"
export SHARDS_PLAYER_PROBE="$PWD/build/player-probe"
export SHARDS_SERVICE="$PWD/build/isolated-service"
cd server
go build -buildvcs=false -o "$SHARDS_SERVICE" .
go vet ./...
go test -race -count=1 ./riichi
go test -count=1 ./...
