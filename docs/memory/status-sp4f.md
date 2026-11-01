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
- **Autopilot** (mcsm_game): reads S1's own struggle and QTE state. It mashes Q, presses E for the finishing move, and presses each prompt's key (W/A/S/D, or Q/E with alt keys) after a 0.1 s reaction (0.3 s until fix-ep108b, 2026-11-02: Ep108 `amb_finishMevia` shows its prompt for 0.08–0.27 s), at once when the same prompt shows again within a second; it clicks agent prompts. It keeps the input gate open while it runs (the window may be in the background: run 20261101-195923 dump 4 lost its presses to a closed gate). QuickTimeEvent.lua's ThrottleInput ignores every key for 0.6 s after a success (`mInputTime = GetTotalTime() + 0.5`, then 0.1 s), so a prompt shown again inside that time can't be won by anyone: the autopilot wins `amb_finishMevia`'s windows 1, 4 and 6 and the game fails 2, 3 and 5, which the story ignores.
  - It runs in fast-forward, from the panel toggle, and with `--autopilot=on`.
- **Overlay:** prompts are drawn as key caps; the mash fill comes from the `ui_struggle_mashProgressFill*` controller; the finishing move is shown in amber; an end-of-slice card at the end.
- **Accepted** (headless, `montage_data_test`):
  - struggles end early, with collectathon 1 done in 2.2 s;
  - the push-ups, alternating push-ups and sit-ups succeed;
  - `cs_punchIt` plays via E;
  - the marker QTE jumps;
  - the slice ends at 433 s, against 620 s with no input;
  - prompts Q, E, ↓ and ↑ are seen.
- **Play-test fixes** (2026-10-13, `research/2026-10-13/REPORT-montage-bugs.md`; checked in capture `captures/montage2`):
  - master cuts that name a sibling cut by CRC now resolve (`ChoreData.cutNamed`): the sheep shearing animates, and punchIt_2's camera moves on;
  - skinned nodes are never frustum-culled (flutter_scene bounded them by the bind pose): the squid's legs, lying Jesse's head, Reuben intact;
  - the WalkAnimator's Idle/Idle Face/Eyes key callbacks: the push-ups pose Jesse;
  - persistent chore values compare against the destination set (0x95ed30): the flint and steel stays hidden;
  - D3D Mesh swaps (`telltale.altMesh`): in-world QTE icons show keyboard keys;
  - per-texture Move/Scale U/V (`uv_xform`) and no particle live cap: the block crack steps and chunks fly. The overlay still reads too faint; its blend for mAlphaMode 1 / mFlags 0x1C0 is being traced;
  - stone mining playing gravel is S1's own data (pinned in `bridge_data_test`).
- **Open:**
  - the pig search is `adv_wilderness` (`research/2026-10-13/REPORT-sp4g-pigsearch.md`). It has combat, Sequence nodes, death/LoadGame, a QTE with a failure dialog and a losable struggle. Timed presses are Ep102-only; agent prompts are in TownFair/WildernessTile;
  - prompt art is a placeholder (SP5);
  - bool/float `ToString` text from the exe is unverified.

**Why:** finishes the slice scope of decision-sp4 (opening to ForestStage).

**How to apply:** the next scenes (ForestStage, combat) reuse the autopilot and prompts. Check the other QTE kinds there first.

Related: [[decision-sp4]], [[status-sp4e]], [[status-debug-tools]].
