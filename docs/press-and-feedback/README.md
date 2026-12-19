# Press pops and clearer feedback

## Feel the takeoff instead of seeing a pose cut

From the Park title, drop in and lower the default speed once during the countdown with **[ / D-pad Left** (6 m/s starting speed). As the run starts, hold **W** for a nose press or **S** for a tail press on snow, then charge and release **Space**. Alternate releasing the press with Pop and continuing to hold it. On gamepad, use the left stick fore/aft and **LT**. Watch the arms, then check the side camera with **F6**, **C**. A normal pop with no press should look the same.

The bend and balance now flow into the airborne pose, instead of snapping out at liftoff and snapping back at contact after you've already released the press. This is presentation only: no launch, rotation, landing, scoring, or controller rules changed.

![Measured before/after hand motion on the liftoff and touchdown frames](press-joins.svg)

The graph records the larger of the two wrist steps on the exact frame each phase joins, excluding the skier's travel. This is measured motion, not a gameplay screenshot. [Values at 60 and 240 Hz](press-joins.csv).

## Run the same race the timing card describes

**Tab → J** selects Daily in Giant Slalom. Run against an existing Daily best, switch layouts, or watch a recording from the other layout: before the first gate, the card should show the reference belonging to the current course. On the 38-gate test layout the live ruler and results agree on **1–9, 10–19, 20–28 and 29–38 + finish**. Classic is still divided into nine-gate sectors.

## Put display settings where they're usable

**Esc → Settings**. At the largest interface size, scroll just the rows with the mouse or navigate with the arrows/D-pad; the title and Back button stay visible. Resizing to a taller viewport makes more rows visible without reducing text size.

**F1** (Input overlay) and **F7** (Jump telemetry) remember your choice after relaunch. While watching a replay, F1, F2, F3, F7 and H / R3 are temporary so you can compare views without changing your next run. Fullscreen is still a device setting. To keep a change, pause and make it through **Settings**. Watching only, or changing a display option, cannot replace a replay or race/park record.

The A/B checks use the real Godot game scene with scripted player inputs, in disposable profiles. Geometry and input behavior were checked headlessly; this isn't a native GPU/physical controller capture.
