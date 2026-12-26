#!/usr/bin/env python3
"""Validate bundled tables and generate the native and server lookup tables."""
import argparse
import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "tables/catalog.json"

# Capabilities of the installed game handlers, independent of authored metadata.
SERVER_FOUR = {"players": [4], "authority": "server"}
GAMES = {
    "crest": ("crest_three_rounds", 1, {
        "lan": {"players": [2, 3, 4], "authority": "host"},
        "casual": {"players": [4], "authority": "host"},
        "ranked": SERVER_FOUR,
    }),
    "riichi": ("riichi_east", 1, {
        "lan": {"players": [4], "authority": "host"},
        "casual": SERVER_FOUR, "ranked": SERVER_FOUR,
    }),
}

# Reviewed official releases in wire-key order. A submitted document can
# reference a preset, but cannot reserve a key or change this allowlist.
OFFICIAL = {
    0: ("gatehouse", "crest", "crest_gatehouse"),
    1: ("twin_span", "crest", "crest_twin_span"),
    2: ("jade_court", "riichi", "riichi_jade"),
}
# Existing clients, ranked resumes and ledger entries still use these keys.
# A retired key inherits its live target's rules and shares its casual queue.
ALIASES = {3: ("ember_court", 2)}
# Release maintainers may assign a key only after a community proposal passes
# the same validation as the submission. Keep these bindings append-only too.
COMMUNITY = {}
MAP_FIELDS = {"id", "game", "rule_version", "source", "builtin", "title", "modes"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique_object(items):
    result = {}
    for key, value in items:
        require(key not in result, "Duplicate JSON property")
        result[key] = value
    return result


def read_document(path):
    with path.open("rb") as stream:
        data = stream.read(32769)
    require(len(data) <= 32768, "Document exceeds 32 KiB")
    return json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)


def fields(obj, expected, name):
    require(isinstance(obj, dict) and obj.keys() == expected, f"Missing or unknown {name} fields")


def envelope(doc, keys):
    fields(doc, keys | {"schema_version"}, "document")
    require(type(doc["schema_version"]) is int and doc["schema_version"] == 1, "Unsupported schema")


def title(value):
    fields(value, {"en", "zh"}, "title")
    for lang, pattern in (("en", r"[A-Za-z][A-Za-z0-9 &'-]{0,31}"),
                          ("zh", r"[\u4e00-\u9fff][\u4e00-\u9fff0-9 ·]{0,15}")):
        text = value[lang]
        require(isinstance(text, str) and text == text.strip() and re.fullmatch(pattern, text),
                f"Invalid {lang} title")


def version(entry, expected):
    require(type(entry["rule_version"]) is int and entry["rule_version"] == expected,
            "Unsupported rule version")


def validate_game(game):
    fields(game, {"id", "source", "title", "rules", "rule_version", "modes"}, "game")
    ident = game["id"]
    require(isinstance(ident, str) and ident in GAMES and game["source"] == "official", "Unsupported game")
    rules, revision, modes = GAMES[ident]
    version(game, revision)
    title(game["title"])
    require(game["rules"] == rules, f"Incompatible rules for {ident}")
    require(game["modes"] == modes, f"Invalid modes for {ident}")
    # Python otherwise treats 4.0 as equal to 4 in the comparison above.
    for mode in game["modes"].values():
        require(all(type(n) is int for n in mode["players"]), "Player counts must be integers")


def validate_map(entry, *, community):
    fields(entry, MAP_FIELDS if community else MAP_FIELDS | {"key"}, "map")
    game = entry["game"]
    require(isinstance(game, str) and game in GAMES, "Unknown map game")
    _, revision, modes = GAMES[game]
    version(entry, revision)
    title(entry["title"])
    ident = entry["id"]
    require(isinstance(ident, str) and re.fullmatch(r"[a-z][a-z0-9_]{0,31}", ident), "Invalid map ID")
    if community:
        require(entry["source"] == "community" and entry["modes"] == ["casual"],
                "Community maps are casual only")
        require(all(ident != row[0] for row in (*OFFICIAL.values(), *ALIASES.values())), "Reserved map ID")
    else:
        key = entry["key"]
        require(type(key) is int and key in OFFICIAL, "Unknown table key")
        require(entry["source"] == "official" and OFFICIAL[key] == (ident, game, entry["builtin"]),
                f"Unapproved map binding for key {key}")
        require(entry["modes"] == list(modes), f"Incompatible modes for key {key}")
    for index, (_, owner, preset) in OFFICIAL.items():
        if game == owner and entry["builtin"] == preset:
            return index
    raise ValueError("Unknown or incompatible built-in preset")


