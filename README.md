# Summit Line

A physics-driven alpine ski game made in **Godot 4.8**: a giant-slalom race and a freestyle terrain park on a procedurally generated mountain. Everything is built in code; there are no external art or audio assets.

![Title](docs/title.png)
![Backflip in the park](docs/backflip.png)
![Bail](docs/bail.png)

## Features

- **Twin-stick body control.** No trick buttons: the left stick drives your legs and skis, the right stick coils your upper body. Hold ←/→ to wind up a spin and let go as you leave the lip — release early and the charge leaks away on the snow, release late and you take off twisted. Push ↑/↓ to load a flip. Tricks come out of motion and timing.
- **Rigid-body flight.** Angular momentum is set at takeoff and conserved in the air. Tucking speeds rotation up; opening up (spotting) slows it down. Landings are graded: clean keeps your speed, sketchy scrubs speed, breaks your combo and briefly staggers you, and only crashes go to the ragdoll. Landing sideways catches an edge and kills the sideways slide.
- **Momentum on the ground.** Tap the brake to scrub speed without turning across the slope, or hold it for a full hockey stop. Hold tuck to absorb a compression (kicker transition, knuckle, roller or landing) and let go to extend and pump out with a push along the snow. Carving keeps speed; skidding scrubs it hard.
- **Freestyle park.** S/M/L/XL kickers with real table, knuckle and landing geometry, plus boxes, rails and a kink rail with balance. Tricks are recognized from the motion: spins, flips, corks, rodeos and mistys, grabs, shiftys, slides and butters, with combo scoring. Rail and box entries are angle-sensitive: aligned mounts stay fast, skewed entries scrub speed and throw your balance, and a sideways hit catches an edge and bails.
- **Giant slalom.** 36 gates, 4 jumps, gate penalties and trick time bonuses. Race your best run's ghost, and switch between the Classic layout and a Daily layout that reseeds the gates each day.
- **Park scoring that rewards variety.** Repeating the same trick in one combo earns half as much each time, the combo multiplier caps at ×10, and a butter only counts while you are actually moving.
- **Challenges and stats.** Twelve challenges and lifetime stats (title menu → CHALLENGES / STATS). Jump Session goals are saved between sessions. A clean hop counts toward First Touchdown and airtime even if it has no trick name. Returning to the title or quitting mid-run keeps the stats already earned without marking that run finished.
- **Ragdoll crashes.** A mass-weighted position-based ragdoll with joint limits, snow friction, poles hanging from their straps, and skis that release on big crashes.
- **Visuals.** Warped-ridge mountains with layered rock, snow held in gullies and on ledges, and drifting cloud shadows; a groomed piste with corduroy and sparkle; about 22k snow-laden conifers with four detail levels; diamond dust in the air; a cloud sky, ski tracks, snow spray, blue aerial haze and a split-tone grade. The rider has a lofted technical jacket — flared hem, tapered waist, shaped shoulders and a raised collar — with smooth tapered limbs instead of capsules. Each ski follows the snow under it independently — pitching over lips and knuckles, rolling with the local cross-slope and lifting clear of the surface instead of sinking in. Terrain and forest use distance-based detail levels, and F3 switches graphics presets.
- **Replays and jump telemetry.** Runs are recorded deterministically (inputs and events) and replay exactly; F5 saves a copy, F6 watches it back. F7 shows a jump's pop timing against the lip, takeoff rates and how close the landing came to each crash limit.
- **Synthesized audio.** A quiet generated ambient music loop with its own volume, centered wind, clean-edge hiss, directional skid and spray, rail ring and box thrum, an air swish that pulses with your spins, impacts, and UI sounds. Impacts and gear sounds come in several takes so repeats never sound identical, a short outdoor reverb gives them space, heavy hits briefly dip the wind, pausing fades the mountain down instead of cutting it, and a limiter keeps a big crash from clipping.
- **Find your line.** Advance park signs identify deck sizes and rail approaches; markings frame takeoffs, entries, and landings. The chase camera looks ahead to the terrain. Optional hints teach timing without steering or jumping for you.

## Park Jam: one line, three attempts

