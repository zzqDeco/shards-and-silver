# Building Shards & Silver

[Back to the game](../README.md) · [Contribution guide](../CONTRIBUTING.md)

Start from a source checkout on an Apple silicon Mac with full Xcode, CMake, Ninja and Python 3. Run the commands below from the project root. The first build downloads dependencies into `.deps` and verifies their digests. The bootstrap uses a matching local Zig 0.17.1 or downloads that version. Keep build outputs, dependency caches and signing details local.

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

**iOS 27 compatibility.** This revision uses the legacy SDL app lifecycle. With the iOS 27 SDK, [UIKit requires scene adoption](https://developer.apple.com/documentation/technotes/tn3187-migrating-to-the-uikit-scene-based-life-cycle). A successful device build can still terminate at launch. Use a revision with the window scene fix for that configuration.

## Checks and replays

`scripts/check.sh` runs the launcher checks, formatting check, native tests, signed Mac bundle verification and unsigned iOS build used in CI. Run `scripts/test.sh` for headless gameplay, collision and sound tests alone. Exercise the actual device for touch, permissions and Wi-Fi.

With a Mac build in place, use these runs to review the table.

```sh
build/macosx/Shards --window --tour
build/macosx/Shards --switch-test --second --touch
build/macosx/Shards --window --reverse
scripts/lan-test.sh
```

The silent tour feeds SDL events through the game and reads back Vulkan frames into `captures/v2/`. Check `left/` for the second table and `reverse/` for an exit over the edge. Press F12 in an interactive game to save `~/Library/Application Support/Ember/Shards/snapshot.ppm`.

For an iOS 17+ simulator, boot a device first and export `SIMULATOR_ID`. Run `scripts/ios.sh sim`, then `scripts/tour-sim.sh` and `scripts/lan-test.sh sim second`. The LAN check runs two loopback clients and compares the guest's strike, spin, remaining shots and final score. It also checks that help and cancel never fire a shot.

For video, install FFmpeg with H.264 support. Run `scripts/film.sh` with optional `--second` or `--reverse`. It records at 60 fps with a 48 kHz mix and produces `gameplay.mp4`, `timeline.csv` and PNGs. Allow 4–10 GB for the intermediate `sequence/` directory.

## Rendering and physics

Zig builds the scene and handles input, turns, opponents and synchronization. A C interface connects Jolt 5.7.0 to the game. Cylinders, boxes and compound shapes settle before play moves to the next seat.

SDL 2.32.10 supplies the window, input and Vulkan surface. The game uses sokol_audio and sokol_time. It combines a low-resolution scene, nearest-neighbor scaling and depth-based contact shadows with Core Text glyph masks. A missing Vulkan device stops initialization. See the [dependency inventory](licensing.md) for pinned sources.