def validate_catalog(doc):
    envelope(doc, {"games", "maps"})
    require(isinstance(doc["games"], list) and len(doc["games"]) == len(GAMES), "Expected all games")
    games = {}
    for game in doc["games"]:
        validate_game(game)
        require(game["id"] not in games, "Duplicate game ID")
        games[game["id"]] = game
    require(isinstance(doc["maps"], list) and len(doc["maps"]) == len(OFFICIAL) + len(COMMUNITY), "Expected all maps")
    tables = {}
    for entry in doc["maps"]:
        fields(entry, MAP_FIELDS | {"key"}, "release map")
        key = entry["key"]
        require(type(key) is int and 0 <= key < min(255, len(doc["maps"]) + len(ALIASES)), "Unknown table key")
        if key in COMMUNITY:
            require(key not in OFFICIAL and key not in ALIASES, "Reserved official key")
            proposal = {k: entry[k] for k in MAP_FIELDS}
            builtin = validate_map(proposal, community=True)
            require(COMMUNITY[key] == (entry["id"], entry["game"], entry["builtin"]),
                    "Unapproved community binding")
        else:
            builtin = validate_map(entry, community=False)
        require(all(row["id"] != entry["id"] for row in tables.values()), "Duplicate map ID")
        require(key not in tables, "Duplicate map key")
        game = games[entry["game"]]
        tables[key] = dict(entry, builtin_key=builtin, match_key=key, rules=game["rules"], game_title=game["title"])
    for key, (name, target) in ALIASES.items():
        require(target in tables, f"Unknown alias target {target}")
        require(key not in tables, "Duplicate map key")
        tables[key] = dict(tables[target], key=key, id=name)
    require(all(key in tables for key in range(len(tables))), "Non-contiguous table keys")
    return [tables[key] for key in range(len(tables))]


def check_community(doc):
    """Validate a future submission without assigning a key or publishing it."""
    envelope(doc, {"map"})
    return validate_map(doc["map"], community=True)


def ranked_pools(tables):
    pools = {}
    for row in tables:
        if row["key"] == row["match_key"] and row["source"] == "official" and "ranked" in row["modes"]:
            pools.setdefault(row["game"], []).append(row["key"])
    require(pools, "No approved ranked tables")
    return pools


def literal(value):
    return json.dumps(value, ensure_ascii=False)


def go_source(tables):
    rows = []
    for row in tables:
        labels = ", ".join(literal(row[k]) for k in ("game", "source"))
        modes = ", ".join(literal(m in row["modes"]) for m in ("casual", "ranked"))
        rows.append(f'\t{{{labels}, {row["match_key"]}, {modes}}},\n')
    groups = {game: "{" + ", ".join(map(str, keys)) + "}," for game, keys in ranked_pools(tables).items()}
    width = max(map(len, groups.values()))
    pools = "".join(f'\t{keys:<{width}} // {game}\n' for game, keys in groups.items())
    return """// Code generated by scripts/table_catalog.py. DO NOT EDIT.

package main

import (
	"crypto/rand"
	"math/big"
)

const randomTable byte = 255
const tableCount = """ + str(len(tables)) + """

type tableEntry struct {
	gameID, source string
	matchKey       byte
	casual, ranked bool
}

var tableCatalog = [tableCount]tableEntry{
""" + "".join(rows) + """}

func tableInfo(key byte) tableEntry {
	if key >= tableCount {
		return tableEntry{}
	}
	return tableCatalog[key]
}

func isRiichi(key byte) bool    { return tableInfo(key).gameID == "riichi" }
func casualTable(key byte) bool { return tableInfo(key).casual }

func rankedTable(key byte) bool {
	entry := tableInfo(key)
	return entry.source == "official" && entry.ranked
}

// Give each game equal weight even when their map counts differ.
var rankedPools = [...][]byte{
""" + pools + """}

func pickRankedTable() byte {
	draw := func(n int) int {
		i, err := rand.Int(rand.Reader, big.NewInt(int64(n)))
		if err != nil {
			panic(err)
		}
		return int(i.Int64())
	}
	maps := rankedPools[draw(len(rankedPools))]
	return maps[draw(len(maps))]
}
"""