From the **Park title**, press **K / D-pad Down**. Drop straight into the real middle-Park line: **M kicker → long box (skier's left) or down rail (right) → L kicker**. Normal ski controls, terrain and trick values apply. Land a trick to bank that feature once; ride past it for zero. An **R / Y** during the run, a bail, or the 35-second limit ends that attempt with whatever already counted.

Each scorecard compares its three contributions with the previous best **whole line**, never a theoretical sum of the best individual features. After three attempts the best single total wins. The card opens on the run you just skied. Use **← / → or D-pad Left / Right** to select any completed run, including the marked series winner. **F6 / L3** watches that exact take (**F6 / gamepad X** returns to the scorecards early), **F5 / gamepad X** on the card saves it, **R / Y** starts the next run or a fresh series, and **Backspace / Back** returns to the title. Save any takes you want to keep before starting a fresh series or leaving. This jam has its own personal best; it never changes normal Park scores, challenges, markers, or the full-run replay slot. Watching a replay awards nothing. [Watch the line and compare both scorecards](docs/park-jam/README.md).

## Running it

1. Download **Godot 4.8** (standard build — the project targets 4.8 exactly; the launchers and test runner warn on any other version) from <https://godotengine.org/download>.
2. **Windows:** Extract `Godot_v4.8-stable_win64.exe` into an `engine/` folder next to this README, then double-click `Play Summit Line.bat`.
   **Linux/macOS:** With Godot on your PATH, run `./play-summit-line.sh` (or set `GODOT_BIN` to its executable).
3. Or download a ready-made Windows or Linux build from the GitHub Releases page, when one has been published.
4. The launchers import the project before running it. The first launch takes longer; later launches reuse the import cache. You can also open `ski_game/project.godot` in the Godot editor and press F5. For a manual launch from source, run `godot --headless --path ski_game --import` before `godot --path ski_game`.

A gamepad is recommended. The sticks are radially dead-zoned, softened near the centre and lightly smoothed, and keyboard keys ramp in the same way rather than snapping. Gamepad rumble follows edge grip, skids, rail balance, pops, pumps, landings and crashes, and the coil, pop and pump events have audio cues. Landing assist defaults to PRO (no air correction, tight landing tolerance); F4 / D-pad ↑ cycles through NORMAL and EASY as accessibility options.

## Controls

| Gamepad | Keyboard | Action |
|---|---|---|
| Left stick | WASD | Legs and skis: carve, nose/tail press (butter), rail balance |
| Right stick | Arrow keys | Upper body: wind up spins (←/→) and flips (↑/↓) before takeoff; spot in the air |
| LT (hold, release) | Space / Ctrl | Pop (ollie). Hold longer and deeper for more height |
| RT | Shift | Tuck: speed on the ground, faster rotation in the air; hold to absorb and release to pump |
| LB / RB + left stick | Q / E | Grabs (tip, tail, safety, mute, japan, blunt; both = truck driver) |
| Sticks pushed opposite | | Shifty |
| B | X | On snow, tap for a speed check or hold for a hockey stop. On a rail or box, tap to switch up. |
| Y | R | Respawn |
| X | T | Set respawn marker (park) |
| D-pad ← → / ↓ / ↑ | [ ] / Z / F4 | Spawn speed / switch stance / landing assist |
| LB / RB on title | ← → / Tab | Change mode |
| R3 | H | Toggle live hints (saved) |
| | F1 | Input overlay |
| | F2 | Toggle speed blur |
| | F3 | Graphics quality (high / medium / low, saved) |
| | F5 / F6 / F7 | Save replay / watch replay / jump telemetry |
| L3 | C | During replay, switch between chase and a close side view to check grabs, rotation and landing angle |
| | F11 | Fullscreen (saved) |
| Start | Esc | Pause menu: resume, watch / save replay, settings, quit to title, quit game |
| Back | Esc / Backspace on title | Title menu: settings, challenges, stats, quit game |
| X on Race title | J | Switch Classic / Daily race layout |

Menus work with the D-pad or arrow keys, **A / Enter** to select and **B / Esc** to go back. Quitting asks for confirmation; there is no single-key quit. The mouse pointer hides while you ride and comes back in menus.

**Settings** (pause or title menu): graphics quality, fullscreen, UI scale, speed blur, hints, input overlay, jump telemetry, landing assist, race ghost, rumble strength, and master / effects / music volume. Use ← → or the D-pad to change a value; everything is saved.

For a spin, wind up with the right stick or Left/Right, then center it as you release Pop. Wind-up still builds gradually; your release no longer waits for the smoothing to catch up. A grab needs a quarter-second hold to count. Switching to another grab earns a distinct trick; regrabbing the same one adds held time, not another base award.

On results, **F5** saves the run you just finished and **F6** watches the same run. During a run, F5 saves a copy through the last recorded tick without stopping you; F6 ends the run and plays those inputs back. Closing the game window during a normal run saves the current take to the same F6 slot as Quit Game. Exiting a practice or watching a replay does not replace that slot. Watching cannot change your records or next run's setup. Press **F6** again or **Backspace / Back** to leave playback.

With live hints enabled (H / R3), the panel shows rail balance, grab timing, and what went wrong on a rough landing. Runs recorded with older physics still play back with their original handling and scoring.

Start with A or Start on any connected controller. If the active controller disconnects mid-run, the game pauses and cancels a charged pop. Press Start on a replacement controller or Esc on the keyboard to resume. Leaving the game window pauses a live run or countdown and cancels a loaded jump; returning focus does not resume it. During a manual pause, releasing your last held pop control cancels the jump. Keeping it held lets you release deliberately after resuming.

On a rail or box, tap **X / B** once to switch up. A quick press still registers between rendered frames; holding the button does not repeat it. Pop from a rail to hop or wind up a switch-up. Qualifying grabs into, over and out of the slide count as one line when you land; a straight hop no longer earns a switch-up. Rails ring and boxes thrum, and the scrape roughens toward the leaning side as you lose balance.

**Box-to-rail transfer.** Take the long-box side of the middle Park fork (also in Park Jam). Charge Space / LT while sliding; in the gold-marked stretch, hold **D / left stick right** and release Pop. That pushes across to the offset rail; it doesn't pull you onto it. Straight pops and ride-offs still work. After a sketchy touchdown, steer lightly to save your line. The speed and combo penalties still apply.

## Racing your own pace

Choose **Giant Slalom** with Tab or LB / RB. Press **Space / A** to race. The top-left card counts down to the next red or blue gate. With hints on (**H / R3**), the dot shows where your current heading would cross its plane. Keep it between the two posts. An amber dot is outside; it won't steer for you.

Each mark is a gate. On your first run the card shows your time at the last crossing, including penalties and trick credits. Finish to set a reference. On later runs a negative split means you're ahead of that run at the same gate. The reference is **one complete run**, not a collection of fast sections.

At the finish compare four nine-gate sectors. **VS PACE** is the time gained or lost in that sector alone; the last one includes the run to the finish banner. Press **Space / A** to race again. A faster full run replaces the reference on the next attempt. Older best times stay on file even if they have no splits. Watching a replay won't set a record.

## First Line practice

On the Park title screen, press **R** on keyboard or **Y** on gamepad for a short practice run. Follow the teal arrows: **small jump → ride-on box on skier’s right → medium jump**. You can miss a feature and keep going; the results show which ones you landed. For S and M, take off from the ramp and land at or beyond the end of the deck. Hops on the approach or beside the kicker do not earn a stamp; trick scoring is separate. Older First Line replays keep their original judging rules and result cards. H / R3 toggles technique hints without adding steering or balance assist.

Press **R / Y** to retry, **F6 / L3** on the results to watch the attempt, or **F5** to save a separate practice replay. **Backspace / Back** returns to the menu. Practice keeps your regular Park setup, best score, and last full-run replay separate.

## Jump Sessions

From the Park title, press **J / X** to pick a jump. Use the **arrow keys or D-pad left/right** to preview the takeoff and end of the deck on the S, M, L and XL kickers. **Space / A** starts a 32 m run-in; **Esc / B** cancels. No steering or landing correction is added. The preview pulls back in narrow windows so you can see both takeoff and deck end.

To pop from the short practice run-in, charge **after** dropping in, then release at the blue line. Park and First Line give you a longer run-in to the same S jump. If you stay tucked, follow the earlier release cue before the blue line, or ease out of the tuck. The cue is advice; it doesn't change the landing physics.

Each size has three goals: clear the deck with a clean landing, land a recognized grab (hold at least 0.25 s), and land a recognized 180° or larger spin or a flip. You can earn them on separate clean attempts. The result shows your pop timing, airtime, landing errors and a tip when hints are on. Best clean score and goals are saved.

- **R / Y** retries the jump, including after a bail or during replay. **J / X** picks another size.
- **F6 / L3** on the result replays it. **C / L3** switches camera. **F5** saves a separate practice replay.
- **Backspace / Back** returns to the Park menu. Practice never replaces a normal run’s replay, marker or record. In full Park, X still sets a marker.

Run the session checks with `godot --headless --path ski_game --script res://tests/jump_sessions.gd` after import.

## Project layout

```
ski_game/
  scripts/  terrain.gd   analytic height field, park layout, mesh generation
            skier.gd     ski physics, rigid-body air, rails, ragdoll, procedural pose
            main.gd      modes, input, scoring, menus/settings wiring, screenshot harness
            autopilot.gd automation rider used by screenshots and tests
            menu_panel.gd pause, title, settings and info menus
            progress.gd  challenges and lifetime stats
            race_ghost.gd best-run ghost; music.gd generated ambient loop
            tricks.gd    trick naming and points
            course.gd    gates, nets, arches, park features
            forest.gd, ski_trails.gd, chase_camera.gd, hud.gd, sfx.gd
  shaders/  snow, tree, sky, trail, net, flag
```

## Regression checks

Run every suite from the repository root with:

```
sh tools/run-tests.sh                 # all suites
sh tools/run-tests.sh regression menus_settings   # just these
```

The full run smoke-tests the player launcher in Park, starts Race, and then runs the test suites. It uses throwaway user data, so your saves are never touched. Set `GODOT_BIN` to the Godot 4.8 executable if it isn't `godot` on your PATH, and `SUITE_TIMEOUT` (seconds, default 900) for slow machines. GitHub Actions runs the same script on every pull request and push to `main` (`.github/workflows/tests.yml`). Pushing a `v*` tag builds Windows and Linux zips and attaches them to a GitHub Release (`.github/workflows/release.yml`); running that workflow by hand only produces downloadable artifacts.

A single suite can also be run directly after import, for example `engine/Godot_v4.8-stable_win64_console.exe --headless --path ski_game --script res://tests/regression.gd`.

The checks replay the first park jump at 60, 75 and 144 Hz against the same 240 Hz simulation, and verify that a recorded run (including a mid-run respawn event) saved to disk and played back matches the original state exactly. They also cover stick shaping (radial dead zone, response curve, frame-rate-independent smoothing), pop charging, spin-release timing (released near the lip, leaked early, and twisted when held through takeoff), pumping absorbed compressions and landings, graded landings (clean, sketchy stagger/combo break and edge catch), per-ski snow following (lip clearance, local-normal roll and independent ski heights), rail style (entry angle scrub and balance jolt, sideways-entry bail, approach anticipation, pretzel-out and switch-up re-lock), grab contact, kink rails, box and rail impacts, ragdoll ground contact along limbs, skis and poles, graphics presets, animation drivers, and that exactly one terrain detail level is drawn per tile with full detail under the skier.

`race_pacing.gd` checks slanted gates, adjusted sectors, input toggles, full-run replay and retry isolation. Run it with `godot --headless --path ski_game --script res://tests/race_pacing.gd`.

`replay_reliability.gd` checks the F5/F6 workflow for full Park and Race, replay isolation and the mode-loading lock. Use a temporary Godot user-data directory when running it (on Linux, for example, `XDG_DATA_HOME="$(mktemp -d)" godot --headless --path ski_game --script res://tests/replay_reliability.gd`).

`park_respawn.gd` checks that a Park respawn without a marker never lands on, or straight into, the centre-line kink rail or down box, which used to cause an endless bail-and-respawn loop, and sweeps the whole Park and every Race gate for respawns that bail hands-off.

`score_farming.gd` checks repeat-trick decay, the ×10 multiplier cap, that standing-still butters no longer score, and that older replays keep their original scoring. `menus_settings.gd` drives the title, pause, quit-confirm and settings menus by keyboard and controller. `progression.gd` checks challenges, stats, saved Jump Session goals, that replays never count, and replay-copy pruning.

Targeted Godot headless test scripts in `ski_game/tests/`: `speed_check.gd`, `course_wayfinding.gd`, `camera_framing.gd`, `sound_feedback.gd`, and `hud_onboarding.gd`. Run each in the same way as `regression.gd`.

## Credits

The control scheme is inspired by the twin-stick freestyle controls of *Jibbers*. All code, art and sound in this project are original.
