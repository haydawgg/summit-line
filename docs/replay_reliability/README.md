# Replay and source-launch evidence

The two clips use Godot 4.8 and a software-rendered 960×540 game on each side, with the same scripted input and isolated profiles. Before is main at `d3f6f8c`. Time overlays and saved-file labels are annotations; the title, countdown, results, and replay notices are game footage.

| Comparison | What to look for |
|---|---|
| [F5 from the same completed Race](f5-copy.mp4) | At **0:01**, F5 is pressed on the same 1:55.61 slalom result. Before, the written file reopens as the earlier **513-tick Park run**, and the toast is behind the result. After, the result stays fully visible, **REPLAY SAVED · RACE** appears above it, and the written file reopens as the exact **27,267-tick Race**. The files were reopened with Godot's replay reader, not inferred from their names. |
| [Pause → watch → exit → start](pause-replay.mp4) | **0:00.42** pauses both. At **0:01.58**, F6 leaves the old playback frozen; the fixed playback runs. At **0:02.92**, F6 leaves **PAUSED** over the old title, while the fixed build returns to a clear title. At **0:04.08** Enter starts another attempt; by **0:04.92** only the fixed build shows the countdown. |
| [First launch from a fresh source archive](clean-source-title.webp) | The baseline bare Godot command exited 0 but logged 120 script parse errors and never built a world. The new Linux launcher imported and checked the project from a path with spaces, built the Park world, and reached the title on both a clean and a warm launch. The image is the clean run. |

The headless reliability test also compares both completed runs with their playback results, checks that playback leaves the profile byte-for-byte unchanged, verifies two same-second F5 saves do not overwrite one another, and checks both orders of the overlapping Tab/F6 inputs. First Line, Jump Sessions, and legacy replay checks remain part of the regression run.

The videos are silent. No physical controller, native Windows batch launch, or target-GPU performance was tested.
