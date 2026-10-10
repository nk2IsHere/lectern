---
name: status-sp3b
description: SP3b (chore engine) is done — packages/mcsm_chore plays slice chores as GameApp.exe does (per-agent instancing, nested chores, SetTime, mixers, groups, events); cs_treeHouse_1 checks pass
type: project
---

As of 2026-10-10 on branch `sp3-runtime`, `packages/mcsm_chore` (pure Dart, `vector_math` only) is the chore runtime:
- **API:** `ChoreEngine(SliceIndex(slicePath))`. `play(chore, priority:, remap:)` returns a `Controller`. Then `advance(dt)`, then `evaluate()`, which returns `Map<agent, AgentState{pose by joint name, properties by name, mover}>`. Voice/sound events arrive on `events` (`ResourceStarted`/`ResourceEnded`).
- **Rules:** instancing follows the exe (`research/2026-10-10/sp3/REPORT-chore-nesting.md`):
  - per chore agent; unlisted embedded chores never play;
  - nested chores are per (agent, resource) on the resource controller, with remap/`default` selection;
  - `SetTime` clamps over the length and wraps under 0;
  - empty curves are 0;
  - time-synced resources are unclamped;
  - voice lines run at priority 10000;
  - strings/bools mix by the exe's ≥ 0.5 group rule;
  - properties under group includes are kept (shipped pref).
- **Treehouse checks pass:** line 367345665 starts at 6.03 s; Olivia's mouth follows her lip sync; the camera cuts to `cam_olivia_OTS` at 8.27 s; Reuben is hidden at 9.06 s. A frame costs about 1.4 ms.
- **Report:** `docs/reports/2026-10-10-sp3b-chore-engine.md`. Rules summary: `docs/formats/narrative.md` "Runtime semantics".

**Why:** 3c (player) binds `AgentState`s to flutter_scene, and 3d maps the events to audio. Neither re-implements chore rules.

**How to apply:**
- Consumers read `AgentState`s and events only.
- Agents driven once stay in `evaluate()` (at rest when released), so the binding resets them.
- Open: the double contribution in nested mixers, mirroring, clip movers, look-at, and style idles.

Related: [[status-sp3a]], [[decision-sp3-runtime]].
