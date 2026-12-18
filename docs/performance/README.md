# Comparing Summit Line frame time

Use the **same scene, rider, camera, renderer and quality** for both builds. The
tool below runs the real Park and Race scenes with a fixed autoplay input and
simulation step. It times wall-clock intervals between rendered frames, not the
game's simulated 60 Hz. Saving an image happens after the timing window.

## 1080p result: real frames, software Vulkan

This did **not** demonstrate a doubling of frame rate. Both builds rendered
the same Park takeoff and Race run in the stock High preset, at 1920×1080 in
Godot 4.8 Forward+. The GPU here was Mesa 25.0.7 **llvmpipe**, which renders
on the CPU; these frame rates are **not** representative of a Radeon RX 6600 XT.
The hardware reproduction command is below.

| Route | Pooled FPS, main → PR | FPS change in A/B, B/A | Median frame, main → PR | p95 frame, main → PR |
| --- | ---: | ---: | ---: | ---: |
| Park | 0.695 → 0.723 | +7.3%, +0.8% | 1430 → 1385 ms | 1577 → 1575 ms |
| Race | 0.684 → 0.747 | +4.7%, +14.2% | 1455 → 1338 ms | 1631 → 1508 ms |

Each mode had two matched pairs in opposite order, 16 warmup draws followed by
32 timed wall-clock intervals per run; simulation advanced at a fixed 24 Hz.
Pooled frame times use 64 intervals per version per mode. That is a short test,
not a statistically robust tail estimate or proof of a general FPS change.

All start/end rider and camera states matched. **4/4 native endpoint PNG
pairs matched byte-for-byte**; draw counts and submitted primitives were identical
in 128/128 matched scored frames. [Raw frame timings, renderer counts,
capture hashes and the rejected culling experiment](1080p-evidence.json) are
included. Exact local reproduction of this short workload: use the command
below with `--pairs 2 --warmup 16 --frames 32 --sim-hz 24`.

![Same production Park takeoff and Race turn: main on the left and performance changes on the right](park-race-comparison.jpg)

This comparison is scaled for the page. Pixel equality was checked on the
independently saved **native PNGs**, not on this JPEG. Park's sampled p99 did
not improve (1600 → 1614 ms); these results do not promise smoother worst-case
frames. In the rejected fence experiment, Race also varied by order
(−2.4%, +5.5%).

## Run a paired benchmark on a gaming GPU

From the performance branch, on a Linux desktop with Godot 4.8, Python 3 and a
Vulkan-capable GPU (for example an RX 6600 XT):

```sh
git worktree add --detach ../summit-before 7b8b9ff1018b1adc344671475fc46401ad58adca
python3 tools/compare-frame-profile.py ../summit-before . \
    --resolution 1920x1080 --pairs 4 --warmup 120 --frames 360 \
    --output /tmp/summit-1080p-results
```

Use a **new** output directory for each run. `GODOT_BIN` can select the 4.8
executable. Keep background load, display mode and driver settings constant;
disable any external FPS limiter or forced vsync. If multiple GPUs are present,
check the recorded adapter is the one you meant to test. The runner gives
Godot temporary XDG player data, so it does not use your best times, replays,
settings or ghosts. The project import cache may be populated.

Read `summary.json` for the per-run median, p95 and p99 frame times (lower is
better), FPS computed from *mean* wall time, and the paired FPS ratios. The
output directory also has raw frame times, renderer metadata, end-frame PNGs
and logs. The tool alternates baseline-first/candidate-first across pairs and
refuses to compare mismatched rider/camera states or settings. Compare repeated
baseline captures before interpreting a full-frame pixel difference. Small
differences in timing need several pairs; do not extrapolate from one run or
from a particle/script microbenchmark.

If the hardware run does not approach 2×, identify the expensive pass before
changing content. Godot 4.8 can show GPU pass times in a separate, instrumented
run. On Linux, from the same checkout:

```sh
p=$(mktemp -d)
XDG_DATA_HOME="$p/data" XDG_CONFIG_HOME="$p/config" godot --path ski_game \
    --windowed --resolution 1920x1080 --rendering-method forward_plus \
    --rendering-driver vulkan --disable-vsync --max-fps 0 --gpu-profile \
    --quit-after 480 -- --autoplay --park --quality=2 --startz=72 --vtarget=15
```

Pick the most expensive reported pass on your GPU; do not use instrumented
FPS as the before/after benchmark.

Quality is **High, Forward+ Vulkan** on both sides, with the game's MSAA,
lighting, shadows, weather and draw distances intact. Full gameplay regression
suites are separate: `sh tools/run-tests.sh`.

## What is optimized (and what is not)

| Path | Change | Check on this revision |
| --- | --- | --- |
| Rider pose | Skip writing 16 bones when the segmented version is visible. Update them before showing the skinned version. | All 27 numerical pose snapshots in **each** rider mode matched the baseline byte-for-byte; an immediate rig switch is regression-tested. |
| Park takeoff normals | Look up only candidate features in the existing 20 m bins instead of scanning every feature for every sample. The same finite difference stops at the same lip. | All 10,089 sampled normals matched exactly, including takeoff and bin boundaries; the 30 / 60 / 144 Hz kicker suite passed. |
| Snow spray | Stamp each 12-card packet with one transform and one data update instead of 24 setter calls, preserving ring order, seeds and expiry. | 480 cards are still available. All 15 isolated 512×288 images matched in **both** Vulkan Forward+ and OpenGL, including wrap, expiry and restart. See `tools/snow_wake_probe.gd` to rerun. |

Before and after a 39-tick snow-wake capture (isolated effect, native 512×288,
Forward+). These are the original PNGs produced by each build, not retouched
screenshots. Their bytes are identical.

| Baseline | Packet mesh |
| --- | --- |
| ![Baseline snow spray](snow-spray-before.png) | ![Optimized snow spray](snow-spray-after.png) |

Six alternating matched CPU samples measured one default-rider pose update at
51.64 → 31.13 µs (baseline/candidate medians). The Park normal lookup measured
14.38 → 13.26 µs but won only 4 of 6 pairs. An isolated eight-sample snow
emission benchmark measured 3.00 → 1.04 µs per packet. **Do not add those
percentages together:** script time is only one part of a complete frame.

### A change we did not ship: splitting the safety fence

All 900 posts, original mesh tessellation and shadows were kept. Groups of 16
let Godot skip off-camera posts, and four isolated 640×360 Forward+ frames
matched the originals pixel-for-pixel. The extra draws mattered: in a long
chase view the *fence-scene* shadow pass fell from 259,200 to 26,496 primitives,
but went from 4 to 23 draws. Across the **whole Park frame**, median submissions
fell from 3.60M to 3.37M primitives while draw calls rose from 841 to 915. In
both native 1080p Park comparisons throughput went the wrong way (0.949× and
0.925×). The shipped code therefore leaves the fence renderer identical to
the baseline; the isolated triangle reduction is not counted as a delivered gain.

We also tried removing axial rings from the posts: a few reference edge pixels
changed, so that variant was rejected as well. An experimental terrain texture
gate was left out because matching scalar weights does not establish matching
anisotropic filtering or improved GPU time.
