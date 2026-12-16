## What's new

- Mac and iPhone remember sign-in across app and server restarts. Each device stores its own revocable token. You can switch accounts while offline.
- Ranked reconnects wait for a fresh board. A disconnect during admission preserves the other players' queue order. A late result no longer clears your rating.
- Crests, camera motion and effects share a playback timeline. Four-seat arrivals, window light and touch controls have also been updated.

## Play

Use the address of a game server you trust, in the form `wss://games.example.org/shards/v1/play`. This example is a placeholder. You need a server with accounts even for LAN.

**Mac** — On Apple silicon with macOS 26 and Python 3, extract the Mac zip and run `Play.command`. Enter the address once. The launcher downloads and verifies the Vulkan runtime and signs the app locally. The package does not include Developer ID notarization.

**iPhone** — Open the iOS source project in Xcode. Set `SHARDS_ONLINE_URL` and select your development team and phone. The download contains source for local signing. It does not include a signed IPA.

**Server operators** — Build the relay and referee together. Use the matching backup command before upgrading. Large live ledgers use a version 4 manifest and immutable pages. The backup is a portable version 3 file. See the [storage and rollback guide](https://github.com/zzqDeco/shards-and-silver/blob/v0.2.8/server/RANKED.md#private-storage-and-backups).
