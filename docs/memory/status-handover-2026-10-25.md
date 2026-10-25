---
name: status-handover-2026-10-25
description: Coordinator handover 2026-10-25 — read first when taking over: how the coordinator works, every paused agent (branch, notes, next step), what is live, the queue in order, the user's standing rules and decisions
type: project
---

Read this first when taking over as coordinator. It replaces [[status-handover-2026-10-19]] (that file keeps the history up to 2026-10-25; read it only for old detail). main = c54ee27e at writing time. No agent is running; nothing is in the landing gate.

## How the coordinator works

- **You coordinate, agents do the work.** Spawn fix agents with the Agent tool (general-purpose); every prompt points them at `data/work/coordinator/AGENT_BRIEF.md` (worktrees, mirrors, heavy.sh, measure.sh, verification, the exe harness, no skipped bugs, use the exe only when it answers something, no waiter shells, keep measurements ≤ 10 min, no Claude trailer). Resume a paused agent with SendMessage to its id if the session still knows it; otherwise start a new agent and tell it to continue from its `agents/<name>/NOTES.md` and branch.
- **At most 2 agents at a time** (user rule). A game-breaking bug or the user's current priority takes a slot: pause the lower-priority agent cleanly (proper commits + one "WIP … (not to land)" commit, NOTES.md, .in-use kept).
- **Landing** (docs/memory/decision-main-only.md): in the detached worktree `data/work/land`: `git checkout --detach main`, fetch the agent's branch from `data/work/c2-src`, cherry-pick **an explicit range of the agent's new commits** (merge-base ranges re-apply already-landed commits and stop in conflicts), check no `Co-Authored-By`/Claude trailer, then `data/work/coordinator/land-gate.sh <mirror-name>` (a mirror NAME, not a path; any idle mirror works — mcsm-followups, mcsm-ep105, mcsm-farlands; `GATE_DART="packages/…"` adds packages such as mcsm_convert, mcsm_flow, mcsm_particles). Merge only on `GATE OK` (12–13 `==` steps): rebase onto main, `git merge --ff-only`, `git push origin main`, `git -C data/work/c2-src fetch /Users/nk2/Desktop/mcsm main:main`, delete the agent's worktree and branch when the agent is finished.
- **Never touch `data/work/land` while `data/work/coordinator/gate-lock` exists** (a gate runs there). Never edit `land-gate.sh` or any running script mid-run (zsh reads scripts lazily). measure.sh waits for a running gate; heavy.sh pauses while measure-lock is held.
- **Look before you land:** for visible fixes, look at the agent's before/after frames or capture the user's dump moment yourself with the gated build (`--route=<dump>/route.jsonl --start-at=t:<T−3> --capture=<scratch> --at=<T>`, absolute paths).
- **Coordinator notes:** `data/work/coordinator/QUEUE.md` (running log), the user's issues in `agents/ISSUES-2026-10-22.md`, agents' notes in `agents/<name>/NOTES.md`.
- **Disk:** ~38 GB free. Free space with `tools/toolchain/clean-work.sh` (keeps `.in-use` dirs), not by hand ([[feedback-use-clean-work]]). Slicing an episode needs about the slice's size (2–3 GB), not 40 GB.
- **User's saves:** after a fix that changes saved state, check `data/saves/default` for the old state ([[status-save-load]]; `coordinator/repair_saves_missing_attach.py`).
- Reply in plain everyday English (org rule); commits as the user, no Claude trailer.

## Live state

- Slices `data/converted/s1/slices/`: ep101–ep104 resliced twice on 2026-10-25 (crafting chores named through string.format, then the bank maps of every mounted set → episode + Menu banks); ep105 live (25,022 converted, all its banks). `.prev` of each kept (delete once the user has played on the new ones). adv_forestTreehouse unchanged.
- Ep101–Ep104 are fully playable (user, 2026-10-25). Ep105 is playable; open dumps below.
- The exe harness (VM 1/2 on home-workstation, paused) — [[reference-exe-oracle]].
- Controller support on SDL3 ([[status-pad]]); the launcher's Input device dropdown.

## Paused agents — resume in this order

