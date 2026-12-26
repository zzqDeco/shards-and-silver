"""Unit tests for endpoint validation and Apple bundle migration checks."""
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT / "tests"))

import apple_bundles
import endpoint


def make_bundle(root, *, is_mac, info_overrides=None):
    app = root / ("Shards & Silver.app" if is_mac else "Shards.app")
    contents = app / "Contents" if is_mac else app
    resources = contents / "Resources" if is_mac else app
    resources.mkdir(parents=True, exist_ok=True)
    for name in ("LICENSE", "ThirdPartyNotices.txt"):
        (resources / name).write_bytes((ROOT / name).read_bytes())
    for language in ("en", "zh-Hans"):
        strings = resources / f"{language}.lproj" / "InfoPlist.strings"
        strings.parent.mkdir(parents=True, exist_ok=True)
        strings.write_text('CFBundleDisplayName = "Shards & Silver";\n', encoding="utf-8")
    info = {
        "CFBundleShortVersionString": "0.3.1",
        "CFBundleVersion": "20",
        "NSBonjourServices": ["_shardstable._tcp"],
        "NSLocalNetworkUsageDescription": "Connect to friends on your local network.",
    }
    if not is_mac:
        info["UIDeviceFamily"] = [1]
        info["UIApplicationSceneManifest"] = {
            "UISceneConfigurations": {
                "UIWindowSceneSessionRoleApplication": [
                    {"UISceneDelegateClassName": "ShardsScene"}
                ]
            }
        }
    if info_overrides:
        for key, value in info_overrides.items():
            if value is None:
                info.pop(key, None)
            else:
                info[key] = value
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    return app


