# Summit Line: alpine daylight

Compare the same rider, camera, inputs and course before and after the graphics pass. **Before** is `7f01003`; the **after** code is `6d0b76a`. Each silent comparison plays the five-second baseline first, then the revised run. The compact H.264s use a label band outside the image; the original 960 × 540 captures are in the [GitHub Actions run](https://github.com/haydawgg/summit-line/actions/runs/50220995810).

[**Watch Park: kicker, grab and landing**](park-comparison.mp4) · [**Watch Race: a two-gate carve**](race-comparison.mp4)

![Park at the same instant over the kicker, before and after](park-comparison.jpg)

![Race at the same instant, before and after](race-comparison.jpg)

## What to look for

* **Snow:** brushed groomer passes follow the trail, with wind-laid snow on the shoulders. The tiny near-field glints filter out with distance instead of flaring into isolated bright pixels. The blue edge marks still belong to the course, not to the new snow pattern.
* **Mountain:** downhill wave clouds leave open sky above the saddle. The valley mist has a stable, broken crest; it is disabled on Low and its motion stays continuous when the engine clock wraps. Warm direct light and neutral-blue fill preserve a white surface instead of coloring all the snow.
* **Forest:** drooped spruce boughs carry snow on the branch tops and leave darker needles beneath. All 22,000 transforms and per-tree seeds are unchanged in each mode. Four one-surface LODs keep a common crown height. [Native Compatibility material comparison](spruce-study.jpg) (same meshes and camera in an isolated fixture, not gameplay).
* **Rider:** an original #27 race shell wraps the torso in both rigs, an open helmet clears the goggles, and the skis and poles have modeled edges, grips and tips. [Matched native pose study](rider-study.jpg) · [rear-to-front comparison turntable](rider-turntable.mp4). Small gear details are clearest here; the printed color blocks are what read first at chase distance.

## Gameplay observations

**Park:** through approach, takeoff, grab and landing, the near trees now frame the course rather than blending into the snowbank. Brush marks catch in the blue shadow of the kicker; the lip, landing and Rail/Box signs stay clear. The original rider’s solid red back stood out more immediately. On the new shell, the dark outline, pale number panel and warm collar read before the digits, especially on a small screen. No whole-tree-cell disappearance or distracting brightness pulse was visible in this run.

**Race:** at roughly 65–92 km/h, the first blue gates, the red pair beyond, and the skier stayed separable against the open snow. The nearer spruces no longer wash into the bank; the red boundary net has less contrast against the darker trees. No whole-cell forest pop or new flash was apparent during these two crossings. These five-second shots are not an all-course, all-camera visibility test.

## Verification & cost

* The full [Godot 4.8 regression run](https://github.com/haydawgg/summit-line/actions/runs/50221018528) passed: 38 suites plus a fresh Park launcher smoke test and a Race launch. The five-second captures contain 120 aligned frames per mode, or 1,200 fixed physics ticks. Rider position, camera transform/FOV, gate counts and score agree at every captured frame in each pair. The Park source run logged a clean Safety; the Race clip passed two consecutive gates.
* Original input handling, skier physics, checkpoint positions, scoring and replay compatibility were not changed. The tree meshes submit **352 / 152 / 48 / 32** triangles per instance, within the previous **364 / 152 / 72 / 32** limits. One tested tail-grab pose fell from 24,664 to 15,784 visible rider mesh triangles on the segmented rig, 23,712 to 14,832 on the skeletal rig.
* The numbers below are for **High, Godot 4.8 Forward+, 960 × 540 on Linux Mesa llvmpipe**, not hardware FPS. Draws/primitives are medians across the 120 captured frames. Timings come from a *separate*, no-readback, uncapped AB/BA run: 2 pairs × 42 measured frames (18 warm-up frames per run). Times pool 84 frames per revision per mode. Short p95 samples can vary on a shared software runner.

| Mode | Median draws, before → after | Median primitives, before → after | Median frame ms, before → after | p95 frame ms, before → after |
| --- | ---: | ---: | ---: | ---: |
| Park | 842 → 834 | 4,317,524 → 4,112,736 | 992.0 → 971.0 | 1031.3 → 1018.0 |
| Race | 680 → 672 | 3,809,620 → 3,610,488 | 1272.4 → 1204.9 | 1360.9 → 1270.1 |

[Raw frame times, renderer counts and matched endpoints](render-budget.json). The 24 FPS **video** cadence is the simulation sampling rate, not the measured frame rate. A native RX 6600 XT or RTX 4050, Windows, physical controller and other lighting/camera angles were not tested for this review.

### Reproduce

Run the game normally with `./play-summit-line.sh`; use `sh tools/run-tests.sh` for all regression suites. From the candidate checkout, on a Vulkan-capable Linux display with Godot 4.8 and ffmpeg, run:

```sh
git worktree add --detach ../summit-visual-before 7f01003790b4bae3bb7023aecbb44198af39fad9
tools/graphics-review/capture.sh ../summit-visual-before . /tmp/summit-park-review park
tools/graphics-review/capture.sh ../summit-visual-before . /tmp/summit-race-review race
python3 tools/compare-frame-profile.py ../summit-visual-before . --output /tmp/summit-frame-review --resolution 960x540 --modes park race --pairs 2 --warmup 18 --frames 42 --sim-hz 24 --no-capture
```

Use new output directory names on repeat runs. Source stills and footage are from the actual game, not concept art.
