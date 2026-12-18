# Table games and maps

[The release catalog](../tables/catalog.json) binds a stable game ID and map ID to a one-byte table key. Both clients and servers ship the same bindings. They use local resources and compiled rules. Changing a translated title leaves the IDs and wire key intact.

| Key | Game | Map ID | English | 中文 | Installed preset |
| --- | --- | --- | --- | --- | --- |
| 0 | `crest` | `gatehouse` | Gatehouse | 门楼 | `crest_gatehouse` |
| 1 | `crest` | `twin_span` | Twin Span | 双跨桥 | `crest_twin_span` |
| 2 | `riichi` | `jade_court` | Tavern Table | 酒馆木桌 | `riichi_jade` |

## Choosing a table

| Game and rule version | LAN | Online casual | Online ranked |
| --- | --- | --- | --- |
| Crest · `crest_three_rounds` v1 | 2–4 seats, host | 4 seats, host | 4 seats, server |
| Riichi East · `riichi_east` v1 | 4 seats, host | 4 seats, server | 4 seats, server |

The authority in each cell runs the rules and decides the result. Casual players and LAN hosts choose a physics layout for Crest. Riichi East goes straight to the tavern table.

A new ranked request uses **255**. The server draws an eligible game uniformly, then draws one of its approved official maps uniformly. The current probabilities are 50% Riichi East, 25% Gatehouse and 25% Twin Span. Use the assigned concrete key for the match and any resume.

Key **3** (`ember_court`) remains reserved in `ALIASES` for older clients, LAN invites, receipts and reconnects. It resolves to preset **2**. Casual seats arriving with either key share one queue. Each seat keeps its original key for private views and actions. New menus and ranked draws skip aliases.

The generated lookups reject out-of-range keys, including 255. Check the mode before dispatch. Clients resolve local content through Zig `builtinKey` and handle a missing result. Keep the wire key separate from the local preset index even when their numbers coincide.

## Riichi East

At a LAN table the host runs the shared [dealer](../server/riichi/table.go) locally. Use a trusted host and network. A guest receives only its own concealed tiles and choices. The host device holds the wall and all hands in memory. LAN games never charge entry or update ratings. Leaving an active LAN game ends that table.

The original Crest seat reply stays intact. East places the table key above the low seat byte, so a guest without East support rejects the invitation before the deal. Each East guest acknowledges its assigned seat and table key. A 512-byte MJ0 waiting frame has no concealed data. When all four are ready the host stops advertising and sends each seat its own MJ1 view. Idle guests send a heartbeat without claiming or discarding.

Four players play an East round with 136 tiles, 25,000 starting points and no red fives. The server shuffles, chooses the initial dealer independently of join order and sends each player only their own concealed tiles. An action must match the acting seat, its table key, current decision serial and a legal choice. Simultaneous calls are resolved by priority, including multiple ron.

The house uses open tanyao, a 1,000-point riichi deposit, a minimum of four live draws to declare and a 3,000-point noten pool on an exhaustive draw. A winning or tenpai dealer repeats. East 4 ends on dealer rotation. There is no bankruptcy stop, abortive draw or South extension. Remaining deposits go to the highest score, breaking a tie by starting seat wind order (initial East, South, West, North) for the deposit only. Equal final points still share a place. These are house choices. The [engine and tests](../server/riichi/) specify scoring.

Players get 20 seconds to discard and ten seconds to respond to a call. Timeout passes or discards the draw, with a legal discard after a call. Ranked seats can reconnect to their private hand. A missing player gets at most five seconds when a decision falls to them. See [ranked play](../server/RANKED.md#play-and-progression) for the 120-second limit, early finishes and payouts.

## Updating a release

The [validator](../scripts/table_catalog.py) keeps the supported handlers in `GAMES` and the reviewed key, game and preset bindings in `OFFICIAL`. A maintainer must review changes to these lists alongside the installed assets, game code and protocol compatibility. A document's `source` field alone grants no authority. Keep released keys stable and append new ones only after review.

The current schema is version 1. Each game fixes a ruleset, a rule version and the authority and player counts for each supported mode. Its maps must match that version and list the approved modes in the order shown in the catalog. A rules change requires corresponding handler support on both ends. A schema change requires an updated validator.

Run the following from the checkout root. Review and commit the catalog and both generated outputs together. The check command only compares bytes.

```sh
python3 scripts/table_catalog.py
python3 scripts/table_catalog.py --check
python3 tests/test_table_catalog.py
```

The checked-in outputs are [src/table_catalog.zig](../src/table_catalog.zig) and [server/catalog.go](../server/catalog.go). Runtime lookups require no JSON parser or network fetch.

## Checking a community variant

A future submission can choose a compatible installed preset and supply its own ID and localized titles. For example, save the following as `willow.json`.

```json
{
  "schema_version": 1,
  "map": {
    "id": "willow_garden",
    "game": "riichi",
    "source": "community",
    "rule_version": 1,
    "builtin": "riichi_jade",
    "title": {"en": "Willow Garden", "zh": "柳园"},
    "modes": ["casual"]
  }
}
```

```sh
python3 scripts/table_catalog.py --check-community willow.json
```

This dry run confirms that the proposal can reuse the installed tavern table and Riichi East rules. It leaves the release catalog and generated code untouched. Community maps support **online casual only** and cannot request a key, LAN access, official status or ranked eligibility.

- Supply a single UTF-8 JSON document of at most 32 KiB. Every field in the example is required. Unknown fields, repeated properties and unsupported schema or rule versions are rejected.
- Use a 1–32 character ID beginning with a lowercase ASCII letter. The remaining characters may be lowercase ASCII letters, digits or underscores. Official IDs are reserved.
- Provide both translations without surrounding whitespace. English titles begin with an ASCII letter and allow up to 32 letters, digits, spaces, apostrophes, hyphens and ampersands. Chinese titles begin with a basic Han character and allow up to 16 basic Han characters, digits, spaces and middle dots.
- A preset is a local identifier. The format has no scripts, URLs, file paths, asset blobs, scoring overrides or executable hooks.

A future publishing service can validate this same envelope, record authorship separately, check ID uniqueness and require moderation before assigning a casual key. A trusted release would bind that key to the approved preset and rule version on both ends. Clients should decline unavailable bindings. This release provides local validation only. It has no upload, distribution or installation service.

A reviewed submission may enter **casual** through a coordinated catalog release. Assign the next free key in the maintainer-owned `COMMUNITY` bindings, append its validated map to the release manifest with that key and regenerate both outputs. The key selects a distinct matchmaking queue, while the preset selects installed assets. The validator rejects ranked or LAN eligibility even for reviewed community records. No community maps ship in this release.
