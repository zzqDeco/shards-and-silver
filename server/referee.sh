#!/bin/bash
# Build the same game rules and rigid bodies without a renderer or a window.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${1:-macosx}
case "$sdk" in
  macosx)
    d=build/macosx
    scripts/libs.sh macosx
    target=aarch64-macos.14.0
    cxx=(clang++ -mmacosx-version-min=14.0)
    ;;
  linux)
    target=x86_64-linux-musl
    d=build/referee-linux
    mkdir -p "$d"
    zig=$(command -v zig || true)
    if [[ -z "$zig" || "$("$zig" version)" != 0.17.1 ]]; then zig="$PWD/.deps/zig-aarch64-macos-0.17.1/zig"; fi
    for cmd in ar ranlib;do
      printf '#!/bin/sh\nexec "%s" %s "$@"\n' "$zig" "$cmd" > "$d/$cmd"
      chmod +x "$d/$cmd"
    done
    cmake -G Ninja -S .deps/JoltPhysics-5.7.0/Build -B "$d/jolt" \
      -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
      -DCMAKE_CXX_COMPILER="$zig;c++;-target;$target" -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
      -DCMAKE_AR="$PWD/$d/ar" -DCMAKE_RANLIB="$PWD/$d/ranlib" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DINTERPROCEDURAL_OPTIMIZATION=OFF \
      -DGENERATE_DEBUG_SYMBOLS=OFF -DENABLE_ALL_WARNINGS=OFF -DENABLE_INSTALL=OFF \
      -DDEBUG_RENDERER_IN_DEBUG_AND_RELEASE=OFF -DPROFILER_IN_DEBUG_AND_RELEASE=OFF \
      -DJPH_USE_MTL=OFF -DJPH_USE_VK=OFF -DJPH_USE_DX12=OFF \
      -DUSE_SSE4_1=OFF -DUSE_SSE4_2=OFF -DUSE_AVX=OFF -DUSE_AVX2=OFF \
      -DUSE_LZCNT=OFF -DUSE_TZCNT=OFF -DUSE_F16C=OFF -DUSE_FMADD=OFF
    cmake --build "$d/jolt" --target Jolt -j 5
    cxx=("$zig" c++ -target "$target" -static)
    ;;
  *) exit 2 ;;
esac
scripts/generate.sh "$d"
scripts/zig.sh build-obj src/referee.zig -target "$target" -O ReleaseFast -lc -femit-bin="$d/referee.o"
"${cxx[@]}" -O2 -std=c++17 -fno-rtti -DNDEBUG -DSHARDS_HEADLESS -DJPH_OBJECT_LAYER_BITS=16 \
  -DJPH_OBJECT_STREAM -DJPH_USE_CPU_COMPUTE -I.deps/JoltPhysics-5.7.0 -I"$d" -Isrc \
  src/physics.cpp server/native/referee.cpp "$d/referee.o" "$d/jolt/libJolt.a" -o "$d/shards-referee"
