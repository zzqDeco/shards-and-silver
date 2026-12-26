"""Offline checks for the released table catalog and the proposed variant format."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts import table_catalog as catalog


class TableCatalog(unittest.TestCase):
    def setUp(self):
        self.doc = catalog.read_document(catalog.CATALOG)

    def test_stable_bindings_and_both_generated_sources(self):
        self.doc["maps"].reverse()
        self.doc["games"].reverse()
        rows = catalog.validate_catalog(self.doc)
        self.assertEqual([(r["key"], r["builtin_key"], r["game"], r["id"],
                           r["title"]["en"], r["title"]["zh"]) for r in rows], [
            (0, 0, "crest", "gatehouse", "Gatehouse", "门楼"),
            (1, 1, "crest", "twin_span", "Twin Span", "双跨桥"),
            (2, 2, "riichi", "jade_court", "Tavern Table", "酒馆木桌"),
            (3, 2, "riichi", "ember_court", "Tavern Table", "酒馆木桌"),
        ])
        self.assertEqual([r["match_key"] for r in rows], [0, 1, 2, 2])
        catalog.generate(rows, check=True)

    def test_ranked_draw_has_one_pool_per_game(self):
        rows = catalog.validate_catalog(self.doc)
        self.assertEqual(catalog.ranked_pools(rows), {"crest": [0, 1], "riichi": [2]})
        rows[1]["modes"] = ["casual"]
        rows.append(dict(rows[2], key=4, source="community"))
        self.assertEqual(catalog.ranked_pools(rows), {"crest": [0], "riichi": [2]})

    def test_reject_unsupported_games_and_modes(self):
        for index, field, value in (
            (0, "id", "poker"), (0, "source", "community"), (0, "rule_version", True),
            (1, "rules", "crest_three_rounds"), (1, "rule_version", 2), (1, "script", "local"),
        ):
            with self.subTest(field=field), self.assertRaises(ValueError):
                doc = copy.deepcopy(self.doc)
                doc["games"][index][field] = value
                catalog.validate_catalog(doc)
        for index, mode, field, value in (
            (0, "lan", "players", [1, 2, 3, 4]), (0, "casual", "players", [4.0]),
            (0, "ranked", "authority", "host"), (1, "casual", "authority", "host"),
            (1, "ranked", "players", [2, 4]), (1, "lan", "players", [3, 4]), (1, "lan", "authority", "server"),
        ):
            with self.subTest(mode=mode, field=field), self.assertRaises(ValueError):
                doc = copy.deepcopy(self.doc)
                doc["games"][index]["modes"].setdefault(mode, {})[field] = value
                catalog.validate_catalog(doc)

    def test_reject_rebinding_and_reserved_keys(self):
        for field, value in (
            ("key", -1), ("key", False), ("key", 255), ("key", 256), ("key", 1),
            ("game", "riichi"), ("source", "community"), ("id", "twin_span"),
            ("rule_version", 2), ("builtin", "crest_twin_span"), ("builtin", "riichi_ember"),
            ("modes", ["lan", "ranked"]), ("approved", True),
        ):
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                doc = copy.deepcopy(self.doc)
                doc["maps"][0][field] = value
                catalog.validate_catalog(doc)
        for section in ("games", "maps"):
            with self.subTest(section=section), self.assertRaises(ValueError):
                doc = copy.deepcopy(self.doc)
                doc[section][1] = doc[section][0]
                catalog.validate_catalog(doc)

    def test_documented_community_proposal(self):
        text = (catalog.ROOT / "docs/table-games.md").read_text(encoding="utf-8")
        doc = json.loads(text.split("```json\n")[1].split("```")[0])
        self.assertEqual(catalog.check_community(doc), 2)
        doc["map"].update(game="crest", builtin="crest_twin_span")
        self.assertEqual(catalog.check_community(doc), 1)
        with self.assertRaises(ValueError):
            catalog.validate_catalog(doc)

    def test_reviewed_community_release_only_in_casual(self):
        from unittest.mock import patch
        entry = dict(self.doc["maps"][2], key=4, id="willow", source="community", modes=["casual"])
        self.doc["maps"].append(entry)
        with self.assertRaises(ValueError):
            catalog.validate_catalog(self.doc)
        with patch.dict(catalog.COMMUNITY, {4: ("willow", "riichi", "riichi_jade")}):
            rows = catalog.validate_catalog(self.doc)
            self.assertEqual(rows[-1]["builtin_key"], 2)
            self.assertEqual(rows[-1]["match_key"], 4)
            self.assertEqual(catalog.ranked_pools(rows)["riichi"], [2])
            entry["modes"].append("ranked")
            with self.assertRaises(ValueError):
                catalog.validate_catalog(self.doc)
        with patch.dict(catalog.ALIASES, {3: ("ember_court", 99)}):
            with self.assertRaises(ValueError):
                catalog.validate_catalog(copy.deepcopy(self.doc))

    def test_reject_untrusted_claims_and_executable_content(self):
        proposal = dict(self.doc["maps"][2], id="willow", source="community", modes=["casual"])
        del proposal["key"]
        for field, value in (
            ("key", 2), ("id", "jade_court"), ("id", "ember_court"), ("source", "official"), ("approved", True),
            ("modes", ["ranked"]), ("modes", ["casual", "ranked"]), ("modes", ["lan"]),
            ("authority", "host"), ("script", "run()"), ("url", "https://example.org"),
            ("rule_version", 1.0), ("builtin", "crest_gatehouse"), ("builtin", "../asset"),
            ("id", "bad/id"), ("id", "a" * 33), ("title", {"en": "only"}),
            ("title", {"en": "A\nB", "zh": "甲"}), ("title", {"en": "A", "zh": "甲\u202e"}),
            ("title", {"en": 'A";', "zh": "甲"}), ("title", {"en": "A", "zh": "甲" * 17}),
        ):
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                catalog.check_community({"schema_version": 1, "map": {**proposal, field: value}})

    def test_invalid_envelope_and_json(self):
        for schema in (None, True, 1.0, 2, "1"):
            with self.subTest(schema=schema), self.assertRaises(ValueError):
                catalog.validate_catalog(dict(self.doc, schema_version=schema))
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "test.json"
            for raw in (b'{"map":{"source":"community","source":"official"}}', b'\xff', b' ' * 32768 + b'{}'):
                path.write_bytes(raw)
                with self.assertRaises(ValueError):
                    catalog.read_document(path)


if __name__ == "__main__":
    unittest.main()
