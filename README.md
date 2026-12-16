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
- **Visuals.** Custom snow shader (corduroy, sparkle, rock strata), a procedural forest of about 22k trees, a cloud sky, ski tracks, snow spray and atmospheric haze.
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

## Credits

The control scheme is inspired by the twin-stick freestyle controls of *Jibbers*. All code, art and sound in this project are original.
