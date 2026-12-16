# Summit Line

A physics-driven alpine ski game made in **Godot 4.8**: a giant-slalom race and a freestyle terrain park on a procedurally generated mountain. Everything is built in code; there are no external art or audio assets.

![Title](docs/title.png)
![Backflip in the park](docs/backflip.png)
![Bail](docs/bail.png)

## Features

- **Twin-stick body control.** No trick buttons: the left stick drives your legs and skis, the right stick winds up your upper body. Tricks come out of motion and timing.
- **Rigid-body flight.** Angular momentum is set at takeoff and conserved in the air. Tucking speeds rotation up; opening up (spotting) slows it down. Landings are judged on body tilt and ski alignment, and switch landings count.
- **Freestyle park.** S/M/L/XL kickers with real table, knuckle and landing geometry, plus boxes, rails and a kink rail with balance. Tricks are recognized from the motion: spins, flips, corks, rodeos and mistys, grabs, shiftys, slides and butters, with combo scoring.
- **Giant slalom.** 36 gates, 4 jumps, gate penalties and trick time bonuses.
- **Ragdoll crashes.** A mass-weighted position-based ragdoll with joint limits, snow friction, poles hanging from their straps, and skis that release on big crashes.
- **Visuals.** Warped-ridge mountains with layered rock, snow held in gullies and on ledges, and drifting cloud shadows; a groomed piste with corduroy and sparkle; about 22k snow-laden conifers with four detail levels; diamond dust in the air; a cloud sky, ski tracks, snow spray, blue aerial haze and a split-tone grade. Terrain and forest use distance-based detail levels, and F3 switches graphics presets.
- **Replays and jump telemetry.** Runs are recorded deterministically (inputs and events) and replay exactly; F5 saves a copy, F6 watches it back. F7 shows a jump's pop timing against the lip, takeoff rates and how close the landing came to each crash limit.
- **Synthesized audio.** Wind, ski-on-snow, impacts and UI sounds.

## Running it

1. Download **Godot 4.8** (standard build) from <https://godotengine.org/download>. On Windows, extract `Godot_v4.8-stable_win64.exe` into an `engine/` folder next to this README.
2. Double-click `Play Summit Line.bat`, or run:
   ```
   engine/Godot_v4.8-stable_win64.exe --path ski_game
   ```
   On any platform you can also open `ski_game/project.godot` in the Godot editor and press F5.

A gamepad is recommended.

## Controls

| Gamepad | Keyboard | Action |
|---|---|---|
| Left stick | WASD | Legs and skis: carve, nose/tail press (butter), rail balance |
| Right stick | Arrow keys | Upper body: wind up spins (←/→) and flips (↑/↓) before takeoff; spot in the air |
| LT (hold, release) | Space / Ctrl | Pop (ollie). Hold longer and deeper for more height |
| RT | Shift | Tuck: speed on the ground, faster rotation in the air |
| LB / RB + left stick | Q / E | Grabs (tip, tail, safety, mute, japan, blunt; both = truck driver) |
| Sticks pushed opposite | | Shifty |
| B | X | Hockey stop |
| Y | R | Respawn |
| X | T | Set respawn marker (park) |
| D-pad ← → / ↓ / ↑ | [ ] / Z / F4 | Spawn speed / switch stance / landing assist |
| LB / RB on title | ← → / Tab | Change mode |
| | F1 | Input overlay |
| | F2 | Toggle speed blur |
| | F3 | Graphics quality (high / medium / low, saved) |
| | F5 / F6 / F7 | Save replay / watch replay / jump telemetry |
| | F11 | Fullscreen |

## Project layout

```
ski_game/
  scripts/  terrain.gd   analytic height field, park layout, mesh generation
            skier.gd     ski physics, rigid-body air, rails, ragdoll, procedural pose
            main.gd      modes, input, scoring, autopilot/screenshot test harness
            tricks.gd    trick naming and points
            course.gd    gates, nets, arches, park features
            forest.gd, ski_trails.gd, chase_camera.gd, hud.gd, sfx.gd
  shaders/  snow, tree, sky, trail, net, flag
```

## Regression checks

After importing the project in Godot 4.8, run the headless checks from the repository root.

```
engine/Godot_v4.8-stable_win64_console.exe --headless --path ski_game --script res://tests/regression.gd
```

The checks replay the first park jump at 60, 75 and 144 Hz against the same 240 Hz simulation, and verify that a recorded run (including a mid-run respawn event) saved to disk and played back matches the original state exactly. They also cover pop charging, grab contact, kink rails, box and rail impacts, ragdoll ground contact along limbs, skis and poles, graphics presets, animation drivers, and that exactly one terrain detail level is drawn per tile with full detail under the skier.

## Credits

The control scheme is inspired by the twin-stick freestyle controls of *Jibbers*. All code, art and sound in this project are original.
