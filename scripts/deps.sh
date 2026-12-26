#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .deps build
cd .deps
part=
stage=
cleanup() {
  if [[ -n ${part:-} ]]; then rm -f "$part"; fi
  if [[ -n ${stage:-} ]]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
get() {
  local name=$1 hash=$2 url=$3
  if ! test -s "$name"; then
    part="$name.part"
    if ! curl -fLsS --retry 4 "$url" -o "$part" \
       || ! echo "$hash  $part" | shasum -a 256 -c -; then
      rm -f "$part"
      part=
      return 1
    fi
    mv "$part" "$name"
    part=
  else
    echo "$hash  $name" | shasum -a 256 -c -
  fi
}
extract() {
  local archive=$1 dest=$2 inner=${3:-}
  stage=$(mktemp -d "${dest//\//_}.stage.XXXXXX")
  tar -xf "$archive" -C "$stage" || { rm -rf "$stage"; stage=; return 1; }
  mkdir -p "$(dirname "$dest")"
  rm -rf "$dest"
  if [[ -n $inner ]]; then
    mv "$stage/$inner" "$dest" || { rm -rf "$stage"; stage=; return 1; }
  else
    chmod 0755 "$stage"
    mv "$stage" "$dest" || { rm -rf "$stage"; stage=; return 1; }
  fi
  rm -rf "$stage"
  stage=
}
jolt=JoltPhysics-5.7.0
if [[ ! -d $jolt ]]; then
  get jolt.tgz 9a0a405f2375dc4bd9f72486c56e1cbc7794c6a62e42fc48fadea45dfc93dacc https://codeload.github.com/jrouwe/JoltPhysics/tar.gz/refs/tags/v5.7.0
  extract jolt.tgz "$jolt" "$jolt"
fi
if [[ ! -d SDL2-2.32.10 ]]; then
  get sdl.tgz 5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165 https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz
  extract sdl.tgz SDL2-2.32.10 SDL2-2.32.10
fi
base=https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2
if [[ ! -d MoltenVK ]]; then
  get mvk.tar f95765a6229cb7b915990a2890ce12ebe36a730b021545d3d52ae69ce4c4024e "$base/MoltenVK-macos.tar"
  extract mvk.tar MoltenVK MoltenVK
fi
if [[ $1 != macosx && ! -d all/MoltenVK ]]; then
  get all.tar 562a15a29bc358446a56a4091c5f7e08f604184187c1d34f712148b61ef17276 "$base/MoltenVK-all.tar"
  extract all.tar all/MoltenVK MoltenVK
fi
if [[ ! -x glsl/bin/glslang ]]; then
  get glsl.tgz acda3719606175cb4617ef6b510ddf5048d46b9106c7c4482c377b176cb43972 https://github.com/KhronosGroup/glslang/releases/download/16.7.0/glslang-16.7.0-macos-universal-release.tar.gz
  extract glsl.tgz glsl
fi
sokol=https://raw.githubusercontent.com/floooh/sokol/6658226af31cb10cc5857b188a10925a30409350
get sokol_audio.h e6fb7d85289a2cee2e6ed6b261f4a02f6f349d866b54d59d515b7e18815ac1e8 "$sokol/sokol_audio.h"
get sokol_time.h 0eeb8c1bc9ac2ec4438090f68e2ab0eb85d1daf10643158dec11383a8e8b1872 "$sokol/sokol_time.h"
