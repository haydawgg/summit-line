# Two small motions at touchdown

A tucked skier used to throw both gloves out at the instant the skis touched the snow. On a switch 180, the helmet could also turn sharply from one shoulder to the other just before contact. These are changes to how the rider is drawn, not to the inputs or the jump.

![Matched, slowed joint traces of a tucked landing; the left glove moves 14.4 cm before and 4.8 cm after on the contact frame.](tucked-landing.gif)

The GIF is a rider-relative **motion diagram** of 15 actual Godot animation frames, not a shaded gameplay capture. The same projection is used for both columns; pauses are added for inspection. Numbers are 3D glove displacements, not distances measured on the picture.

| Measured at 60 Hz, same inputs | Before | After |
| --- | ---: | ---: |
| Regular tucked hop: largest glove movement on the touchdown frame | 14.4 cm | 4.8 cm |
| Switch tucked hop: same measurement | 14.3 cm | 4.4 cm |
| S jump, right switch 180: largest helmet rotation per frame near touchdown | 19.5° | 3.0° |
| S jump, left switch 180: same measurement | 17.3° | 3.0° |

The helmet window runs from 150 ms before contact through 300 ms after. Both S jumps still land clean for 271 points. [See the frame-by-frame spotting trace](switch-spotting.csv). The baseline is main at `ffa9902`; no physics revision, scoring rule, replay format or camera logic was changed.

![Before and after: on a clean switch left 180 the helmet stays over the established shoulder through touchdown.](switch-spotting.webp)

This independent mesh study uses the actual segmented rider geometry and sampled transforms, with a common software light and camera. It is not an in-game screenshot.

## Try it

- **Hands:** Drop into Park. Hold **Shift + Space** for about half a second, then release **Space** but keep holding **Shift** until after you land (pad: hold both triggers, release LT, keep RT down). Repeat without tucking for the control.
- **Helmet:** From the Park title, open **Jump Sessions** with **J / X**, choose **S** and drop in. Use a modest left/right spin off the lip to land switch. Watch which shoulder the skier looks over on the final approach and after the skis meet the snow. **F6 / L3** on the results replays the attempt.

Run the regressions with `tools/run-tests.sh tucked_touchdown switch_spotting` (Godot 4.8). The fixtures drive the real game scene with input events. The test suite covers both stances and render rates from 30 to 240 Hz. These measurements are headless; they do not establish native GPU appearance, framerate, or how a physical controller feels.