def titles(value):
    return '.{ ' + literal(value["en"]) + ', ' + literal(value["zh"]) + ' }'


def zig_source(tables):
    rows = []
    for row in tables:
        rows.append(f"""    .{{
        .game = .{row["game"]},
        .id = {literal(row["id"])},
        .source = .{row["source"]},
        .rules = {literal(row["rules"])},
        .rule_version = {row["rule_version"]},
        .builtin = {row["builtin_key"]},
        .match_key = {row["match_key"]},
        .name = {titles(row["title"])},
        .game_name = {titles(row["game_title"])},
        .lan = {literal("lan" in row["modes"])},
        .casual = {literal("casual" in row["modes"])},
        .ranked = {literal("ranked" in row["modes"])},
    }},
""")
    return """// Code generated by scripts/table_catalog.py. DO NOT EDIT.

pub const random_table: u8 = 255;
pub const table_count = """ + str(len(tables)) + """;

pub const Table = struct {
    game: enum { """ + ", ".join(GAMES) + """ },
    id: []const u8,
    source: enum { official, community },
    rules: []const u8,
    rule_version: u8,
    builtin: u8,
    match_key: u8,
    name: [2][]const u8,
    game_name: [2][]const u8,
    lan: bool,
    casual: bool,
    ranked: bool,
};

const tables = [table_count]Table{
""" + "".join(rows) + """};

pub fn tableInfo(key: usize) ?*const Table {
    return if (key < table_count) &tables[key] else null;
}

pub fn builtinKey(key: usize) ?u8 {
    const entry = tableInfo(key) orelse return null;
    return entry.builtin;
}

pub fn gameId(key: usize) []const u8 {
    const entry = tableInfo(key) orelse return "";
    return @tagName(entry.game);
}

pub fn mapId(key: usize) []const u8 {
    const entry = tableInfo(key) orelse return "";
    return entry.id;
}

pub fn isRiichi(key: usize) bool {
    const entry = tableInfo(key) orelse return false;
    return entry.game == .riichi;
}

pub fn title(key: usize, chinese: bool) []const u8 {
    const entry = tableInfo(key) orelse return "";
    return entry.name[@intFromBool(chinese)];
}

pub fn gameTitle(key: usize, chinese: bool) []const u8 {
    const entry = tableInfo(key) orelse return "";
    return entry.game_name[@intFromBool(chinese)];
}

pub fn lan(key: usize) bool {
    const entry = tableInfo(key) orelse return false;
    return entry.lan;
}

pub fn casual(key: usize) bool {
    const entry = tableInfo(key) orelse return false;
    return entry.casual;
}

pub fn ranked(key: usize) bool {
    const entry = tableInfo(key) orelse return false;
    return entry.source == .official and entry.ranked;
}
"""


def generate(tables, *, check):
    for name, source in (("src/table_catalog.zig", zig_source), ("server/catalog.go", go_source)):
        path = ROOT / name
        content = source(tables).encode("utf-8")
        if path.exists() and path.read_bytes() == content:
            continue
        require(not check, f"Outdated {name}. Run python3 scripts/table_catalog.py")
        path.write_bytes(content)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="Fail if checked-in sources differ")
    group.add_argument("--check-community", type=Path, metavar="PATH", help="Only validate one proposed variant")
    args = parser.parse_args()
    try:
        if args.check_community:
            key = check_community(read_document(args.check_community))
            print(f"Valid casual proposal for built-in preset {key}. No key assigned.")
        else:
            generate(validate_catalog(read_document(CATALOG)), check=args.check)
    except (ValueError, OSError, RecursionError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
