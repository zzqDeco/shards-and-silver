#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
sdk=${1:-macosx}
case $sdk in
  macosx) args=(-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0) ;;
  iphoneos|iphonesimulator) args=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY) ;;
  *) exit 2 ;;
esac
d=$PWD/build/$sdk
mkdir -p "$d"
configure() {
    cmake -G Ninja -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 "${args[@]}" "$@"
}
if [[ ! -f $d/jolt/libJolt.a ]]; then
    configure -S .deps/JoltPhysics-5.7.0/Build -B "$d/jolt" -DINTERPROCEDURAL_OPTIMIZATION=OFF -DGENERATE_DEBUG_SYMBOLS=OFF -DENABLE_ALL_WARNINGS=OFF -DDEBUG_RENDERER_IN_DEBUG_AND_RELEASE=OFF -DPROFILER_IN_DEBUG_AND_RELEASE=OFF -DJPH_USE_MTL=OFF -DJPH_USE_VK=OFF -DJPH_USE_DX12=OFF -DENABLE_INSTALL=OFF > "$d/configure.log"
    cmake --build "$d/jolt" --target Jolt -j 6 > "$d/jolt.log" || { tail -30 "$d/jolt.log"; exit 1; }
fi
if [[ ! -f $d/sdl/libSDL2.a ]]; then
    configure -S .deps/SDL2-2.32.10 -B "$d/sdl" -DSDL_STATIC=ON -DSDL_SHARED=OFF -DSDL_TEST=OFF -DSDL_VULKAN=ON -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF -DSDL_RENDER_METAL=OFF -DSDL_HIDAPI=OFF -DSDL_JOYSTICK=OFF -DSDL_HAPTIC=OFF -DSDL_SENSOR=OFF >> "$d/configure.log"
    cmake --build "$d/sdl" --target SDL2-static SDL2main -j 6 > "$d/sdl.log" || { tail -30 "$d/sdl.log"; exit 1; }
fi
