#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scripts/deps.sh macosx
scripts/libs.sh macosx
scripts/zig.sh build-obj src/check_main.zig -target aarch64-macos.14.0 -O ReleaseFast -lc -femit-bin=build/logic.o
clang++ -O2 -std=c++17 -fno-rtti -DNDEBUG -DSHARDS_PROBES -DJPH_OBJECT_LAYER_BITS=16 -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE -I.deps/JoltPhysics-5.7.0 -Isrc src/physics.cpp tests/logic.cpp build/logic.o build/macosx/jolt/libJolt.a -o build/test
build/test
clang++ -O2 -std=c++17 -I.deps tests/audio.mm -framework Foundation -framework CoreAudio -framework AudioToolbox -o build/test-audio
build/test-audio
