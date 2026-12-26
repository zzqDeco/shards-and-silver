# Editing the tavern

The game reads the exported [GLBs and paint sheets](../src/art/) at build time. See [the close-ups and performance notes](../docs/art-review.md) for the current review.
A normal Mac or iPhone build needs no Blender installation.

The [Riichi gallery](studies/README.md) shows all 34 faces and a live hand. Its offline Mac preview uses the same GLB and shaders as the playable builds.

| Source | Contents |
| --- | --- |
| [pieces](pieces.blend) | One- and three-point silver, four reliefs, the die and the tankard |
| [Riichi](riichi.blend) | A shared bevelled shell with a jade green back, a blank cap for concealed tiles and 34 engraved faces, including a bird on One Bamboo and a rosette on One Circle |
| [relic](relic.blend) | Broken sword, guard and splintered wood at the point of impact |
| [timber](timber.blend) | The piers, arch and bridge span for both tables |
| [furniture](furniture.blend) | Oak tables, two stool patterns, the L-shaped counter, taps, four bottle shapes and a cup rack |
| [house](house.blend) | Entrance, winter cart, roof trusses, windows, hearth and hanging lights |
| [dressings](dressings.blend) | Casks, orchard bin, open cider case, strapped chest, pewter cup, candles, posts and banners |
| [people](people.blend) | Innkeeper, page, four knight houses, travelers and serving tray |
| [hands](hands.blend) | First-person gauntlet, fingers and sleeve |

## Change a model

1. Open a source file in Blender 4.5. Select a mesh in the Outliner and use **Frame Selected**. Overlays are hidden for the initial view. Use the viewport Overlays control to show them.
2. Edit vertices in local space. The pivot locates the mesh on its hinge, table, body or hand. The editor arranges static objects for inspection. Only the mesh coordinates travel to the game.
3. Save the source and run the exporter from the repository root. For example, to change the tankard, run the following commands.

```sh
blender --background art/pieces.blend --python-exit-code 1 --python art/export.py
scripts/build.sh test
python3 scripts/replay.py --duo
```

Review the close-ups at the bar and during a shot. Run `scripts/test.sh` to check the blade, handles and moving pieces against their gameplay coordinates. Commit the source and its matching GLB together.

## Geometry and paint

Mesh names become Zig identifiers. Keep them unique and use lower-case letters, digits and underscores. The exporter maps Blender Z up to game Y up. Apply rotation and scale before rigging. Each face needs a flat normal, one vertex color across the face and a UV map into [patina.png](../src/art/patina.png).

The 256 × 256 atlas uses sixteen 64-pixel tiles. Color supplies the base paint and the atlas adds grain, thread or wear. A material name matches a surface in [draw.zig](../src/draw.zig). The `@` prefix lets the game tint that material for a house or a light. The zero UV pair is reserved for untextured geometry. Each Blender file packs its own copy of the atlas. After changing the PNG, replace the packed image in each source, save it and re-export every pack.

[pack_art.py](../scripts/pack_art.py) accepts the uncompressed glTF 2.0 subset produced by [export.py](export.py). It validates the shared image and writes platform-local mesh data, a Zig index and one texture for Vulkan. Jolt uses separate [gameplay shapes](../src/shapes.zig). Changing the art cannot resize a collider.

### Close-up paint

The exported UVs keep their 4 × 4 tile arrangement. During packing, the
environment uses the reference sheet, tabletop objects use
[the goldsmith sheet](../src/art/goldsmith.png) and hands and people use
[the tailor sheet](../src/art/tailor.png). Each close-up tile has 128 pixels
per side. Keep a two-pixel gutter on the larger sheets. They are original RGB
pixel patterns, with neutral paint at 204. The game combines all three sheets
into a single sampled image and attenuates detail at a distance.

## Pose a character

The two armatures set the poses. Keep each part parented to its bone and edit the hand keys at 24 fps.

At runtime [art.flex](../src/art.zig) blends two transforms over a local strip
of leather, cloth or skin. The fingertips use the same contact targets as the
rigid pose. Plate and trim stay rigid. Check the color pass and the shadow
when changing a joint. The hand and sleeve bindings live in
[hands.zig](../src/hands.zig), the keeper’s smile and the page’s cuffs in
[knights.zig](../src/knights.zig).

| Frame | Pose | Contact |
| --- | --- | --- |
| 1 | Rest | Natural curl |
| 9 | Flat | Palm against the door |
| 17 | Point | Left index sights along the shot, other fingers brace on the table |
| 25 | Grip | Fingers around the tankard handle |
| 33 | Cocked | Thumb holds the curled right index at full power, three fingers spread |
| 41 | Extended | Index springs past the thumb on release |
| 49 | Ready | Thumb and index touch even at the lightest pull |

[The hand rig](../src/hands.zig) blends Ready into Cocked with shot power,
then opens towards Extended from the launch frame. Keep the contact point
at 0.116 along the index tip's local Z axis. Check both pads together at
half power as well as at the keys. The guide uses the mirrored Point pose.
Its anchor follows the crest centre while the right hand follows the rim.

![Three precision shots at 20, 55 and 100 percent power](../docs/crest-flick.webp)

Mac practice table at one-eighth speed. Each shot uses the same contact and
direction. The index straightens before the wrist follows through.

## Stage a scene

Use the stool, bottle and barrel variants assigned in [hall.zig](../src/hall.zig).
Keep the approaches to both tables clear. Their eight seats and the counter
are also navigation targets. At the practice table, the [staging code](../src/staging.zig)
supplies the service tray and the sword grip. Test the instant before the draw
as well as the planted blade. The sword stays out of sight for the first
120 ms as the hand drops below the rail.

The people file uses a six-second loop from frame 0 to 144. Match the first and last frames. The exporter samples breathing and glances every third frame. [The motion reader](../scripts/poses.py) resolves the hand bind offsets, and [the game](../src/rig.zig) interpolates the resulting local transforms. Arm reach, seating, the tray and cloth motion still respond to the game state. Inspect hand contact in the entry, the first drink and a pull before submitting a new pose.
