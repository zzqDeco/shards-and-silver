# Riichi on the tavern table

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
0.32 mm recess are modelling choices. The photos are references only.

The [Blender file](ivory.blend) contains the shell, a flush cap for hidden
faces and 14 original designs covering characters, circles, bamboo and honours.
The recess walls and enamel are geometry. Run [the exporter](../export.py)
in Blender 4.5 to refresh the [adjacent GLB](ivory.glb).

## Render the six views

From the repository root on an Apple silicon Mac, run

```sh
scripts/build.sh study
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

To check the dimensions, the contact heights of all 135 resting tiles and the
gap between the finger pads and the drawn tile, run

```sh
scripts/zig.sh test -lc --dep collection -Mroot=src/riichi_study.zig \
  -Mcollection=build/riichi-study/collection.zig --test-filter 'study '
```

This study is for visual review. Playable builds still use the full
[34-face set](../riichi.blend) and its existing picking and animation logic.
