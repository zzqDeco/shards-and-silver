# Shards & Silver

**A game of flicks, bank shots and stolen coins in a medieval tavern.** Pull back on your crest and let go. Knock a rival away from the silver, nudge a coin toward you or bring a stack of timber down across the table. The closest crest wins each coin when the round ends.

![A table-level shot lined up from the green Stag crest, with two knights across the tavern](docs/07-aim.jpg)

[Play on Mac](#play-on-mac) · [Try iPhone](#try-iphone) · [Controls](#controls) · [Play with a friend](#play-with-a-friend) · [Build and test](docs/development.md)

## Play on Mac

Use an **Apple silicon Mac**. The default build targets macOS 26 or later. For macOS 14–15, follow the [MoltenVK build instructions](docs/development.md#mac).

1. From a source checkout, install full Xcode, CMake, Ninja and Python 3. The first build needs internet access to fetch verified dependencies.
2. Double-click **[Play.command](Play.command)** in Finder or run `./Play.command` in Terminal. It builds the app if needed and opens it full screen.
3. Choose **开始匹配** to play against two computer-controlled knights. The innkeeper takes your change, you pick up a drink, and your rivals take their seats.

You play as the **teal Stag**. For a first shot, press the middle of your crest and pull down and left to send it up and right. Follow the dotted line and release. A red arrow warns that the line leads off the table.

> The buttons in this version are in Chinese. This guide uses the exact labels you will see in the game.

## Try iPhone

Use the same checkout on a Mac with Xcode and an iOS 17 or later runtime. Play in landscape.

| Target | Terminal | Double-click in Finder |
| --- | --- | --- |
| Mac | `./Play.command` | [Play.command](Play.command) |
| iPhone Simulator | `./Play.command sim` | [Play Simulator.command](scripts/Play%20Simulator.command) |
| Paired iPhone 18 Pro Max | `./Play.command iphone` | [Install iPhone.command](scripts/Install%20iPhone.command) |

Start an iPhone simulator first or use an existing simulator named **Shards Demo**. Physical installation requires a signing team and one matching paired phone. For other models, open the [Xcode project](Shards.xcodeproj) and select your device. Read the [signing and compatibility notes](docs/development.md#iphone) before installing.

## Controls

The point you press is where the flick lands. Aim through the center for a straight shot or start off center to add spin. Your aim stays relative to the view you pressed in, even as the camera moves closer.

| Action | Mac | iPhone |
| --- | --- | --- |
| Flick | Drag back from the crest and release | Pull back with one finger and lift |
| Cancel | Drag back to the starting point, right-click or press Esc | Return to the starting point and lift |
| Look around | Drag empty space, use arrows or scroll | Swipe empty space |
| Switch view | V or Tab | Tap **俯视** for overhead or **桌边** for your seat |
| Fine aim | Click your crest. Use ← → for direction, ↑ ↓ or scroll for power, then Space or Return | Keep your finger down and adjust the pull |
| Help and sound | H for help, M for sound | Tap the question mark or speaker |

On Mac, press **F** or **F11** for full screen and **Q** to quit. When you are not aiming, **Esc** returns to the tavern or quits from the welcome screen.

## Winning the silver

![The overhead view shows all three crests, the coins and the obstacles between them](docs/06-overhead.jpg)

- **Three rounds.** The starting player rotates. Each player has up to three shots per round. Wait for the table to settle and play from where your crest stopped.
- **The table changes.** Cups, timber, coins and crests can move. Broken blades stay fixed. A crest that falls off is out for the round. A lost coin scores nothing. A round can finish early when all the coins are gone or nobody can shoot.
- **Distance decides.** The coins are worth 1, 2 and 3 points. Colored rims preview who leads. At the end of the round, each coin goes to the closest remaining crest, measured center to center across the tabletop. Exact ties leave the coin unclaimed.
- **Highest total wins.** Tied scores share the win. Choose **再来一局** for a rematch on the same table. Starting again from the tavern alternates between two tables.

## Play with a friend

Connect two devices running the same version to a trusted local network. Choose **好友同桌** on both devices.

| Host · Stag | Guest · Hawk |
| --- | --- |
| Choose **局域网开桌** and share the nine-digit table code. | Choose **加入好友** and enter the code while the host is waiting. |

The Raven is computer-controlled. The host runs the physics, scores the round and advances the match. Each player can switch views independently.

If the table is unreachable, check local network permission, guest Wi-Fi isolation and the firewall. The first three parts of both private IPv4 addresses must match. This build uses unencrypted TCP port 43672 and protocol version 5. It has no public matchmaking service.

## Inside the project

Zig drives the rules, camera, animation and interface. Jolt simulates the table at 120 Hz. SDL handles input and windowing, Vulkan draws the scene, and the game synthesizes its own sound.

[Build, test and record a game](docs/development.md) · [Contribute or prepare a release](CONTRIBUTING.md)

Original work is available under the [MIT license](LICENSE). Dependencies retain their own terms. See the [third-party notices](ThirdPartyNotices.txt) and [distribution notes](docs/licensing.md).
