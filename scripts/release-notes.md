## What's new

- **First Snow tutorial & puzzles** — Guided first visit from the winter street door into the tavern through three live Jolt physics puzzles with spatial tankard and laughter audio, keeper and guest performances, and per-account local checkpoints.
- **Carved 34-tile Riichi East on the tavern table** — Play four-player Riichi East directly on the tavern oak table with 34 engraved tiles, direct tile picking, animated draws/discards/melds, positional tile sound, a 10-second call window with an adjacent countdown bar, and unified single-table selection across LAN, Casual, and Ranked while preserving legacy invitations and seat keys.
- **Gateway, login & runtime hardening** — Connect through the dedicated `:9445` game gateway with `:443 -> :9445` remembered-login migration and hardened device-token durability; includes Vulkan blocker-pass culling, carved-tile shadow/LOD optimizations, yakuman & cutoff wire hardening, and 120s ranked reconnect grace across Mac and iPhone.

## Play

Use the address of a game server you trust, in the form `wss://games.example.org:9445/shards/v1/play` (or `wss://games.example.org/shards/v1/play`). This example is a placeholder. You need a server with accounts even for LAN.

**Mac** — On Apple silicon with macOS 26, Python 3 and Xcode Command Line Tools (`codesign`), extract the Mac zip and run `Play.command`. Enter the address once. The launcher downloads and verifies the Vulkan runtime and signs the app locally. The package does not include Developer ID notarization.

**iPhone** — Open the iOS source project in Xcode with Go 1.24 or later on `PATH`. Set `SHARDS_ONLINE_URL` and select your development team and phone. The download contains source for local signing. It does not include a signed IPA.

**Server operators** — Deploy the dedicated `:9445` gateway from `deploy/` (see the [dedicated gateway guide](https://github.com/zzqDeco/shards-and-silver/blob/main/deploy/README.md)) and build the relay and referee together. Use the matching backup command before upgrading. Large live ledgers use a version 4 manifest and immutable pages. The backup is a portable version 3 file. See the [storage and rollback guide](https://github.com/zzqDeco/shards-and-silver/blob/main/server/RANKED.md#private-storage-and-backups).
