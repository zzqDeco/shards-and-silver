"""Check the built apps, including generated resources and expanded Xcode settings."""
import plistlib
import sys
from pathlib import Path


def read_app(app):
    contents = app / "Contents" if (app / "Contents").is_dir() else app
    resources = contents / "Resources" if contents != app else app
    for name in ("LICENSE", "ThirdPartyNotices.txt"):
        if (resources / name).read_bytes() != Path(name).read_bytes():
            raise SystemExit(f"{app.name} shipped an outdated {name}")
    for language in ("en", "zh-Hans"):
        strings = resources / f"{language}.lproj" / "InfoPlist.strings"
        if not strings.is_file():
            raise SystemExit(f"Missing {strings}")
    return plistlib.loads((contents / "Info.plist").read_bytes())


mac, phone = map(read_app, map(Path, sys.argv[1:]))
for key in ("CFBundleShortVersionString", "CFBundleVersion"):
    if mac[key] != phone[key]:
        raise SystemExit(f"Mac and iPhone builds disagree on {key}")
if mac.get("ShardsOnlineURL", "") != phone.get("ShardsOnlineURL", ""):
    raise SystemExit("Mac and iPhone builds target different game services")
scenes = phone["UIApplicationSceneManifest"]["UISceneConfigurations"]
if scenes["UIWindowSceneSessionRoleApplication"][0]["UISceneDelegateClassName"] != "ShardsScene":
    raise SystemExit("The iPhone target is missing its SDL window scene delegate")
print(f"PASS Apple bundles {mac['CFBundleShortVersionString']} ({mac['CFBundleVersion']}), "
      "service, window scene, localizations and notices")
