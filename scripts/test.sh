#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scripts/deps.sh macosx
scripts/libs.sh macosx
scripts/generate.sh build/macosx
scripts/zig.sh test src/hud.zig -lc
scripts/zig.sh test src/lesson.zig -lc
scripts/zig.sh test src/story_sound_test.zig -lc --test-filter story_sound_test
scripts/zig.sh test src/login_test.zig -lc --test-filter login_test
scripts/zig.sh test src/game_input.zig -lc --test-filter game_input
scripts/zig.sh test src/online_test.zig -lc --test-filter online_test
scripts/zig.sh test src/ui.zig -lc
scripts/zig.sh test src/draw.zig -lc
scripts/zig.sh test src/motion_mixer_test.zig -lc
scripts/zig.sh test src/world.zig -lc --test-filter scene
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
if [[ ! -d server && -z ${CI:-} ]]; then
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
# The noninteractive release gate checks the player transport, one ranked
# timeout, and both sides of a journal rollover with disposable accounts.
go test -count=1 -v -run '^(TestProcessLedger|TestRankedTimeoutCommitAndReplay|TestPublishedStateSurvivesDirectorySyncError|TestJournal.*|TestPortableJournalWithPendingEntry|TestPrivateAuthority)$' .
