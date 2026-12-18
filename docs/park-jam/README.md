# Park Jam playtest

**Try it:** press **K / D-pad Down** on the Park title. Choose the long box on skier's left or the down rail on skier's right. R/Y ends the current run, advances from a scorecard, or returns from replay. The score is for one real attempt; unlanded slots stay zero.

**Reviewing a whole series:** [Selecting, watching and saving any of the three takes, with a matched before/after clip](take-review/README.md).

## Original mode preview

[**Watch the continuous gameplay clip**](gameplay.mp4) (22.05 s, 960×540, 20 fps, silent). This is a captured Godot viewport, not a mockup. The clip starts on the Park title and follows one long-box attempt through its scorecard. It is compressed for the PR; [the original render run is here](https://github.com/haydawgg/summit-line/actions/runs/50242851673).

![Approaching the long box, with the alternate down rail visible and the fork cue above the skier](approach.jpg)

![Second scorecard comparing the down rail with the previous best box, with the run-one series best retained](forks.jpg)

**Playback review.** At the fork both choices are visible in the same chase frame: the dark cue sits above the skier and the long-box sign, rather than covering either landing. After the run the three scoring rows, previous best and next-attempt control fit without scrolling. The second scorecard labels the prior 560 as **BOX** beside the new **536** on the down rail. The smaller footer is secondary to the R/Y prompt.

The film is from `d401cd1`; [the two-route comparison](https://github.com/haydawgg/summit-line/actions/runs/50244630002) is from `2330547`, after the replay-retry and prior-route labeling checks. Both use native Forward+ and software Vulkan (llvmpipe), not target-hardware timing. A first version of the comparison harness changed the profile after graphics initialization; the corrected run no longer produces shader-cache errors. Godot still logged a cleanup warning as the capture process exited; these captures are not a memory-leak test.

## What the gameplay checks drove

Godot 4.8 at the stock 240 Hz simulation rate, using the same title, input sampler and downhill physics shipped in the game. Times exclude reading the scorecards. Synthetic inputs, not a novice or physical gamepad trial.

| Attempt | M | Middle | L | Total | Time |
| --- | ---: | ---: | ---: | ---: | ---: |
| Long box | 312 | 560 | 328 | **1,200** | 18.05 s |
| Down rail | 312 | 536 | 330 | **1,178** | 17.84 s |
| Miss the fork | 312 | 0 | 347 | **659** | 17.20 s |

The three rides took **53.09 s** of skiing. **1,200**, not a sum of the highest three slots, was the winner. The stronger L on later attempts did not overwrite the L from the 1,200-point line. An already-completed fork, an alternate rail reached a second time and any trick after a sealed scorecard could not add credit.

The disk round-trip kept the first take's final tick and points. Watching it with a lower existing Jam best left both that best and the profile bytes unchanged. Reset and bail each consumed one attempt. Returning to Park restored the original replay, marker, speed and switch setup. The new mode is not offered on the Race title.

## Stock runs

Full Park and Race input streams, recorded events, final skier transform/velocity, score, clock, splits and gate state were serialized and hashed at the finish on base and candidate. They matched: Park (23,973 ticks, 709 points) `7da0c230d666452cf98c1cf19fba0e7fb712b13992eb664509cbf356a601f6d9`; Race (28,398 ticks, 36 gates passed) `5a883bb6eb0ff9f1df2ca33f4c3a606a1817e771a5a03a624923b1fd00d69495`.

`sh tools/run-tests.sh` runs the full suite, including normal Park/Race launches. `sh tools/run-tests.sh park_jam replay_reliability` runs just the focused suites. On a graphical desktop, `bash tools/park-jam-review/capture.sh /tmp/new-jam-video` records the real viewport without touching a player profile.

Hardware controller/rumble, target-GPU frame time, native Windows, and uncoached player findability were not verified.
