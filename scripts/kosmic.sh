#!/bin/bash
# Extract the Vulkan loader and ICD from the verified SDK, without a system install.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .deps
cd .deps
if [[ -f sdk/macOS/lib/libvulkan_kosmickrisp.dylib ]]; then exit 0; fi
version=1.4.363.1
sha='a65c707cf0a32bf8c2ca6b9af1985b7af61dbadfc19b352dae51a323f3a547a6'
part=
stage=
cleanup() {
  if [[ -n ${part:-} ]]; then rm -f "$part"; fi
  if [[ -n ${stage:-} ]]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
if [[ ! -f sdk.zip ]]; then
  part=sdk.zip.part
  if ! curl -fLsS --retry 4 "https://sdk.lunarg.com/sdk/download/$version/mac/vulkansdk-macos-$version.zip" -o "$part" \
     || ! echo "$sha  $part" | shasum -a 256 -c -; then
    rm -f "$part"
    part=
    exit 1
  fi
  mv "$part" sdk.zip
  part=
else
  echo "$sha  sdk.zip" | shasum -a 256 -c -
fi
stage=$(mktemp -d sdk.stage.XXXXXX)
component="$stage/vulkan.7z"
mkdir -p "$stage/sdk"
python3 - "$component" <<'PY'
import zipfile,struct,pathlib,sys
with zipfile.ZipFile("sdk.zip") as z:
    data=z.read(next(s for s in z.namelist() if s.endswith("/installer.dat")))
# Qt IFW stores the components as self-contained 7z archives.
i=data.find(b"7z\xbc\xaf\x27\x1c")
while i>=0:
    offset,size=struct.unpack_from("<QQ",data,i+12)
    end=i+32+offset+size
    if 100_000_000<end-i<=len(data)-i:
        pathlib.Path(sys.argv[1]).write_bytes(data[i:end])
        break
    i=data.find(b"7z\xbc\xaf\x27\x1c",i+6)
else:
    raise SystemExit("SDK component archive not found")
PY
bsdtar -xf "$component" -C "$stage/sdk" 'macOS/lib/libvulkan*' 'macOS/share/vulkan/icd.d/*' 'macOS/share/vulkan/explicit_layer.d/*' 'macOS/bin/vulkaninfo' 'macOS/share/vulkan/registry/vk.xml'
rm -rf sdk
mv "$stage/sdk" sdk
rm -rf "$stage"
stage=