class EndpointValidation(unittest.TestCase):
    def test_valid_endpoints(self):
        for url in (
            "",
            "wss://example.org/shards/v1/play",
            "wss://game.example.org:443/shards/v1/play",
            "wss://game.example.org:9445/shards/v1/play",
            "wss://localhost:9443/shards/v1/play",
            "wss://127.0.0.1:9445/shards/v1/play",
            "wss://[::1]:9445/shards/v1/play",
            "wss://[2001:db8::1]/shards/v1/play",
            "wss://example.org./shards/v1/play",
        ):
            with self.subTest(url=url):
                self.assertTrue(endpoint.valid_endpoint(url))

    def test_reject_injection_and_malformed_endpoints(self):
        bad_urls = (
            None,
            123,
            "ws://example.org/shards/v1/play",
            "https://example.org/shards/v1/play",
            "WSS://example.org/shards/v1/play",
            "wss://user@example.org/shards/v1/play",
            "wss://example.org/shards/v1/play?x=1",
            "wss://example.org/shards/v1/play#frag",
            "wss://example.org/other",
            # XML / plist injection
            "wss://example.org</string><key>X</key><string>/shards/v1/play",
            "wss://a&b.example.org/shards/v1/play",
            'wss://a"b.example.org/shards/v1/play',
            "wss://a'b.example.org/shards/v1/play",
            # Xcode build-setting injection
            "wss://$(PRODUCT_NAME).example.org/shards/v1/play",
            "wss://example.org:$(PORT)/shards/v1/play",
            "wss://${HOST}/shards/v1/play",
            # Whitespace and control characters
            " wss://example.org/shards/v1/play",
            "wss://example.org/shards/v1/play ",
            "wss://example.org/shards/v1/play\n",
            "wss://example.org\t/shards/v1/play",
            "wss://example.org\r/shards/v1/play",
            "wss://example.org\x00/shards/v1/play",
            # Zero, leading-zero, empty, and out-of-range ports
            "wss://example.org:/shards/v1/play",
            "wss://example.org:0/shards/v1/play",
            "wss://example.org:00/shards/v1/play",
            "wss://example.org:0443/shards/v1/play",
            "wss://example.org:09445/shards/v1/play",
            "wss://example.org:65536/shards/v1/play",
            "wss://example.org:99999/shards/v1/play",
            # Invalid IPv6 literals
            "wss://[]/shards/v1/play",
            "wss://[::::]/shards/v1/play",
            "wss://[1::2::3]/shards/v1/play",
            "wss://[1:2:3:4:5:6:7:8:9]/shards/v1/play",
            "wss://[127.0.0.1]/shards/v1/play",
            "wss://[::ffff:999.0.0.1]/shards/v1/play",
            "wss://[fe80::1%eth0]/shards/v1/play",
            # Invalid DNS labels / lengths
            "wss://-bad.example.org/shards/v1/play",
            "wss://bad-.example.org/shards/v1/play",
            "wss://a..b.example.org/shards/v1/play",
            f"wss://{'a' * 64}.example.org/shards/v1/play",
            f"wss://{'.'.join(['a' * 50] * 6)}/shards/v1/play",
        )
        for url in bad_urls:
            with self.subTest(url=url):
                self.assertFalse(endpoint.valid_endpoint(url))

    def test_previous_endpoint_migration(self):
        for current, previous in (
            ("", ""),
            ("wss://game.example.org/shards/v1/play", ""),
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org:443/shards/v1/play"),
            ("wss://[::1]:9445/shards/v1/play", "wss://[::1]/shards/v1/play"),
            ("wss://[::1]:9445/shards/v1/play", "wss://[::1]:443/shards/v1/play"),
        ):
            with self.subTest(current=current, previous=previous):
                self.assertTrue(endpoint.valid_previous_endpoint(current, previous))

        rejected = (
            # Downgrade from :9445 back to :443
            ("wss://game.example.org/shards/v1/play", "wss://game.example.org:9445/shards/v1/play"),
            ("wss://game.example.org:443/shards/v1/play", "wss://game.example.org:9445/shards/v1/play"),
            # Cross-host migration
            ("wss://game.example.org:9445/shards/v1/play", "wss://other.example.org/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://GAME.EXAMPLE.ORG/shards/v1/play"),
            # Non-9445 destination or non-443 source
            ("wss://game.example.org:9443/shards/v1/play", "wss://game.example.org/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org:8443/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org:9445/shards/v1/play"),
            # Missing current endpoint
            ("", "wss://game.example.org/shards/v1/play"),
            # Leading-zero port, invalid IPv6, XML / Xcode injection
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org:0443/shards/v1/play"),
            ("wss://[::::]:9445/shards/v1/play", "wss://[::::]/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://$(HOST)/shards/v1/play"),
            ("wss://game.example.org:9445/shards/v1/play", "wss://game.example.org</string>/shards/v1/play"),
        )
        for current, previous in rejected:
            with self.subTest(current=current, previous=previous):
                self.assertFalse(endpoint.valid_previous_endpoint(current, previous))

    def test_cli_contract(self):
        with patch.dict(os.environ, {"SHARDS_ONLINE_URL": "wss://game.example.org/shards/v1/play"}, clear=True):
            endpoint.main([])
        with patch.dict(os.environ, {
            "SHARDS_ONLINE_URL": "wss://game.example.org:9445/shards/v1/play",
            "SHARDS_PREVIOUS_ONLINE_URL": "wss://game.example.org/shards/v1/play",
        }, clear=True):
            endpoint.main([])
            endpoint.main(["--previous"])
        with patch.dict(os.environ, {"SHARDS_ONLINE_URL": "wss://game.example.org:9445/shards/v1/play"}, clear=True):
            endpoint.main(["--previous", "wss://game.example.org:443/shards/v1/play"])
            with self.assertRaises(SystemExit):
                endpoint.main(["--previous"])
        for bad_env in (
            {},
            {"SHARDS_ONLINE_URL": ""},
            {"SHARDS_PREVIOUS_ONLINE_URL": "wss://game.example.org/shards/v1/play"},
            {"SHARDS_ONLINE_URL": "wss://game.example.org:0443/shards/v1/play"},
            {
                "SHARDS_ONLINE_URL": "wss://game.example.org/shards/v1/play",
                "SHARDS_PREVIOUS_ONLINE_URL": "wss://game.example.org:9445/shards/v1/play",
            },
            {
                "SHARDS_ONLINE_URL": "wss://game.example.org:9445/shards/v1/play",
                "SHARDS_PREVIOUS_ONLINE_URL": "wss://evil.example.org/shards/v1/play",
            },
        ):
            with self.subTest(env=bad_env), patch.dict(os.environ, bad_env, clear=True):
                with self.assertRaises(SystemExit):
                    endpoint.main([])

    def test_apple_bundles_previous_and_device_family(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for previous in (
                "wss://game.example.org/shards/v1/play",
                "wss://game.example.org:443/shards/v1/play",
            ):
                overrides = {
                    "ShardsOnlineURL": "wss://game.example.org:9445/shards/v1/play",
                    "ShardsPreviousOnlineURL": previous,
                }
                mac = make_bundle(root, is_mac=True, info_overrides=overrides)
                phone = make_bundle(root, is_mac=False, info_overrides=overrides)
                apple_bundles.check_bundles(mac, phone)

            for bad_overrides in (
                {
                    "ShardsOnlineURL": "wss://game.example.org/shards/v1/play",
                    "ShardsPreviousOnlineURL": "wss://game.example.org:9445/shards/v1/play",
                },
                {
                    "ShardsOnlineURL": "wss://game.example.org:9445/shards/v1/play",
                    "ShardsPreviousOnlineURL": "wss://other.example.org/shards/v1/play",
                },
                {
                    "ShardsOnlineURL": "wss://game.example.org:9445/shards/v1/play",
                    "ShardsPreviousOnlineURL": "wss://game.example.org:0443/shards/v1/play",
                },
                {
                    "ShardsOnlineURL": "wss://game.example.org:9445/shards/v1/play",
                    "ShardsPreviousOnlineURL": "wss://$(HOST)/shards/v1/play",
                },
                {
                    "ShardsOnlineURL": "wss://[::::]:9445/shards/v1/play",
                    "ShardsPreviousOnlineURL": "wss://[::::]/shards/v1/play",
                },
            ):
                with self.subTest(overrides=bad_overrides):
                    mac = make_bundle(root, is_mac=True, info_overrides=bad_overrides)
                    with self.assertRaises(SystemExit):
                        apple_bundles.read_app(mac)

            mac = make_bundle(root, is_mac=True)
            for bad_family in ([1, 2], [2], None):
                with self.subTest(family=bad_family):
                    phone = make_bundle(root, is_mac=False, info_overrides={"UIDeviceFamily": bad_family})
                    with self.assertRaises(SystemExit):
                        apple_bundles.check_bundles(mac, phone)


if __name__ == "__main__":
    unittest.main()
