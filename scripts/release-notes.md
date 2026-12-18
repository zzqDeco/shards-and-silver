## What's new

- Play four-player Riichi East alongside Crest at the online table (separate Casual and Ranked queues) and on LAN (Mac and iPhone hosts).
- Textured Blender tavern, playing pieces, soft-joint cast animations, GPU-resident mesh batching, and a visible first-person knight body with complete walking shadow.
- Dedicated `:9445` game gateway deployment with automatic remembered sign-in migration from `:443`, plus five-second disconnected-turn skips in ranked play.

## Play

Use the address of a game server you trust, in the form `wss://games.example.org:9445/shards/v1/play`. This example is a placeholder. You need a server with accounts even for LAN.

**Mac** — On Apple silicon with macOS 26, Python 3, and Xcode Command Line Tools (`codesign`), extract the Mac zip and run `Play.command`. Enter the address once. The launcher downloads and verifies the Vulkan runtime and signs the app locally. The package does not include Developer ID notarization.

**iPhone** — Open the iOS source project in Xcode (with Go 1.24+ installed for the embedded LAN East dealer). Set `SHARDS_ONLINE_URL` and select your development team and phone. The download contains source for local signing. It does not include a signed IPA.

**Server operators** — Build the relay and referee together (or deploy the dedicated gateway under `deploy/`). Use the matching backup command before upgrading. Large live ledgers use a version 4 manifest and immutable pages. The backup is a portable version 3 file. See the [storage and rollback guide](https://github.com/zzqDeco/shards-and-silver/blob/main/server/RANKED.md#private-storage-and-backups).
