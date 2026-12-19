# Pose lab and rig reference

Deterministic pose captures for the skier rig. Everything here is generated
from code in `ski_game/tests/pose_lab*.gd`; no model or animation assets are
used.

## Contents

- `contact_sheet.png` — the 27 reference poses rendered with the skinned
  `Skeleton3D` rig (`--rig=skeletal`), quarter view.
- `contact_sheet_segmented.png` — the same poses with the legacy overlapping
  rigid segments (`--rig=segmented`), kept as the visual baseline.
- [One-handed grabs, before and after](grab_comparison.jpg) — the first
  park kicker at the same frame and the Tip and Blunt quarter views. Both
  columns use matching cameras, crops, and the segmented rig.
- [Touchdown motion study](touchdown/README.md) — a tucked glove handoff and shoulder spotting through a switch 180.
- `../../ski_game/tests/golden/pose_golden.json` — checked-in joint and
  rig-pose snapshot for every scenario (`res://tests/golden/pose_golden.json`).

Flight fixtures lower the reference snow plane by 0.85 m for rendering
only. They take off in place, so a plane at boot height would hide the
tips and tails of angled skis. Grab cameras also frame 0.34 m lower to fit
the folded rider. Neither adjustment changes joint coordinates or gameplay.

The contact sheets are for humans to review; the numeric gates in
`ski_game/tests/pose_checks.gd` are authoritative for regressions.

## Scenarios

`pose_lab_core.gd` drives a `Skier` directly on a fixed 240 Hz pose clock
(`DT = 1/240`), using the normal gameplay API (`respawn`, inputs, pop, takeoff,
rail mount):
`idle, carve_l, carve_r, tuck, brake, butter_tip, pop_coil, takeoff_extend,
air_open, air_spot, flip_tuck, grab_safety, grab_mute, grab_tip, grab_japan,
grab_tail, grab_blunt, grab_truck, rail_enter, rail_balance, rail_switchup,
sw_leave, landing_compress, sketch_recover, pole_plant, push, cheer`.

## Commands

From the repo root (replace `engine/Godot...` with your Godot 4.8 binary):

Regenerate the golden pose snapshot (headless):

```
engine/Godot_v4.8-stable_win64_console.exe --headless --path ski_game \
  --script res://tests/pose_lab.gd -- --rig=segmented \
  --json=res://tests/golden/pose_golden.json
```

Render fixed-pose PNGs (windowed; one PNG per scenario and view):

```
engine/Godot_v4.8-stable_win64_console.exe --path ski_game \
  --script res://tests/pose_lab.gd -- --rig=skeletal --views=quarter \
  --out=C:/tmp/pose/skel
```

Useful options after `--`: `--scenarios=a,b` (default all), `--views=quarter,
side,front,back`, `--out=prefix`, `--json=path`, `--overlay=1` (green skeleton
overlay), `--rig=segmented|skeletal`. The game itself accepts `--rig=skeletal`
to draw with the skinned rig; segmented remains the default.

Run the numeric pose checks (standalone, including golden comparison):

```
engine/Godot_v4.8-stable_win64_console.exe --headless --path ski_game \
  --script res://tests/pose_checks.gd -- [--golden=none] [--verbose=1]
```

`tests/regression.gd` also runs the same suite (`_test_pose_checks`).

## Gates

`pose_checks.gd` checks, across all 27 scenarios:

- foot/ski pin, boot==ski transform, knee/ankle and shoulder/elbow bone chain
  closure, joint anchors and 0.5 m spine chord;
- bone basis orthonormality, finite values, joint limits (knee <= 142 deg,
  elbow <= 125 deg), arm reach and minimum arm extension (>= 0.48 of full
  arm span);
- self-intersection clearance for helmet, hand, knee and shin shapes (>= 0);
- grab hand contact to the binding target (all grabs + Truck Driver) and
  minimum pairwise grab silhouette difference (>= 0.15 m on leg/ski joints);
- all six one-handed grabs on both sides: held-ski lift (>= 0.08 m),
  ski pitch separation (>= 8 degrees), entry and release continuity,
  a level free ski before touchdown, and a parallel stance after release;
- skin weight sum/range, bone index range, bone table and bind table,
  renderer toggling and bib anchor children;
- worst per-frame joint displacement (`<= 0.09 m`) and bone rotation
  (`<= 38 deg`) across pop release, landing compression, grab entry/release,
  real grounded rail approach -> mount -> switch-up -> exit, and finish
  celebration entry / cancel fade / rest entry (240 Hz clock);
- ragdoll rig seam after a crash: joint dictionary sync, bone chain lengths,
  spine chord/segments, orthonormality and finiteness;
- per-frame pose CPU cost (headless), determinism on recapture, and golden
  snapshot drift within `GOLDEN_TOL = 0.002`.

If a pose change is intentional, update the golden JSON with the command above
and re-render the contact sheets so the visual and numeric references agree.
