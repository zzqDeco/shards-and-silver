# A winter evening at the inn

![Snow at the door, the taproom, the page and the last moment before a shot](tavern-review.webp)

These are Mac game frames from the two language settings. The snow outside
the arched windows follows the viewing angle. Indoors, the bar stools have a
different silhouette from the seats at the tables. Copper service pieces,
stoppered bottles, worn oak and the brass joints on the roof beams pick up
the same warm light.

## What to look for

[Compare the flicks](crest-flick.webp) at **20%, 55% and 100%** power.
The left index points along the shot. On the right, the thumb holds the
curled index while the other three fingers fan out. The index springs
past the thumb before the wrist follows. Try moving the strike point to
either side of the rim. The guide stays to the left of the crest.

The Mac replay sent mouse and touch events through SDL at 60 updates per
second. Drags, precision shots and a short swipe fired on the release
update. The three precision shots launched at 2.900, 6.750 and 12.150 game
units per second. Both hands withdrew within 160 ms. Cancelling in
precision mode cleared the pull without firing. These checks measure
simulation timing. Display latency and physical iPhone input remain untested.

[Compare all four seats](table-views.webp) during arrival, service and aim.
Follow the tray from the aisle to the moment the coins leave it. The hand
reaches below the table before the blade comes into view. The same staging
transforms drive the grip, steel, settling splinters and the final prop.
The four knights share their armor. Heraldry, eye lines and small reactions
identify each player.

The editable [Blender sources](../art/README.md) contain 120 meshes,
90,436 triangles and two rigs. Re-exporting all eight packs and baking
them in a clean directory reproduced the runtime data byte for byte.
Jolt still uses the gameplay shapes. A change to the chip in a blade cannot
move the rebound plane.

## Review by change

Each link opens a frame from a native replay. The first view shows the old
art with the measurement tools. The following views isolate a feature, so
some show an earlier version of the surroundings. The three power levels
and the four seat views above show the combined build.

| Focus | Check in the game | Source |
| --- | --- | --- |
| [Camera reference](art/door.webp) | Follow the long bar from the entrance | [Replay](../tests/session.inl) |
| [Steel and leather](art/relic.webp) | Check the warm guard and the low banking edge | [Blade](../art/relic.blend) |
| [Loaded finger](art/glove.webp) | Check both the guide and the thumb brace | [Gauntlet](../art/hands.blend) |
| [Serving and the draw](art/table.webp) | Track the hilt while coins leave the tray | [Pieces](../art/pieces.blend) and [bridge](../art/timber.blend) |
| [Room from a stool](art/resident.webp) | Look for gaps between repeated meshes and their shadows | [Instance builder](../src/art.zig) |
| [Door contact](art/sleeve.webp) | Check the cuff against the rigid bracer | [Joint transforms](../shaders/mesh.glsl) |
| [The page](art/tray.webp) | Watch the turn, grip and weight of the tray | [Cast](../art/people.blend) |
| [Taproom](art/bar.webp) | Compare the turned stools, counter and shelving | [Bar](../art/furniture.blend), [props](../art/dressings.blend) and [inn](../art/house.blend) |

[Inspect the cellar props and the view through the glass](art/cellar.webp).
These four close-ups use temporary inspection cameras and the game shaders.
The cider case sits behind the return of the bar. The hinged chest sits
behind the edge of the walkable gallery. No inspection camera is included in
the game.

## Match checks

The table shows automated Mac clients on loopback with English and Chinese
interfaces. Each replay used a fresh output directory. The number of shots
counts unique launches across the table.

| Match | Shots | Scores in seat order |
| --- | ---: | --- |
| Two seats | 18 | 10 / 8 |
| Three seats on the second map | 27 | 9 / 2 / 7 |
| Four seats, rematch and return to the inn | 36 | 10 / 4 / 3 / 1 |
| Four seats on the second map | 36 | 6 / 1 / 6 / 5 |
| Casual relay | 36 | 10 / 4 / 3 / 1 |
| Ranked referee with a rolling disconnect | 36 | 10 / 5 / 3 / 0 |

