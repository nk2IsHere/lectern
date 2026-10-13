---
name: status-sp4e
description: SP4e done — free walk on S1's own Lua (walk boxes, pathing, walk animator, NavCams, triggers, reticle use), plus the play-test fixes (transient props, chore camera layer, pause, AgentDuplicate, style idles, Location Info attaches, skeleton hold, Text2 dialog text)
type: project
---

As of 2026-10-13 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4e-free-walk.md`; report `docs/reports/2026-10-12-sp4e-free-walk.md`). Research: `research/2026-10-12/sp4e/REPORT-{freewalk,dlgnodes,property-restore,agent-duplicate,pause,style}.md`, `research/2026-10-13/REPORT-text2.md`. Facts: `docs/formats/engine-api.md`, `visual.md` (skeleton hold).

- **Free walk** (headless `free_walk_data_test`, scripted player capture): WASD/Shift walking on the walk boxes, the reticle's verb icons on the chests and trapdoor, the use chain on into cs_letsRoll and cs_forestWalk.
- **mcsm_game:** walk boxes + PathTo/PathMover, WalkAnimator (LookHere, Ver2 base layers), NavCams, triggers, selection, SetVisible and Location Info key callbacks, the Chore camera layer and its render skip, scene time scale (pause menu: AgentDuplicate, per-scene agent names), Style idles, Text2 dialog text (tutorial hints), DlgCollectNodesOfType.
- **mcsm_chore / mcsm_runtime:** transient (0x100000) values in E with restore; the targeted-blocking gate reads the live attachment; skeleton joints blend from their current value (uncovered joints hold); FadeIn restarts at 0; unknown attach targets keep the node.
- **Slice:** + pause-menu widget templates, style guides + idle chores, `ui_notification.scene`; command in `converted/s1/slices/RESLICE_COMMAND.txt`.
- **Regression:** compare_d1 within a frame except the ruled Ver2 priorities/blocker; D1 test green.
- **Open:** UI scenes are drawn as a plain overlay (textures, inventory icons, verb glyphs are SP5 unless pulled forward); the user's real-time free-walk retest; 4f montage.

**Why:** the treehouse is playable end to end to ForestStage's door on the game's own logic.

**How to apply:** new play-test reports go through research first (exe addresses), then a failing test; probes stay uncommitted.

Related: [[status-sp4d2]], [[decision-sp4]].
