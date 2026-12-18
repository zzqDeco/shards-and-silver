# Riichi on the tavern table

![All 34 faces in game order, laid out on oak](set.webp)

Each row shows a suit in order from one to nine. The last row holds the
four winds, then the White, Green and Red Dragons. Every tile uses the same
green back. A hidden tile gets a blank cap so the renderer has no private
face to reveal when a hand moves.

![A call in a four-player LAN East match with the Chinese interface](play.webp)

The frame above comes from a local four-client match. The views below
hold the room and hands still for a closer look at the models.

![Four seats around the oak table, with a Red Dragon held in the right hand](table.webp)

Use the oak grain, the knight's glove and the double wall to judge the size of
the tiles. All 136 share a single shell. Thirteen stand in front of the player,
tilted back about 2.5 degrees. The 17 stacks in the near wall are just under
36 cm across at the reference scale.

![Standing hand in front of the double wall, viewed from the left](hand.webp)

## Physical references

The [AMOS SMART specification](https://shop.taiyo-chemicals.co.jp/view/item/000000000030)
gives a height of 28 mm, a width of 21 mm and a thickness of 16.5 mm.
At 0.0125 table units per millimetre, two tiles laid flat make a wall 33 mm
high. The hand, wall and discards all use this scale.

I used [a seated view of a game](https://ameblo.jp/1976111323/entry-12806278646.html)
and [a close view of a call](https://note.com/y8t2r/n/nff403362cb4b)
to judge the spacing, the narrow band of colour on the back and the size
of the tiles against a finger. The 3.2 mm jade green back, 0.14 mm gap and
depth of the cuts are modelling choices. The photos are references only.

The [Blender file](../riichi.blend) contains the shell, a flush cap for hidden
faces and 34 original designs covering characters, circles, bamboo and honours.
The recess walls and enamel are geometry. Run [the exporter](../export.py)
in Blender 4.5 to refresh the [game asset](../../src/art/riichi.glb).

## Light across the engraving

![The lamp crosses the Three of Characters and One of Circles](lamp.webp)

Watch the two sides of the red character and the outer ring of the circle.
The camera, tiles and room clock stay fixed while the key light moves.
The enamel starts roughly 0.11 mm below the face. Wide strokes reach about
0.46 mm and the deepest pocket reaches 0.56 mm. The mesh carries the curved
normals through the bevels. The shader uses depth and lamp angle to estimate
how much light the lip blocks inside each cut.

## Render the full set and six close views

From the repository root on an Apple silicon Mac, run

```sh
scripts/build.sh study
SHARDS_STUDY_SET=1 build/macosx/Riichi-study --host --film --out captures/riichi-set
build/macosx/Riichi-study --host --film --out captures/riichi-study
```

The offline preview renders a single frozen pose through the game's Vulkan
renderer. Lighting and the tile positions stay fixed as the camera moves.
The preview exits after writing six frames under `captures/riichi-study/sequence/`.

| Frame | What to look for |
| --- | --- |
| 00000 | Size of the entire hand relative to the knight and the table |
| 00001 | Readability of the faces and spacing at seated height |
| 00002 | Contact with the oak, tilt and thickness of the two wall layers |
| 00003 | Thumb and index finger on opposite sides of the Red Dragon |
| 00004 | Enamel wells, polished shoulders and grain |
| 00005 | Colour split, rounded edges and the exposed indicator |

For the four-second light pass, allow about 320 MiB for 120 frames at 30 fps.

```sh
SHARDS_STUDY_SWEEP=1 build/macosx/Riichi-study --host --film --out captures/riichi-light
```

To check the cut depths, normals, dimensions, contact heights of all 135
resting tiles and the gap between the finger pads and the drawn tile, run

```sh
scripts/zig.sh test -lc --dep collection -Mroot=src/riichi_study.zig \
  -Mcollection=build/riichi-study/collection.zig \
  --test-filter 'study ' --test-filter 'scene riichi' --test-filter 'scene indexed bank'
```

For a playable regression that deals, selects and discards these tiles across
four local Mac clients, run

```sh
scripts/build.sh test
python3 scripts/replay.py --lan-east --bilingual --out captures/riichi-game
```