The two four-seat LAN runs were repeated for the revised hand poses.
Both totals matched the earlier runs with the same inputs.
The ranked test disconnected a peer while a shot was in flight. It verified
one admission, one receipt, no forfeits and the expected balances for all four
temporary accounts. The casual harness now paces its simulated clock against
elapsed time. The previous 31 ms sleep could let a 15 Hz host exceed the
relay budget on a fast renderer. The server budget and protocol stayed fixed.

The earlier 30 Hz film predates the hand revision and follows 36 launches to **4 / 8 / 3 / 3**. A change
in the sampling rate changes the input schedule. Use the 15 Hz fixtures
above for score comparisons. Film frames and game audio came from the test
client. These runs did not use a public table.

## Frame cost on the review Mac

These timings predate the hand revision. The review Mac used an Apple M1 Pro,
KosmicKrisp and a 1280 × 720 game target. Three warm pairs alternated
the earlier and revised art on the same machine. The 30 Hz tour reached all
24 named markers at identical steps in all six runs. Each column reports
the median of three run statistics, except the counts, which cover 2,358
frames per build. Host time includes waiting for the previous frame and image
acquisition. These timings exclude screen readback and video encoding.

| Measure | Earlier art | Revised art |
| --- | ---: | ---: |
| Host frame P50 | 8.681 ms | 8.423 ms |
| Host frame P95 | 9.644 ms | 10.617 ms |
| Host frame P99 | 9.894 ms | 12.391 ms |
| Update P50 | 1.684 ms | 0.728 ms |
| Frames above 16.67 ms | 2 | 2 |
| Frames above 33.33 ms | 0 | 1 |
| Peak resident memory, rounded down | 126 MiB | 124 MiB |
| Dynamic geometry per frame, P50 | 14,658,408 B | 2,022,632 B |

The new upload figure includes per-instance data from the separate GPU
probe. Indexed model geometry stays resident. Both color and shadow passes
test visibility, and small background objects use a coarser mesh. Two-joint
blending deforms leather and cloth without bending metal plates.

The **P95 and P99 target remains open**. The update and upload savings
did not eliminate longer waits and submissions. In one run, a 36.498 ms frame at the counter included 36.008 ms inside the frame acquisition step. This interval includes the frame fence and swapchain acquisition. The probe cannot attribute the delay to either operation alone. Cold pipeline creation
is outside the warm comparison. A separate timestamp pass reported 5.292 ms
at P50 and 6.197 ms at P95 for shadows, world and UI before the final blit.
The interval through the shadow pass was 0.386 ms at P50, including dynamic
casters. Static shadow caching could save only part of that interval, so
shadows remain live.

## Repeat the review

Build the native test target first. For profiling, include the companion
[frame profiler](https://github.com/zzqDeco/shards-and-silver/pull/57).
Run the GPU probe separately from the paired host measurements.

```sh
scripts/build.sh test
env -u SHARDS_ONLINE_URL build/macosx/Shards-test --out captures/host-tour --tour --touch --profile -ShardsLanguage zh
python3 scripts/profile.py captures/host-tour/frames.csv
env -u SHARDS_ONLINE_URL SHARDS_GPU_TIMING=1 build/macosx/Shards-test --out captures/gpu-tour --tour --touch --profile -ShardsLanguage zh
python3 scripts/replay.py --bilingual --rematch --leave
python3 scripts/replay.py --bilingual --second
python3 scripts/replay.py --bilingual --relay
```

The local Apple checks cover Mac packaging, unsigned device builds, the
simulator build, gesture routing and interruption logic. A physical iPhone
still needs a playthrough for simultaneous movement and look, cancellation,
haptic feel, background resume, thermal behavior and display cadence.
