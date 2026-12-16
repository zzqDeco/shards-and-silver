<div align="center">

# Shards & Silver

**A tavern game for two or three friends on the same Wi-Fi.**

[Start a table](#start-a-table) · [Take a shot](#take-a-shot) · [Build & test](docs/development.md) · [Contribute](CONTRIBUTING.md)

![The Stag's view across the tavern table, with four silver coins, a timber gate and two rival knights](docs/table.png)

</div>

One shot left. Your friend guards the big silver coin. Do you knock their crest away, or send the coin rolling toward yours?

In **Shards & Silver**, you flick a metal crest across a crowded oak table. Cups tip, timber falls and coins slide. **Where everything stops** decides who wins the silver.

## Start a table

This checkout plays over a **local network** on Apple silicon Macs and iPhones. Bring a second player and use the same build on every device. The in-game menus are in Chinese. The labels below match the screen.

### 1. Open the game

Start on an Apple silicon Mac with full Xcode, CMake, Ninja and Python 3. The first build downloads the pinned tools and libraries. Run commands from the project folder.

| Where to play | How to start |
| --- | --- |
| Mac · macOS 26+ | Double-click [Play.command](Play.command) or run `./Play.command` |
| Mac · macOS 14–15 | Run `DRIVER=molten scripts/build.sh`, then `./Play.command` |
| iPhone Simulator | Boot an iPhone simulator, then run `./Play.command sim` |
| iPhone | Open [Shards.xcodeproj](Shards.xcodeproj) in Xcode and select your device and team. Read the [signing and iOS compatibility notes](docs/development.md#iphone) first. |

After updating the source, run `scripts/build.sh` again. The launcher reuses an existing build.

### 2. Meet at the bar

**Host** · Choose a layout at the bottom left, then press **开始匹配**. After you take your drink to the table, share the nine-digit table code with your friends.

**Guests** · Press **加入好友**, enter the code and join. With two players the host can press **双人开局**. A third player starts the match automatically.

<details>
<summary>Can't join a table?</summary>

Use the same trusted local network and allow local network access. The devices need private IPv4 addresses with the same first three numbers and a path to the host on TCP port 43672. Guest Wi-Fi can isolate devices. The code works while the table is waiting. This build uses LAN protocol 7 and sends game data without encryption.

</details>

## Take a shot

| Line up the flick | Read the table |
| :---: | :---: |
| ![Pulling back on the Stag crest to aim through the gate](docs/aim.png) | ![Overhead view showing the silver, the bridge and each crest](docs/overhead.png) |
| **门楼 · Gatehouse** — shoot through the opening or bring the lintel down. | **双跨桥 · Twin Bridge** — watch the two lanes around the shared pier. |

Press your crest, pull **away** from your target, then release. A longer pull gives more power. Press off center to add spin. To aim up and right, pull down and left.

Changed your mind? Drag into **取消** and lift. Once **松手取消** appears, your shot is safe to release and costs no turn.

| Action | Mac | iPhone · landscape |
| --- | --- | --- |
| Look around | Drag empty space or use the arrow keys | Swipe empty space |
| Switch views | V or Tab | **俯视** for overhead, **桌边** to return |
| Refine a shot | Click the crest, adjust with arrow keys, press Space or Return | Keep your finger down and adjust the pull |
| Cancel | Right-click, Esc or drag into **取消** | Drag into **取消** or back to your starting point |
| Rules and sound | H and M | Tap the question mark or speaker |

On Mac, **F** toggles full screen and **Q** quits.

## Win the silver

- Play **three rounds**. The opening seat rotates. Each player has up to three flicks per round.
- At the end of a round, the closest surviving crest wins each coin. Three small coins are worth **one** each. The large one is worth **three**. An exact tie leaves that coin unclaimed.
- A crest that falls off the table sits out the round. A fallen coin scores nothing. If just one crest remains when the table settles, it takes all remaining silver.
- The highest total wins. Ties stand. The host can choose **再来一局** to keep the group together and switch layouts.

## Inside the game

Zig runs the game and draws the tavern. Jolt handles 3D collisions, SDL handles windows and input, and Vulkan renders the scene. The host simulates each shot and awards the silver.

[Build instructions and replay tools](docs/development.md) · [Third-party notices](ThirdPartyNotices.txt) · [Licensing guide](docs/licensing.md)

Original project work is available under the [MIT license](LICENSE). Dependencies and system resources keep their own terms.
