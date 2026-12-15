#!/bin/bash
# CI attaches the compiled Mac executable plus a pinned runtime installer.
# Neither the SDK nor iOS signing material goes in an archive.
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:-local}
[[ $version =~ ^[a-zA-Z0-9.]+$ ]]
mkdir -p build/packages
work=$(mktemp -d build/package.XXXXXX)
trap 'python3 -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$work"' EXIT
mac="$work/Shards-Mac"
mkdir -p "$mac"/{build/macosx,scripts}
mkdir "$mac/macos"
cp macos/{Info.plist,Crest.icns} "$mac/macos/"
cp ThirdPartyNotices.txt "$mac/"
cp scripts/{bundle,kosmic}.sh "$mac/scripts/"
cp build/macosx/{Shards,driver.txt} "$mac/build/macosx/"
grep -qx kosmic "$mac/build/macosx/driver.txt"
cat > "$mac/Play.command" <<'PLAY'
#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ ! -x 'build/lan/Shards & Silver.app/Contents/MacOS/Shards' ]]; then
  scripts/kosmic.sh
  scripts/bundle.sh
fi
open "build/lan/Shards & Silver.app"
PLAY
chmod +x "$mac/Play.command"
out="$PWD/build/packages"
(cd "$work" && zip -qr "$out/Shards-$version-macOS-arm64.zip" Shards-Mac)
# Use an explicit source allowlist even when packaging in a signed local checkout.
python3 - "$out/Shards-$version-iOS-source.zip" <<'PY'
import sys,zipfile,pathlib
roots=['src','scripts','shaders','ios','tests','macos','Shards.xcodeproj','project.yml','ThirdPartyNotices.txt','README.md','CONTRIBUTING.md','Play Simulator.command','Install iPhone.command','Play.command']
with zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED) as out:
    for name in roots:
        node=pathlib.Path(name)
        for f in sorted(node.rglob('*')) if node.is_dir() else [node]:
            if not f.is_file() or f.is_symlink() or 'xcuserdata' in f.parts or f.name in ('.DS_Store','Local.xcconfig'): continue
            if f.suffix in ('.p12','.cer','.key','.mobileprovision','.pem','.xcuserstate'): raise SystemExit('Unexpected private file')
            out.write(f,'Shards-iOS/'+str(f))
PY
(cd "$out" && shasum -a256 "Shards-$version-macOS-arm64.zip" "Shards-$version-iOS-source.zip" > "SHA256SUMS-$version.txt")