1. **engine7 (mcsm7, user-approved engine patch + GitHub release)** — worktree `data/work/src-engine7`, branch `fix-engine7`, mirror `mcsm-engine7`, notes `agents/engine7/NOTES.md`. Landable-when-released: 726c6718..4f6fd7a4 (engine patches 0009/0010: pipeline cache, binding arrays, direct host-visible texture writes, several passes per command buffer, GLES MRT; flutter_gpu G6; flutter_scene P32/P33; shared command buffers for glow/DOF/SMAA/prepass/occlusion filter; gpu_smoke checks + unattended runners). WIP 6e6472e7 viewport arrays (patch 0011) — KEEP. **User, 2026-10-25: mcsm7 must include everything instanced draws need before the release is built** (viewport arrays on all targets, per-instance data/instance count, an instanced draw API in flutter_gpu, MRT on every backend for the single G-buffer pass), each with a gpu_smoke test. Then build all 6 targets (mac arm64 done; linux x64 needs a rebuild with final patches; mac x64, linux arm64, windows x64/arm64 to do; Windows in VM 2, Linux on the workstation), make archives + SHA256SUMS, verify the commits on the stock, mcsm6 AND mcsm7 engines (only stock + mcsm7 were checked), land, then the coordinator publishes the release `mcsm7` (outward action approved by the user) and bumps RELEASE. Results so far: per-draw CPU stock 2.0 / mcsm6 0.74 / mcsm7 ~0.58 µs; joint uploads 2.0 → 0.48 % of the UI thread.
2. **ep105** — `src-ep105`, `fix-ep105` (everything on it is landed), notes `agents/ep105/NOTES.md` "Round 2". The user's run 20261025-104612 (adv_jungleFortressNight): d1 88.97 bow draw animation missing (our data looks right; the exe check didn't start the chore yet), d4 147.36 weird frame (an 80 ms gap between two chores shows the previous cut's visibility and a stale camera), d5 186.90 animation snap (not looked at), d6 212.73 glass rendering wrong (needs an exe frame of the lava room).
3. **farlands** — `src-farlands`, `fix-farlands`, notes `agents/farlands/NOTES.md`. Hold fecfde69 (bone lookups by Symbol read the posed bone; PlayAnimation poses the agent — fixes the straight QTE arrow; moves Reticle dots to spine3/4) until a real-time check. 21dfc6d1 is WIP (not to land). Open from run 20261025-082517 ("run 2"): dumps 1, 5 (obsidian pillar; exe stable from the same camera), 6, 11 (box around the fire; try glow off / DOF off captures), 12, 13/14.
4. **Final perf round** (after mcsm7; new agent, or resume perf2 from `agents/perf2/NOTES.md`): only crowd/mesh-heavy scenes ([[feedback-perf-focus]]): one MRT G-buffer pass replacing the depth prepass + occlusion pass (the exe draws solid geometry twice, we draw it three times), instancing of everything instanceable in every pass ([[decision-instance-everything]]), a closing measurement. Remaining over target from perf2's sweep (sweepX-m2-after.md): TownFair group p99 22–26 ms (UI thread: ~473 shadow-map draws, per-draw cost), Ellie scenes, Wilderness tile, Ep103 mansion/lab/portal room, SorenCourtyard (GPU-bound: ~11–12 ms at 3600×2078 — occlusion 2.2–2.6, filter 1.9, scene 1.5, DOF 1.5, post+SMAA 0.85), recap scene-load spikes. Frames must stay byte-identical.

Other worktrees: `src-ep104` / `mcsm-ep104` (ep104 agent, finished; its work landed — may be cleaned), `src-perf2` / `src-perf2-nl` / `mcsm-perf2` (perf2, all landed; keep for the final round or clean), `slice-farlands` (test slice, can go).

## After those

- Ep106–Ep108: `packages/mcsm_game/tool/episode_check.dart <n> --reslice=<root>` ([[status-episode-check]]) does the bring-up and writes report.md/json (now including audio and runtime-spawned effects); fix its Broken list, read To check, hand to the user, who plays and reports bugs. Then S2 (a survey first: 64-bit exe, MSV6, new features), then the unified engine ([[goal-unified-engine]]).
- The user plays each episode and marks bugs with F7/F12; group a run's dumps by cause and send them to agents. Every reported bug ends fixed or proven faithful with exe evidence ([[feedback-no-skipped-bugs]]); shipped-game behaviour the user wants changed later goes to docs/mods/README.md ([[decision-mod-patch-list]], 12 rows).

## User decisions and rules in force (all in docs/memory, indexed in CLAUDE.md)

No skipped bugs; mod/patch list; exe harness for "what does the exe do" only; 2 agents at a time; perf only for heavy scenes; instance everything; one G-buffer pass; mcsm7 approved and must carry the instancing support; SMAA standard; glow mask over the prepass is the default (done); controller: port only the game-facing side, any pad by position (SDL3), no harness hacks in the port, launcher device dropdown; unattended runs never touch the user's pointer or focus; S2-style menus and the unified engine later; HDR, PS/Switch glyphs and the other mod rows after porting.
