# Held props and free-walk idles in the owner's Ep203/Ep204 runs

**Question.** What does the port compute on the frames the owner's Ep203 and Ep204 notes name (the sword's one-frame flip in `amb_bringItDownJesse_1`, Jesse's head in Fred Town's free walk, Lluna's head in the Ep204 recap), and what do Minecraft2.exe's controllers do there?

**Answer.** See docs/areas/s2.md, the owner's Ep203 and Ep204 playtests, animation and placement.

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim4`.

**Files.**

- `res_probe.dart <route.jsonl> <from> <until> <agent>,… [--joints=<name or symbol>,…] [--no-res] [--snapshots=<dir>] [--snap-at=<t> --snap-dir=<dir>]`: replays a recorded route headless and prints per frame every playing chore resource binding each agent (index, name, priority, controller time, contribution, additive mix, nested chores), the chore engine's mover mix, the agent's controllers as `AgentGetControllers` lists them, its clip and blend-graph layers, the scene agent's parent and world, its Location Info and node, and the named joints' world places. `--snap-at` writes a snapshot of the replay, so the next probe of the same moment starts there. Run it from `packages/mcsm_game` (copied under `tool/`, as the native assets' build hooks run for a package's own entry points).
- `ctl_every.lua`, `exe_ctl.sh <out dir> <debug button> <frames> <from> <to> <every> <agents>`: a Minecraft204 debug start (research/2026-11-21/ep204/run_exe.sh, Ep202's drive) logging the agents' controllers (chore or clip, priority, length, time, contribution) every few frames; run from the worktree root inside `winelock.sh --s2 <name>`.
