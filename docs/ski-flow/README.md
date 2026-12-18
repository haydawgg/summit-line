# Three skiing improvements

![Matched scripted traces for grab contact, landing recovery and the box transfer](comparison.svg)

## Try it in Park

- **Link a grab.** Use the M Jump Session (`J / X`, select M). Hold a Safety, then move the left stick or press `W` while holding the same grab button to reach for the Tip. The release and reach sweep around the knee; physics and points do not change.
- **Ride out a sketchy landing.** Steer lightly as soon as the skis touch. A portion of your carving control returns first; a sketchy landing still breaks the combo, sheds speed, and briefly locks out more tricks. Sideways crashes still crash.
- **Transfer from the long box.** Choose the long-box side of Park Jam (`K / D-pad Down`) or ski the same fork in normal Park. Charge `Space / LT`; in the gold-marked stretch, hold `D / left stick right` and release. A normal pop without rightward input still goes straight. If you turn or jump too little, you can miss instead of being pulled onto the rail. A successful box → rail counts as one landed line, not two Park Jam credits.

## Matched checks

| Situation | Revision 4 | This branch |
| --- | --- | --- |
| 275 ms Tip immediately after Safety, same M approach | Closest glove-to-contact distance 26.1 cm | 0.2 cm closest; within 3 cm by 192 ms; 5.2 cm minimum joint clearance during the checked handoff |
| Same 12.1° sketchy S touchdown, opposed steering | No response until 317 ms at 60 Hz | First response at 17 ms, then about 3.9° in either direction by 200 ms |
| Same neutral pop off the long box | Straight; 566 points for the Box | Exact same simulated launch, landing, route and score |
| Deliberate right pop in the window | Still straight | Adds 3.10 m/s sideways. The full-height jump caught the rail and the landed line earned 769 points; a short sideways hop missed it and landed on the snow |

The Safety → Tip run kept **559 points and an identical state trajectory**, including takeoff and landing, on both sides with both rigs. The sketchy run kept the same initial impact, speed and reward penalty; the harder, sideways crash was unchanged. Transfer points come from real slide distance, not an extra free trick. New and old rail recordings replayed their respective motion and scores exactly. Revision 4 and earlier keep the old physics and do not draw the optional rail. Existing Race ghosts and splits keep the same save keys.

[Raw matched samples](comparison.json). This evidence uses the real Godot 4.8 game scene and scripted player inputs with fixed simulation ticks. The transfer plot is a top view: an underpowered hop can overlap the rail on the plot while passing below its crown. The graphic is data, not a gameplay screenshot. We did not test a physical gamepad or render matched native screenshots on this worker.

## Reproduce

After importing, run `sh tools/run-tests.sh ski_flow course_models course_wayfinding pose_checks`. To write the same pose/heading/path samples from the normal launcher:

```sh
./play-summit-line.sh --headless --fixed-fps 60 --script res://tests/ski_flow.gd -- \
  --flow-report=/tmp/summit-ski-flow.json
```

The suite gives each run disposable game data. The same fixture selects legacy revision 4 and current physics, then checks input and score parity where nothing should change. Full suite: `sh tools/run-tests.sh`.
