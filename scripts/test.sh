#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scripts/deps.sh macosx
scripts/libs.sh macosx
scripts/generate.sh build/macosx
scripts/zig.sh test src/hud.zig -lc
scripts/zig.sh test src/login_test.zig -lc --test-filter login_test
scripts/zig.sh test src/ui.zig -lc
scripts/zig.sh test src/draw.zig -lc
scripts/zig.sh test src/motion.zig -lc
scripts/zig.sh build-obj src/check_main.zig -target aarch64-macos.14.0 -O ReleaseFast -lc -femit-bin=build/logic.o
clang++ -O2 -std=c++17 -fno-rtti -DNDEBUG -DSHARDS_PROBES -DJPH_OBJECT_LAYER_BITS=16 -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE -I.deps/JoltPhysics-5.7.0 -Isrc -Ibuild/macosx -c src/physics.cpp -o build/test-physics.o
for name in logic bounce; do
  objects=(build/test-physics.o build/macosx/jolt/libJolt.a)
  if [[ $name == logic ]];then objects=(build/logic.o "${objects[@]}");fi
  clang++ -O2 -std=c++17 -DSHARDS_PROBES -Isrc "tests/$name.cpp" "${objects[@]}" -o "build/test-$name"
  "build/test-$name"
done
scripts/zig.sh build-obj src/listener.zig -target aarch64-macos.14.0 -O ReleaseFast -lc -femit-bin=build/listener.o
clang++ -O2 -std=c++17 -DSHARDS_TEST -I.deps tests/audio.mm build/listener.o -framework Foundation -framework CoreAudio -framework AudioToolbox -o build/test-audio
build/test-audio
clang++ -O2 -std=c++17 tests/transport.cpp -o build/test-transport
build/test-transport
clang++ -O2 -std=c++17 tests/fingers.cpp -o build/test-fingers
build/test-fingers
clang++ -O2 -std=c++17 -Isrc src/font.cpp tests/font.cpp -framework CoreText -framework CoreGraphics -framework CoreFoundation -o build/test-font
build/test-font
