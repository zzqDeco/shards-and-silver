<div align="center">

# Shards & Silver

**A first-person tavern game for two to four players on Mac and iPhone**

[First game](#your-first-game) · [Controls](#make-a-shot) · [Build & test](docs/development.md) · [中文指南](docs/zh.md)

</div>

![The keeper greets you from behind an oak counter beside the fire](docs/tavern.png)

One big silver coin is worth as much as the other three combined. Do you park your crest beside it, knock a rival off the table, or bring down the wooden bridge and see where the coins roll?

## Your first game

**On Mac** · Use an Apple silicon Mac with Xcode, CMake, Ninja and Python 3. Double-click [Play.command](Play.command) on macOS 26 or later. The first build downloads the pinned dependencies. On macOS 14 or 15, run `DRIVER=molten scripts/build.sh` first.

**On iPhone** · Open [Shards.xcodeproj](Shards.xcodeproj) in Xcode, choose your device and development team, then build and run. For a simulator or an existing local signing setup, see the [iPhone guide](docs/development.md#iphone).

Walk to a stool and sit down. Pick a layout with your friends. You can practise while the other seats fill. The attendant sets a fresh table when the match begins.

| Where to sit | What happens there |
| --- | --- |
| **II · LAN** | Start here for a game on the same Wi-Fi. Host a table or choose one from the nearby list. The host can start with two or three players. Four start automatically. |
| **I · Online** | Casual and Ranked each need four players on the same layout. Casual is free. Sign in to see your rank and the cost of a ranked game. |
| **At the bar** | Open the check-in calendar and sign in. A tick marks your daily gift once the server confirms it. Stand up to explore again. |

Source builds need a [configured relay](server/README.md) for online matches. Without one, you can still practise and play on LAN. Check-in and Ranked also need the [account service and referee](server/RANKED.md).

<details>
<summary>Can't find a friend's table?</summary>

Use the same protocol 11 build on a trusted private network. Bonjour lists open tables. If discovery is blocked, enter the nine-digit code shown to the host. Tap a wrong digit to replace it. For a code to work, both devices need private IPv4 addresses with the same first three numbers and a path to TCP port 43672. Some guest networks isolate devices.

</details>

## Make a shot

| Aim from the table | Pick your contact point |
| :---: | :---: |
| ![Pulling back to line up an off-centre shot](docs/aim.png) | ![A close view of the precision ring and power selector](docs/precision.png) |

Pull **away from the target** and release. Pull farther for more power. Contact snaps to the rim. An off-centre flick adds spin.

| Action | Mac | iPhone · landscape |
| --- | --- | --- |
| Explore | WASD and mouse | Left thumb to walk, right thumb to look |
| Sit or interact | E or the action button | Tap the gold prompt |
| Fine control | Click your crest, drag the ring, adjust with arrows, press Space | Tap your crest, pick a rim point, aim, set power and tap **Flick** |
| Cancel a pull | Right-click, Esc or return to the start | Slide into **Cancel** or return to the start |
| Walk away | Choose **Back** or **Stand up** | Tap **Back** or **Stand up** |

Switch between English and Simplified Chinese in the tavern. Each player can choose independently.

## Win the silver

Play three rounds, with up to three flicks each per round. The first player rotates. Your next shot starts where your crest stopped.

- Each coin goes to the closest surviving crest. Tied or fallen coins score nothing.
- Off the edge? You're out until the next round. The last crest standing takes all remaining silver.
- The small coins pay one each and the large one pays three. Highest total wins.

## Under the hood

Zig runs the game, Jolt handles collisions, SDL handles input and Vulkan draws the room. The fireplace and groups of patrons have their own locations in the stereo mix.

[Development and replays](docs/development.md) · [Server](server/README.md) · [Contributing](CONTRIBUTING.md) · [License](LICENSE) · [Third-party notices](ThirdPartyNotices.txt) · [Distribution guide](docs/licensing.md)
