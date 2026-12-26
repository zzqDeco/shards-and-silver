## What's new

- Play **Crest** and four-player **Riichi East** (Jade Court and Ember Court) online in Casual and Ranked tables, or host both games locally on Table II over LAN.
- Explore the Blender-authored 3D tavern with updated room geometry, lighting, character motion, crests, tiles and stereo ambience shared across Mac and iPhone.
- Connect through the dedicated `:9445` game gateway with remembered sign-in across app and server restarts. Each device stores its own revocable token, with same-host `:443 -> :9445` login migration support.
- Ranked reconnects wait for a fresh board, preserve queue order on admission disconnects and keep settled ratings across late results.

## Play

Use the address of a game server you trust, in the form `wss://games.example.org:9445/shards/v1/play` (or `wss://games.example.org/shards/v1/play`). This example is a placeholder. You need a server with accounts even for LAN.

**Mac** — On Apple silicon with macOS 26, Python 3 and Xcode Command Line Tools (`codesign`), extract the Mac zip and run `Play.command`. Enter the address once. The launcher downloads and verifies the Vulkan runtime and signs the app locally. The package does not include Developer ID notarization.

**iPhone** — Open the iOS source project in Xcode with Go 1.24 or later on `PATH`. Set `SHARDS_ONLINE_URL` and select your development team and phone. The download contains source for local signing. It does not include a signed IPA.

**Server operators** — Deploy the dedicated `:9445` gateway from `deploy/` (see the [dedicated gateway guide](https://github.com/zzqDeco/shards-and-silver/blob/main/deploy/README.md)) and build the relay and referee together. Use the matching backup command before upgrading. Large live ledgers use a version 4 manifest and immutable pages. The backup is a portable version 3 file. See the [storage and rollback guide](https://github.com/zzqDeco/shards-and-silver/blob/main/server/RANKED.md#private-storage-and-backups).
