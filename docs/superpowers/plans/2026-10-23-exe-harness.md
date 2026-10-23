# Exe harness: plan

Spec: `docs/superpowers/specs/2026-10-23-exe-harness-design.md`. Branch `fix-harness`. Scratch and running notes: `data/work/coordinator/agents/harness/NOTES.md`.

## Steps

1. **Skeleton DLL.** `tools/oracle/harness/native` (cdylib `d3d9`, i686-pc-windows-gnu, `build.sh`). Exports forward to the system d3d9. A log file next to the exe (`harness.log`). Deploy with the game closed; boot; check the game still runs and the log shows `Direct3DCreate9`. Watch Defender.
2. **Server + registry.** TCP 127.0.0.1:7878, protocol 1 greeting, `ping`, `help`, `version`. Mac client `tools/oracle/harness.dart` over `ssh -W`.
3. **Main-thread queue + frame control.** Hooks on the pump 0x4438c0 and FrameFn 0x655f90; `frame` (counter, time, dt), `pause`, `resume`, `step {n, dt}`, `dt`.
4. **Lua.** `lua`, `lua.thread`, `lua.result`; `harness.lua` (JSON, state helpers) installed per state.
5. **Capture.** CreateDevice/Present vtable hooks; `capture {dir, every, count}`, `capture.status`, `shot`; PNG writer threads; client `fetch`.
6. **State.** `state` (scenes, camera, agents with world pos/quat, chores, dialog, choices), `dialog`, `choose`.
7. **Input.** `input {key|button, down|up|press, agent}`, `gate`.
8. **Events.** visible, chore start, sound start, scene open/close; `events.subscribe`, `events.log`.
9. **Debug starts.** `debug-start <project> <script> [command]` in the client (SubProject_Switch, wait for the project, then the debug button's own Lua), `run <script>` scripts in `tools/oracle/harness/scripts/`.
10. **Acceptance runs** (spec): biome montage frames, dialog choices, Magnus Courtyard, state vs player state.json.
11. **Docs.** reference-exe-oracle.md (how to use the harness), tools/oracle/harness/README.md, docs/formats facts confirmed on the way.
