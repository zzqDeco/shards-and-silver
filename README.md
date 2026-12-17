<div align="center">

# Shards & Silver

**A first-person tavern game for two to four players on Mac and iPhone**

[First game](#your-first-game) · [Controls](#make-a-shot) · [Build & test](docs/development.md) · [中文指南](docs/zh.md)

</div>

![The keeper greets you from behind an oak counter beside the fire](docs/tavern.png)

One big silver coin is worth as much as the other three combined. Do you park your crest beside it, knock a rival off the table, or bring down the wooden bridge and see where the coins roll?

## Your first game

Ask the host for the game address before you start. A [Mac release](https://github.com/zzqDeco/shards-and-silver/releases/latest) asks for it once in Terminal when you run `Play.command`. For a source build, set `SHARDS_ONLINE_URL` in the build environment or Xcode build settings first. Use a trusted server in the form `wss://games.example.org/shards/v1/play`. This example address is a placeholder.

**On Mac** · Use an Apple silicon Mac with Xcode, CMake, Ninja and Python 3. Double-click [Play.command](Play.command) on macOS 26 or later. The first build downloads the pinned dependencies. On macOS 14 or 15, run `DRIVER=molten scripts/build.sh` first.

**On iPhone** · Open [Shards.xcodeproj](Shards.xcodeproj) in Xcode, choose your device and development team, then build and run. For a simulator or an existing local signing setup, see the [iPhone guide](docs/development.md#iphone).

**At the door** · Sign in or choose **Register**. Pick a username of 3–32 letters (A–Z), digits, hyphens or underscores and a unique password of 15–128 characters. Keep both lines of the recovery code together in a safe place. The game shows it once. Confirm that you saved it to enter the tavern.

**First Snow** · New knights get a drink and a story. Pull up a stool at the bar, then find a seat at Table I. Try three shots against the keeper’s old crest. You can retry as often as you like. Check-in is optional. No one joins your table and no tokens or ratings are at stake.

While walking, press Esc on Mac or tap pause on iPhone to skip the lesson or start it again. Progress stays on this device. At the end, keep practising alone, join the casual queue or stand up.

Walk to a stool and sit down. Pick a layout with your friends. Practise while the other seats fill. The attendant resets the board for the match. Leave the table to stand up in the same aisle.

| Where to sit | What happens there |
| --- | --- |
| **II · LAN** | Start here for a game on the same Wi-Fi. Host a table or choose one from the nearby list. The host can start with two or three players. Four start automatically. |
| **I · Online** | Casual and Ranked each need four players on the same layout. Casual is free. Ranked shows your rank and entry cost before you confirm. |
| **At the bar** | Open the calendar and select **Check in**. A tick marks your daily gift once the server confirms it. Stand up to explore again. |

Every regular build needs a [configured endpoint](server/README.md#configure-the-game) with the [account service](server/RANKED.md) to enter, including for LAN. Sign in once on each device. The game checks your saved sign-in when it starts, even after a server update. If the server is offline, the game retries automatically. You can also choose **Try again**.

On a shared Mac, sign out before leaving. To switch accounts, press Esc on Mac or tap the pause icon on iPhone while walking, then choose **Sign out**. This signs out only that device. [How the game remembers you](server/RANKED.md#remembered-devices)

<details>
<summary>Can't find a friend's table?</summary>

Use the same protocol 11 build on a trusted private IPv4 subnet with access to TCP port 43672. Bonjour lists open tables and supplies the host address on wider subnets. You can also enter the host's nine-digit code. Tap a wrong digit to replace it. If Bonjour is blocked, the code works only when the first three numbers of both addresses match. Some guest networks isolate devices.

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
