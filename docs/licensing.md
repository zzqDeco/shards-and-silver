# What travels with the game

The [MIT license](../LICENSE) covers original Shards & Silver code, shaders, documentation and original artwork. Keep its copyright and permission notice with copies or substantial portions. The [third-party notices](../ThirdPartyNotices.txt) belong to the components they name. Downloading a dependency, linking a library or copying it into an app does not put it under the game's license.

## Where the art comes from

The original [Blender sources](../art/), [exported models and pixel atlas](../src/art/) share the game's MIT license. The renderer combines these assets with procedural details such as falling snow, flame and beer foam.

[The mixer](../src/audio.mm) synthesizes the sound effects. The hearth and conversation tracks use two CC0 field recordings. [Third-party notices](../ThirdPartyNotices.txt) identify the authors, sources and edits. The screenshots in this guide are game captures. [The icon script](../scripts/icon.py) draws the pixel art used for both the iPhone PNG and the Mac icon set. Run it and use `iconutil -c icns build/Crest.iconset` on a Mac to reproduce the files.

[Core Text](../src/font.cpp) rasterizes installed system fonts at runtime. The project ships no font files. Apple platforms, SDKs and typography retain their own terms.

## Components and distribution

| Component | Where it goes | Upstream terms |
| --- | --- | --- |
| [Go runtime and standard library](https://go.dev/LICENSE) | Static East dealer in both apps | BSD-3-Clause, see ThirdPartyNotices.txt |
| [Jolt 5.7.0](https://github.com/jrouwe/JoltPhysics/blob/v5.7.0/LICENSE) | Static library on both platforms | MIT |
| [SDL 2.32.10](https://github.com/libsdl-org/SDL/tree/release-2.32.10) | Static library on both platforms | zlib, with separate notices for yuv2rgb, key conversion and math routines |
| [sokol_audio.h and sokol_time.h](https://github.com/floooh/sokol/tree/6658226af31cb10cc5857b188a10925a30409350) | Compiled into the game | zlib/libpng |
| [MoltenVK 1.4.2](https://github.com/KhronosGroup/MoltenVK/tree/v1.4.2) | Linked statically on iOS, optional dynamic library on Mac | Apache-2.0. The Vulkan headers offer Apache-2.0 or MIT |
| [Vulkan Loader](https://github.com/KhronosGroup/Vulkan-Loader) | Default local Mac app | Apache-2.0 with per-file exceptions |
| [KosmicKrisp](https://github.com/LunarG/KosmicKrisp) | Default local Mac app, from LunarG SDK 1.4.363.1 | [Mesa component licenses](https://docs.mesa3d.org/license.html) vary by file |

The [dependency script](../scripts/deps.sh), [Zig bootstrap](../scripts/zig.sh) and [Mac runtime installer](../scripts/kosmic.sh) pin the downloads and check their digests. Zig, glslang, CMake, Ninja, Python, Xcode, XcodeGen and the optional FFmpeg recorder are build or development tools. Their executables are outside the release archives.

## Before distributing a build

- **Source archive** includes both notice files. It omits the SDK, dependency cache, private signing configuration and built apps.
- **Mac archive** includes both notice files and a compiled executable. First launch retrieves the pinned SDK and copies the loader and driver into the locally signed app. The archive contains neither prebuilt runtime.
- **Mac and iOS apps** carry both notice files as resources. With a different runtime, review its notices again.

A local app contains more third-party material than a source checkout. The exact component list and corresponding notices for the prebuilt KosmicKrisp driver and all transitive objects inside the MoltenVK binary have not been fully verified. Check those against the matching upstream builds before redistributing a self-contained app. The project license makes no grant over those binaries.
