#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p captures build/macosx
scripts/deps.sh macosx
scripts/libs.sh macosx
scripts/east.sh macosx
d=build/macosx
generated="$d"
if [[ ${1:-} == study ]]; then
  generated=build/riichi-study
  scripts/shaders.sh riichi-study art/studies/ivory.glb
else
  scripts/shaders.sh macosx
fi
mvk=.deps/MoltenVK/MoltenVK
driver=${DRIVER:-kosmic}
if [[ "$driver" == kosmic ]]; then
  scripts/kosmic.sh
  lib=.deps/sdk/macOS/lib
  cp -L "$lib/libvulkan.1.dylib" "$lib/libvulkan_kosmickrisp.dylib" "$d/"
  sed 's@../../../lib/@./@' .deps/sdk/macOS/share/vulkan/icd.d/libkosmickrisp_icd.json > "$d/libkosmickrisp_icd.json"
  link=(-DKOSMIC -L"$lib" -lvulkan)
elif [[ "$driver" == molten ]]; then
  cp "$mvk"/dynamic/dylib/macOS/libMoltenVK.dylib "$d/"
  link=(-L"$d" -lMoltenVK)
else exit 1; fi
root=src/game.zig
flags=(-O2)
exe="$d/Shards"
if [[ ${1:-} == study ]]; then
  flags+=(-DSHARDS_TEST -I"$generated")
  root=src/riichi_study.zig
  exe="$d/Riichi-study"
elif [[ ${1:-} == test ]]; then
  flags+=(-DSHARDS_TEST)
  root=src/probe.zig
  exe="$d/Shards-test"
fi
scripts/zig.sh build-obj -target aarch64-macos.14.0 -O ReleaseFast -lc --dep collection -Mroot="$root" -Mcollection="$generated/collection.zig" -femit-bin="$generated/game.o"
clang++ "${flags[@]}" -std=c++17 -fno-rtti -DNDEBUG -DJPH_OBJECT_LAYER_BITS=16 -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE -mmacosx-version-min=14.0 -I.deps -I.deps/JoltPhysics-5.7.0 -I"$d" -I"$mvk/include" -I"$d/sdl/include/SDL2" -I.deps/SDL2-2.32.10/include src/main.cpp src/lan.cpp src/vk.cpp src/font.cpp src/physics.cpp src/audio.mm src/language.mm -fobjc-arc src/relay.mm -framework Foundation "$generated/game.o" "$d/libeast.a" "$d/jolt/libJolt.a" "$d/sdl/libSDL2.a" -framework Cocoa -framework IOKit -framework Carbon -framework AVFoundation -framework CoreVideo -framework CoreAudio -framework AudioToolbox -framework QuartzCore -framework CoreGraphics -framework CoreText -framework GameController "${link[@]}" -Wl,-rpath,@executable_path -Wl,-rpath,@executable_path/../Frameworks -o "$exe"
if [[ "$root" != src/game.zig ]]; then exit 0; fi
printf '%s\n' "$driver" > "$d/driver.txt"
scripts/bundle.sh
