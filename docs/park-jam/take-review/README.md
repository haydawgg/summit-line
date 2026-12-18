# Keep the winning line

On the original final card, **Run 1 won with 1,200**, but the only run that F5 saved or L3 replayed was **Run 3, worth 659**. Looking at the list of previous scores did not let you get back to the earlier skiing.

**Try it:** K / D-pad Down on the Park title. Finish a few takes. The card starts on your latest run; a **BEST** tag marks the series winner and an outline marks the currently selected run. Use **← / → or D-pad Left / Right** to choose any finished take. The three feature scores, box/rail choice, and the best line that existed *before that attempt* follow the selection.

- **F6 / L3:** watch the selected line. Letting it finish returns to that take's scorecard. **F6 / gamepad X** while watching a local take returns early without using a try.
- **F5 / gamepad X on a scorecard:** save the selected input recording to disk. The same selection applies to Save and Watch in the pause menu.
- **R / Y:** start the next run or a fresh Jam. Save takes you want to keep before a fresh Jam or leaving for the title. Watching a saved file never inserts a take into the series.

## Native before and after

[Watch the 15-second comparison](take-review.mp4) · [original render and full-size frames](https://github.com/haydawgg/summit-line/actions/runs/50253020426)

| Same input on the final card: D-pad Right, then L3 | |
|---|---|
| **Before:** Run 3 stays selected; its fork is a miss. | **After:** Run 1 is selected; its box earned 560 and the total is 1,200. |
| ![Original scorecard stays on Run 3 after D-pad Right](before-selection.jpg) | ![Winning Run 1 selected, with Watch run 1 and Save run 1](after-selection.jpg) |

Both builds skied the same three lines via synthetic inputs through the actual game from the Park title. No score, camera position or artwork was injected. Each half of the clip shows the final card, pressing Right, then L3. Replay footage cuts ahead to the fork and the result; it is **not** 15 seconds of continuous skiing. The one opening banner per half is editorial. The published clip is a smaller re-encode of the original viewport capture. In the after footage the selected tile, score breakdown, Watch/Save labels, replay number and returned result agree. The two controls remain separate: you can watch the middle take without changing who won.

## What was checked

| Real simulated line | Score | Fork | Duration |
| --- | ---: | --- | ---: |
| Run 1 | 1,200 | Long box, 560 | 18.05 s |
| Run 2 | 1,178 | Down rail, 536 | 17.84 s |
| Run 3 | 659 | Miss, 0 | 17.20 s |

The gamepad-X save of Run 1 reopened with identical header, recorded inputs, event stream and length. The middle take kept its box reference from Run 1 rather than borrowing Run 3's card. Keyboard and simulated gamepad select/watch/return worked, including stopping playback early. The live series stayed at three attempts and the on-disk player profile remained byte-identical. Opening an independent replay with the same run number did not select a local take.

Normal Park (23,973 ticks, 709 points) and normal Race (28,398 ticks, 36 gates) matched the [original full-run fingerprints](../README.md#stock-runs). There are no skier, terrain, physics, scoring-value or replay-format changes.

**Reproduce:** `sh tools/run-tests.sh park_jam replay_reliability` for the focused checks, or `sh tools/run-tests.sh` for both launch paths and the full suite. For the footage, use the **series comparison** option of the *Park Jam gameplay capture* workflow, or run `bash tools/park-jam-review/capture_takes.sh BASE/ski_game CANDIDATE/ski_game FRESH_OUTPUT` with Godot 4.8, FFmpeg, and a graphical display. Use commit `05cebae` as BASE. The run asserts that the old and new UI select different expected recordings.

Hardware controllers, rumble, target-GPU frame time, native Windows and uncoached players were not tested. The native video used Linux with software Vulkan.
