# Which graphics setting helps on the ski run?

**Try Medium with F3.** The only player-facing change here is that Medium no longer runs screen-space ambient occlusion (SSAO), the pass that adds subtle darkening where surfaces meet. **High is still the default and unchanged; Low is unchanged.** Medium still has its four real directional shadow cascades out to 300 m, FXAA, glow, valley mist, snow materials and full course geometry. There is no change to animation, input, skiing or scoring.

## Measured result

These are rendered **Godot 4.8 Forward+, Mesa llvmpipe, 960×540** results on GitHub-hosted Linux, **not GPU FPS or a promise for a gaming PC**. The experiment toggled just SSAO on the same original Medium preset at game revision `cf3ca27`. Each mode ran two same-runner pairs, AB then BA, with the same seeded autoplay, camera, 24 Hz simulation, uncapped drawing, 18 drawn warm-up frames and 42 measured draws per run. Screenshots were taken *after* timing. Start/end physics ticks (178 → 598), camera, rider and scores matched for every pair. Times below summarize the two run medians/p95s; percentages are paired. These short routes do not cover every camera, course, weather condition or machine.

| Course | Median frame time, before → after | p95, before → after | Paired reduction, median / p95 |
|---|---:|---:|---:|
| Park, S-kicker approach | 882.5 → 731.0 ms | 954.7 → 767.2 ms | **17.2% / 19.6%** |
| Race, gate approach | 878.4 → 701.5 ms | 918.5 → 730.9 ms | **20.1% / 20.4%** |

The two Park median reductions were 17.16% and 17.17%; Race was 19.93% and 20.35%. Geometry didn't disappear: Park stayed at 807 median draws / 4,040,682 primitives; Race stayed at 652 / 3,401,651. These counts include the engine's reported geometry, not per-compute-pass GPU timings. Do not compare absolute times across different hosted runners.

**Independent verification on the actual game patch.** A second pair of runners compared the unmodified old and new Medium presets (no diagnostics override). Median frame time was **888.0 → 729.8 ms in Park (−17.8%)** and **947.5 → 705.8 ms in Race (−25.5%)**; p95 was **988.1 → 778.6 ms (−21.1%)** and **1055.1 → 791.3 ms (−25.0%)**. The separate, no-readback timing run is not the video playback speed. Repeated pairs agreed in direction; magnitude, particularly Race, varied between hosted runners. [Exact raw data](exact-native-check.json) · [matched ten-second walkthrough: previous Medium left, proposed Medium right](native-replay.mp4). All 120 captured frames per mode had matching skier position, camera, gates and score; inspected frames retained jump edges, rail/box signs, gates and skier shadows during motion.

**What it looks like.** At the matched endpoint, the per-channel RGB root-mean-square difference on a 0–255 scale was 0.83 in Park and 0.89 in Race, not a bound on individual pixels. The same version's repeat screenshots were identical. The rail/box signs, smooth face of the jump, gate poles and the skier's directional shadow remain visible; dark creases and intersections can lose some subtle depth. See the [full Park](park-medium.jpg) and [Race](race-medium.jpg) pairs.

![Lossless same-size native details of the skier, signs and gate bases, previous versus proposed Medium](native-details.png)

## What not to change blindly

* The **previous** Medium only reduced median time versus High by 6.0% in Park and 5.1% in Race. Stock Low reduced it by about 38% in both, but changes several things at once and visibly weakens gate/skier shadows. These are measured comparisons, not percentages to add together.
* Switching High from 2× MSAA to FXAA alone changed median time by less than 1% in both modes. A 2K rather than 4K shadow atlas had a small Park gain, but Race repeats disagreed. Turning off the sun's variable shadow softness did not consistently help Park. None justifies downgrading the default High look.
* Reducing SSAO from Medium sampling quality to Low while **leaving it enabled** gave just 1.8% in Park and 0.3% in Race. Disabling the pass, not just reducing its sample grade, was the useful switch here.
* Turning off glow saved just 2.8% / 3.2% median time (Park / Race), and hiding the valley mist saved less than 1% in either mode. Both stay on in Medium.
* A tempting two-cascade/240 m Medium layout submitted less geometry and saved 4.4% and 3.3% median time in Park/Race, but introduced diagonal bands on the groomed kicker. It was **rejected**. The proposed game keeps the original cascade sizes, distances and count.

![Matched native crop: clean stock Medium kicker on the left, unwanted diagonal bands in the rejected shadow-map experiment on the right](rejected-cascade-crop.png)

[All measured cases (CSV)](summary.csv) · [Raw per-frame intervals, renderer counts, applied settings and endpoints (gzipped JSON)](raw-results.json.gz). The three controlled sweeps are [presets/AA/shadow filtering](https://github.com/haydawgg/summit-line/actions/runs/50337210098), [shadow layout](https://github.com/haydawgg/summit-line/actions/runs/50338215939) and [ambient and atmospheric effects](https://github.com/haydawgg/summit-line/actions/runs/50340216782). [Exact production patch replay/timing run](https://github.com/haydawgg/summit-line/actions/runs/50342175180) applies **no** diagnostic overrides.

## Check the actual patch at 1080p on a hardware GPU

From a clean PR checkout on **Linux**, with Godot 4.8, a real display and Python 3:

```sh
git worktree add --detach ../summit-settings-before cf3ca27b9c49e172885aa6dcce0d3cc6ee59aba2
python3 tools/compare-frame-profile.py ../summit-settings-before . \
  --output /tmp/summit-medium-hardware --resolution 1920x1080 \
  --pairs 4 --warmup 120 --frames 360 --sim-hz 60 \
  --baseline-quality 1 --candidate-quality 1 --allow-preset-difference ssao \
  --expect-adapter "6600"
```

On the RTX 4050 laptop substitute `4050`. On a hybrid computer, `godot --verbose` lists the Vulkan devices; use `--gpu-index N` if necessary. Each run needs a **new** output directory. The test aborts on the wrong adapter, renderer, VSync, route or an unexpected setting difference. A headless dummy renderer cannot yield graphics FPS. This code was not timed on an RX 6600 XT or RTX 4050.

To compare existing F3 tiers instead, pass `. .` for the two checkouts and use e.g. `--baseline-quality 2 --candidate-quality 1`. To reproduce the original diagnostic on the **unmodified** game, pass the before worktree as both inputs and add `--candidate-treatment no-ssao` at quality 1. Results and PNGs are local; the harness isolates player data. GitHub's on-demand settings workflow is a software proxy, not a substitute for this hardware run.
