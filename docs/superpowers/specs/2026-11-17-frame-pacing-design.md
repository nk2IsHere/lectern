# Frame pacing

## Goal

An even frame graph in scenes the machine cannot draw at the display's rate (owner, 2026-11-17, Ep201 at a 3600 × 2074 window on the M2 Pro: "frame graph is all around").
Pacing changes when the game steps, never what a step computes; a route replays as recorded.

## Where it stood (run 20261117-092555, 120 Hz)

- The caves hold the display's rate: tick gaps 8.4 ms at the median, 1–7 % of them over 12 ms, 80–85 % of ticks with a new picture.
- The outskirts and Rival Town's crowd do not. In the crowd shots (416–432 s, 438–458 s: 1,700–2,160 draws and ~435 dispatches a frame) every stage is near or over the display's 8.3 ms: the sim's tick 7.0–7.5 ms, the plan's build 6–7, the record on the UI isolate 6–7.3, the frame's own GPU time 13–15 (replayed alone at 2828 × 2074: 10 ms, the main pass 3.3, HBAO 2.1, the depth reduction 1.1, the cascade and local light blurs 1.5, their atlas mips 1.0).
  The tick waits for the sim while the UI isolate records the plan before, so a tick takes one display frame or two as they fall: steps of 8.3 and 16.7 ms mixed about half and half, ~79 pictures a second, each step's length the wall clock's with the tick's own start delay in it.

## Design

**The pace.** The game steps on every n-th display frame (n = 1 to 4; `FramePace`, `apps/mcsm_player/lib/src/app/frame_pace.dart`).
A display without variable refresh shows a picture for whole frames, so a rate between two of those is a mix of both; the pace holds the faster one that the scene keeps evenly.

**Steps in display frames.** A tick starts some milliseconds after its display frame, later when the UI isolate was busy, and Flutter's frame timestamps lag real time on slow frames (the reason the tick reads a wall clock).
The pace keeps a grid of frame starts on that clock which follows the earliest ticks (a tick earlier than the grid moves it; otherwise the grid moves 20 µs a step toward the tick, so a display slower than its nominal interval does not leave it behind).
A tick belongs to the frame it started in (up to 0.9 of an interval late); it steps when n frames have passed since the last step, and the step is as long as those frames, so steps add up to the clock's time and are even where the pictures are.
At n = 1 the same holds: a step is 8.33 ms, or 16.67 after a missed frame.

**Deciding.** Once a second, from that second's steps (loads, held frames and pauses apart):
- down a pace when over a quarter of the steps came a frame late or under 72 % of them got a picture, two seconds running (at once when over half were late or under 55 % got one);
- up a pace when, for nine steps in ten, the sim's tick and the UI isolate's work each fit 0.95 of the faster interval, the build and the frame's own GPU time 1.25 of it (they bound the pictures, and four pictures in five still read as the faster rate: the caves), and the sim, the build and the UI's work together 1.8 of it (the plan is recorded while the next tick waits for the sim, so that tick is late unless the three fit two intervals), two seconds running;
- a faster pace that did not hold for 30 s doubles the wait before the next try (to 32 s).

**Pictures.** At a pace above 1 a finished picture is painted on the first display frame after it, whichever tick that is.
The idle-point collection's budget is the paced interval.

**Options.** `--pace=auto` (the default), `display` (every display frame, the step the wall clock's gap: the behaviour before), `2`–`4` (fixed).
A route's replay steps its recorded frames one a tick and is paced only by a given number.

## Checks

- `apps/mcsm_player/test/app/frame_pace_test.dart`: the decisions, the grid under late ticks.
- A live run of the crowd shots (the route cut at 417 s, then played on by the game alone, `--autopilot=on`, release): unpaced 56 % one-frame and 41 % two-frame steps, 79 pictures a second; paced 91 % of the steps 16.67 ms, 60 pictures a second, 97–99 % of the steps with their picture.
- Captures and route replays unchanged (pacing is off in both).

## Later

The crowd shots at the display's rate need every stage under 8.3 ms: the sim's movers and chores, the build and record of ~2,100 draws, and about a third less GPU work ([perf](../../areas/perf.md)).
