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
mkdir "$mac/macos" "$mac/ios"
cp -R ios/{en,zh-Hans}.lproj "$mac/ios/"
cp macos/{Info.plist,Crest.icns} "$mac/macos/"
cp LICENSE ThirdPartyNotices.txt "$mac/"
cp scripts/{bundle,kosmic}.sh scripts/endpoint.py "$mac/scripts/"
cp build/macosx/{Shards,driver.txt} "$mac/build/macosx/"
grep -qx kosmic "$mac/build/macosx/driver.txt"
cp Play.command "$mac/"
out="$PWD/build/packages"
(cd "$work" && zip -qr mac.zip Shards-Mac)
mv "$work/mac.zip" "$out/Shards-$version-macOS-arm64.zip"
# Use an explicit source allowlist even when packaging in a signed local checkout.
python3 - "$out/Shards-$version-iOS-source.zip" <<'PY'
import sys,zipfile,pathlib
roots=['src','scripts','shaders','ios','tests','macos','docs','tables/catalog.json','Shards.xcodeproj','project.yml','LICENSE','ThirdPartyNotices.txt','README.md','CONTRIBUTING.md','Play.command']
# Keep the editable sources next to the GLBs without including Blender backups.
roots.extend(['server/go.mod','server/go.sum','server/riichi','server/lanhost'])
roots.extend(['art/README.md', 'art/export.py', *sorted(pathlib.Path('art').glob('*.blend'))])
with zipfile.ZipFile(sys.argv[1],'w',zipfile.ZIP_DEFLATED) as out:
    for name in roots:
        node=pathlib.Path(name)
        for f in sorted(node.rglob('*')) if node.is_dir() else [node]:
            if not f.is_file() or f.is_symlink() or '__pycache__' in f.parts or 'xcuserdata' in f.parts or f.name in ('.DS_Store','Local.xcconfig'): continue
            lower=f.name.lower()
            if lower=='.env' or lower.startswith('.env.') or lower.endswith('.env') or f.suffix.lower() in ('.p12','.cer','.key','.mobileprovision','.pem','.xcuserstate'):
                raise SystemExit(f'Unexpected private file: {f}')
            out.write(f,'Shards-iOS/'+str(f))
PY
(cd "$out" && shasum -a256 "Shards-$version-macOS-arm64.zip" "Shards-$version-iOS-source.zip" > "SHA256SUMS-$version.txt")
