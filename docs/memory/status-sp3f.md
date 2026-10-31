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

**The time() seed (2026-10-31, fix-seed2):** the D1 capture (`--capture` without `--route`) used to seed `time()` with `--seed`'s default 0, which put Project.lua's `RandomSeed(0)` into the engine RNG's all-zero state: every random idle started at time 0 with speed 0.85 (lua-runtime.md "The all-zero state"). It now seeds `fixedTimeSeed` (1793318400). Old vs new D1 (no pick): events and audio.wav byte-identical, frames 1–8.5 s identical, from 10 s the characters' random idles differ (Jesse's lean and arms at 13–19 s, Jesse and Olivia later; up to ~40 % of the pixels where a character fills the frame); camera, shots and timing unchanged. Footage can't pick a side: the exe draws idle phases from its never-seeded second generator, the port from the Lua one by design (lua-runtime.md). Footage registration (`accept.py`, offset 253.59, footage pick = a click on `ui_dialog_mouse2` at choices + 6.5167 s, choice at 24.65 s as 3g's 24.6) on main and on fix-seed2: the same s at all 22 frames, NCC within 0.004. On main both give 17/22 at s = 1.000 ± 0.005 (1.0 s 0.984 at NCC 0.22 in the fade, 2.5 s 0.9905, 7.0/8.5 s 0.980/0.957 in the canopy, 33 s 0.993), against 3g's 20/22: that drift came before fix-seed2 and is open. Captures, pairs and side-by-sides (footage | main | fix-seed2 | difference): `data/work/seed2/` (`sbs/`, `accept2-*`).

Related: [[status-sp3e]], [[status-sp3d]], [[decision-sp3-runtime]].
