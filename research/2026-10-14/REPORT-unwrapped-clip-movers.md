# Unwrapped clip movers: Petra at the origin in `cs_competition_21`

Traced 2026-10-14; the question came from REPORT-walk-forward-chore "Open" item 2. Disassembly: `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm`, read with `research/2026-10-10/sp3e2/dis.py`. Data: the ep101 slice. Off-repo outputs: `/Volumes/external/mcsm-data/research/2026-10-14/petra-origin/`.

## Verdict

**The exe does the same thing as our engine, so nothing needs fixing.**
- `skM1_minecraftGM_walk.anm` (resource 83, priority 52) is an in-place walk cycle: its mover goes from 0 to (0, 0, 1.3077) over 0.8 s, and the resource has no kind-7 T.
- The exe adds it unwrapped, as an absolute transform in the parent's space; Petra is unattached, so that is scene space.
- Her blocking is keyed off exactly between the camera cuts at 6.3829 and 8.9923; in that shot the walk decides her Mover and she stands at the origin.
- The shot's camera faces away from both the origin and her route.

This is the rule REPORT-blocking-movers 1.8 already gives, and our engine implements it. `mcsm_chore/test/unwrapped_mover_data_test.dart` pins it.

## The exe, re-read

- **Wrap only with T** [EXE 0x7e07b2..0x7e07e6]. The value is wrapped only if its name is absoluteNode, info+0x14 (the kind-7 T, found at 0x6ed5a6) is non-null, and the attachment flag is clear. Otherwise 0x7e088b sends the raw value to the per-agent mixer (0x7e0913..0x7e094a).
- **No relative conversion from the clip.** The controller's relative bit 0x10000000 comes only from resource mFlags & 0x20000 [EXE 0x6ed366..0x6ed379]; the relativeNode rename at 0x7e08ea tests the same resource bit. Animation meta-op 3 [EXE 0x569ab0] forwards kind 4 unchanged unless resource mFlags & 1.
- **The group include doesn't drop it.** Non-skeletal values under a non-empty include take the 0x7e04f6 path: keep = byte 0xdd13f8 (0x4036c0; "Chore Agent Group Filter Includes Nonskeleton", true in S1), or chore agent mFlags & 2. When kept, the mask is the all-ones array 0xe0e560 [EXE 0x7dfb29..0x7dfb4a, 0x7dffb2..0x7e0001, 0x7e04f6..0x7e052d].
- **Mixer and Mover:** as traced in REPORT-transform-values §3–4.

## Data (the file's own times; the master cut plays about 2.1 s earlier) [LOCAL]

| res | what | priority | mover |
|---|---|---|---|
| 27 | blocking (flags 0x10) | 100000 | contribution 1 → 0 at 6.3828 → 1 at 10.7743; keys (−4.38, 0, 9.07) at 3.605 → (−5.31, 0, 1.87) at 6.3828 |
| 83 | walk.anm | 52 | Time loops every 0.8 s from 3.605 to 9.205; contribution 1 from 3.6058 to 9.6975; no T; include AG_BodyLower/AG_Root |
| 64 | idle chore | 50 | no mover |
| 54 | walkStopTurnLeft90 | 35 | T; contribution 1 from 7.466 |
| 67 | toWalkStopLeft45.chore | 800 | identity T; contribution 1 from 8.9924; nested clip in scene space, starting at (−7.234, 0, −1.849) |

`cam_cutsceneChore` (resource 23) cuts at 6.3829 and 8.9923. Its key in between is (−7.754, 1.000, −3.559), q (−0.032, −0.851, −0.053, 0.521). In view space (+Z forward):

| point | view z |
|---|---|
| Petra at the origin | −8.8 |
| cut-in mark | −4.6 |
| cut-out mark | −1.2 |
| Aiden | +4.0 |
| Gill | +5.6 |
| Maya | +5.4 |
| Lukas | +10.2 |

Supporting the absolute reading: resource 66's nested clip(0) equals blocking key 8.8062 to within 1 mm, and its T ∘ clip(0) equals blocking key 18.3576 exactly.

## Census

`unwrapped-movers/unwrapped_census.py` (blocksim rule, 10 fps, Ep101 cutscene chores):
- 2,822 unwrapped-decisive frames; 340 with the agent on screen, 128 of those near the origin.
- Petra accounts for 26 frames, none on screen.
- The on-screen rest: rollercoaster and cart chores (attached riders, where a near-origin local position is correct), and townFairDestroyed runners with blocking keyed off (Gabriel's run.anm in winningStatue and escapeToFreeRun). Walk paths and attachments aren't simulated there; footage would be needed.

## Changes

The slicedata pin test only; no engine change. Petra headless (golden route `runs/20261014-115639/dumps/3`): ≤ 914.96 s (−4.381, 0, 9.067); 916.05 s (−5.053, 0, 3.871); 916.34–918.81 s (0, 0, 0.11…1.05); 919.08 s (−7.305, 0, −2.204); 920.50 s (−7.701, 0, −3.741).
