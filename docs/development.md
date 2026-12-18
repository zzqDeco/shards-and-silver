# Building Shards & Silver

[Back to the game](../README.md) · [Contribution guide](../CONTRIBUTING.md)

Start from a source checkout on an Apple silicon Mac with full Xcode, CMake, Ninja and Python 3. Run the commands below from the project root. The first build downloads dependencies into `.deps` and verifies their digests. The bootstrap uses a matching local Zig 0.17.1 or downloads that version. Keep build outputs, dependency caches and signing details local.

Put Go 1.24 or newer on `PATH` for both Mac and iOS builds. The app embeds the East dealer as a static library built by `scripts/east.sh`. Apple CI provisions Go 1.26.x explicitly. The check verifies the relay module before building the native login test.

## Mac

`./Play.command` opens an existing app or builds it once. After source changes, rebuild explicitly.

```sh
scripts/build.sh
./Play.command
```

The default macOS 26+ build uses the Vulkan Loader and KosmicKrisp from LunarG SDK 1.4.363.1. The installer extracts the runtime locally. A packaged Mac executable also needs network access on first launch. For macOS 14+ with MoltenVK, run `DRIVER=molten scripts/build.sh`. Run the default build again to switch back. Check the [runtime licenses](licensing.md) before distributing a build.

## iPhone

| Goal | Command |
| --- | --- |
| Build for an arm64 simulator | `scripts/ios.sh sim` |
| Build the device target without signing | `scripts/ios.sh unsigned` |
| Build with the Xcode development team | `scripts/ios.sh phone` |
| Install and open on a chosen simulator | `SIMULATOR_ID=<udid> ./Play.command sim` |
| Build, sign, install and open on the paired iPhone 18 Pro Max | `./Play.command iphone` |

Both targets use MoltenVK 1.4.2. An unsigned build cannot run on a physical device. The Xcode project is checked in. Run `xcodegen generate` after changing `project.yml` or adding native sources.

1. Select **Shards** in Xcode, choose an existing development team and confirm the destination device. A local `ios/Local.xcconfig` may set `DEVELOPMENT_TEAM`. Keep it private.
2. For a different model or a bundle identifier already claimed by another team, select your device and a unique identifier in Xcode and run from there. The launcher expects the default identifier and exactly one paired iPhone 18 Pro Max.
3. If the phone reports a free provisioning limit, review your development apps before trying again. The launcher leaves other apps alone.

The iPhone target declares its window scene in [Info.plist](../ios/Info.plist). [ShardsScene](../ios/GameScene.mm) connects SDL to UIKit. Test a cold launch on a paired device before shipping.

Set `SHARDS_ONLINE_URL` to an [endpoint with account routes](../server/README.md#configure-the-game) before building a playable client. Keep credentials and signing details out of URLs. An unconfigured bundle can verify startup and rendering, but stays outside the door. The replay harness links a separate test entry point for offline input fixtures.

## Changing a model

Open the [Blender library](../art/) to adjust the tavern, pieces or character poses. A normal build uses the checked-in [GLB files](../src/art/). Rebuild after changing a model. Both Apple targets embed the same packed triangles, poses and pixel atlas.

## Checks and replays

`scripts/check.sh` runs the launcher checks, formatting check, native tests, signed Mac bundle verification and unsigned iOS build used in CI. The bundle checks cover both apps’ service URLs, Bonjour declarations and local network permission descriptions. Exercise the actual device for touch, permissions and Wi-Fi.

Run `scripts/test.sh` for the headless tests. The logic executable runs the Jolt collision and shot routes in `src/routes_test.zig`. In a full checkout, Go 1.24 or later is required for `TestProcessLedger`, which runs `tests/player.mm` against a temporary loopback service and checks login across app and server restarts. It uses disposable accounts and storage. The same check exercises ranked timeout receipts and journal rollover, corruption and standalone restore. The iOS archive contains only the dealer and its native bridge from the Go module, so it skips server integration tests.

After `scripts/build.sh test`, run `python3 scripts/replay.py --lan-east --bilingual` for four local East clients. Add `--second` for Ember Court. Leave `SHARDS_ONLINE_URL` unset.

The replay executable is separate from the game. It drives the same SDL input and Vulkan renderer, connects local clients over loopback and compares shots and final scores. The default replay seats four players. Use `--trio` for three or `--duo` for two.

```sh
scripts/build.sh test
python3 scripts/replay.py
python3 scripts/replay.py --second --duo --rematch
python3 scripts/replay.py --trio --bilingual
```

Each run writes per-seat logs, images and a verification summary under `captures/v5/`. Add `--film` to a Mac run for H.264 video and a 48 kHz game mix. This needs FFmpeg, ffprobe and room for the intermediate frames.

To make one guest an iPhone simulator, boot a dedicated simulator, export `SIMULATOR_ID`, build with `scripts/ios.sh sim-test` and run `python3 scripts/replay.py --sim`. This installs the test build on that simulator. For an interactive Mac frame, press F12 to save the Vulkan readback to `~/Library/Application Support/Ember/Shards/snapshot.ppm`.

### Local ranked replay

Build the test client above, then run the [isolated referee checks](../server/RANKED.md#reproduce-in-isolation). In the same shell, from `server/`, run the following command to include the four-window game. Pick a new capture name for each run.

```sh
SHARDS_RANKED_CAPTURE=first-table go test -count=1 -timeout=5m -run '^TestMacReplay$' .
```

The harness supplies loopback accounts, checks exactly one admission and result, and saves the seats under `captures/first-table/`.

## Rendering and physics

Zig builds the scene and handles input, turns and synchronization. A C interface connects Jolt 5.7.0 to the game. Cylinders, boxes and compound shapes settle before play moves to the next seat.

SDL 2.32.10 supplies the window, input and Vulkan surface. The game uses sokol_audio and sokol_time. It combines a low-resolution scene, nearest-neighbor scaling and depth-based contact shadows with Core Text glyph masks. A missing Vulkan device stops initialization. See the [dependency inventory](licensing.md) for pinned sources.

### Four-seat rendering reference

Each column follows a different seat through arrival, the serving tray during the draw and aiming. See the [art review](art-review.md) for the matching shots and frame timings. The first two columns come from the default layout and the last two from `--second`. Both four-client replays used `--bilingual`. These frames come from the Mac Vulkan renderer. Use the replays for timing and a physical device for touch behavior.

![Four views of the tavern at arrival, service and aim](table-views.webp)
