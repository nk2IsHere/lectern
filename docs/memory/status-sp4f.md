---
name: status-sp4f
description: SP4f done — the treehouse montage plays with input (struggles, chore scrubbers, collectathons, QTEs) to the slice's end at SceneOpen(adv_forestStage); autopilot for QTEs/struggles (fast-forward, panel toggle, --autopilot); prompts in the overlay
type: project
---

As of 2026-10-13 (branch `sp4`). Research: `research/2026-10-13/REPORT-sp4f-montage.md`. Facts: `docs/formats/engine-api.md` "Struggles, QTEs and the end of a slice".

- **Slice:**
  - `ui_struggle.scene` and `ui_action.scene` were added to `--add-scenes`.
  - Lua-built families (`luaFamilyFiles`) bring in every QTE prompt chore and key mesh: keyboard, facebutton, timed and touch.
  - The command is in `converted/s1/slices/RESLICE_COMMAND.txt`.
- **Engine:**
  - new bindings: `ChoreGetPropertyKeysAsStrings`, `SceneRestoreAllAgents`;
  - `ControllerSetTimePercent` in f32;
  - `AgentGetChildren` lists skeletal agents' own bone nodes (INFERRED), which fixed the QTE prompt UI;
  - the slice ends at the first `SceneOpen` of a missing scene (`sliceEnded`).
- **Autopilot** (mcsm_game): reads S1's own struggle and QTE state. It mashes Q, presses E for the finishing move, and presses each prompt's key (W/A/S/D, or Q/E with alt keys) after a 0.3 s reaction; it clicks agent prompts.
  - It runs in fast-forward, from the panel toggle, and with `--autopilot=on`.
- **Overlay:** prompts are drawn as key caps; the mash fill comes from the `ui_struggle_mashProgressFill*` controller; the finishing move is shown in amber; an end-of-slice card at the end.
- **Accepted** (headless, `montage_data_test`):
  - struggles end early, with collectathon 1 done in 2.2 s;
  - the push-ups, alternating push-ups and sit-ups succeed;
  - `cs_punchIt` plays via E;
  - the marker QTE jumps;
  - the slice ends at 433 s, against 620 s with no input;
  - prompts Q, E, ↓ and ↑ are seen.
- **Open:**
  - timed-button QTEs and agent-prompt QTEs are untested: none occur in the treehouse, so they wait for ForestStage and combat;
  - prompt art is a placeholder (SP5);
  - bool/float `ToString` text from the exe is unverified.

**Why:** finishes the slice scope of decision-sp4 (opening to ForestStage).

**How to apply:** the next scenes (ForestStage, combat) reuse the autopilot and prompts. Check the other QTE kinds there first.

Related: [[decision-sp4]], [[status-sp4e]], [[status-debug-tools]].
