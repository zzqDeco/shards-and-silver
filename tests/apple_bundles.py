"""Check the built apps, including generated resources and expanded Xcode settings."""
import plistlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "scripts"))
from endpoint import valid_endpoint


def read_app(app):
    contents = app / "Contents" if (app / "Contents").is_dir() else app
    resources = contents / "Resources" if contents != app else app
    for name in ("LICENSE", "ThirdPartyNotices.txt"):
        if (resources / name).read_bytes() != (ROOT / name).read_bytes():
            raise SystemExit(f"{app.name} shipped an outdated {name}")
    for language in ("en", "zh-Hans"):
        strings = resources / f"{language}.lproj" / "InfoPlist.strings"
        if not strings.is_file():
            raise SystemExit(f"Missing {strings}")
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    services = info.get("NSBonjourServices")
    if not isinstance(services, list) or "_shardstable._tcp" not in services:
        raise SystemExit(f"{app.name} is missing the table discovery service in NSBonjourServices")
    usage = info.get("NSLocalNetworkUsageDescription")
    if not isinstance(usage, str) or not usage.strip():
        raise SystemExit(f"{app.name} is missing NSLocalNetworkUsageDescription")
    if not valid_endpoint(info.get("ShardsOnlineURL", "")):
        raise SystemExit(f"{app.name} has an invalid ShardsOnlineURL")
    previous = info.get("ShardsPreviousOnlineURL", "")
    if previous:
        current = info.get("ShardsOnlineURL", "")
        path = "/shards/v1/play"
        if not valid_endpoint(previous) or not current.endswith(":9445" + path) or previous not in (
            current.replace(":9445/", "/"), current.replace(":9445/", ":443/")
        ):
            raise SystemExit(f"{app.name} has an untrusted login migration")
    return info


mac, phone = map(read_app, map(Path, sys.argv[1:]))
for key in ("CFBundleShortVersionString", "CFBundleVersion"):
    if mac[key] != phone[key]:
        raise SystemExit(f"Mac and iPhone builds disagree on {key}")
if mac.get("ShardsOnlineURL", "") != phone.get("ShardsOnlineURL", ""):
    raise SystemExit("Mac and iPhone builds target different game services")
if mac.get("ShardsPreviousOnlineURL", "") != phone.get("ShardsPreviousOnlineURL", ""):
    raise SystemExit("Mac and iPhone builds disagree on the previous game endpoint")
scenes = phone["UIApplicationSceneManifest"]["UISceneConfigurations"]
if scenes["UIWindowSceneSessionRoleApplication"][0]["UISceneDelegateClassName"] != "ShardsScene":
    raise SystemExit("The iPhone target is missing its SDL window scene delegate")
print(f"PASS Apple bundles {mac['CFBundleShortVersionString']} ({mac['CFBundleVersion']}), "
      "service, LAN permissions, window scene, localizations and notices")
