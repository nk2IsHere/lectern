---
name: status-sp3f
description: SP3f (integration) done — D1 plays as the shipped game (master cuts, exe projection + 16:9, ui_overlay fade, attachments/re-parenting, prop clips, targeted-blocking root motion, base layers, isolate audio fill); accepted against footage (20/22 frames s = 1.000 ± 0.005) and the event log (≤ 3 frames)
type: project
---

As of 2026-10-11, merged to `main` (fast-forward of `sp3-runtime`, 141 commits; the branch is deleted). SP3 is complete:
- **Engine rules added (mcsm_chore):** `Chore::Play` plays the master cut (`ChoreData.masterCut`); Color properties; `ChoreAgent::Attachment` → `AttachmentEvent` → `Scene: Location Info`; skeleton-less prop clips (`animations/_props/`); targeted blocking (non-additive clip movers = T ∘ clip, names gate vs parent symbol); `VoiceLine.voice` (mhVoiceData).
- **Runtime:** `startBaseLayers()` (idle/face/eyes at −1000); `D1Pick` / `--choice=<i>@<t>`.
- **Player:** vertical FoV·π/240, forced 16:9 with bars; `SceneBinding` re-parents on Location Info and applies render scale; the `ui_overlay` fade quad.
- **Audio out:** `FillLoop` in the render isolate via `SoLoudIsolate`.
- **Slice:** converter `3f-r2` (ui_overlay.scene agents, prop clips); `glbDocument` re-keys GLB documents (flutter_scene seeds ids from the buffer only).
- **Acceptance:** `reports/3f/accept` (pairs + register.tsv), footage `reference/footage/ep101-gamezard-0-10m.mp4` (footage t = 253.59 + runtime t; master t0 253.62); `research/2026-10-11/sp3f/accept.py`.
- **Report:** `docs/reports/2026-10-11-sp3f-integration.md`.

**Why:** SP3's goal (D1 faithful in real time) is reached. Next on the roadmap is SP4 (the flow executor over the custom scene/choice format), driving the same runtime API the D1 driver uses.

**How to apply:**
- Open: mid-run audio underruns from first-use decodes (needs a decode isolate), look-at targets, base-layer frame cost (p95 25 ms), glow/outline/normal maps, SP5 UI.
- Use the footage pipeline (`footsync.py`, `fov_register.py`, `accept.py`) for future acceptance.

Related: [[status-sp3e]], [[status-sp3d]], [[decision-sp3-runtime]].
