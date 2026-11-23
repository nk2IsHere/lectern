# The owner's Ep203 notes 46 and 54 and Ep205 notes 40–42 stepped into in Minecraft2.exe

**Question.** Whose face draws blank eyes in the maze's return (Ep203 #46) and what plays on it in the exe; what the exe draws for the right in-world QTE arrow (Ep203 #54); and whether the exe snaps as the port does in the goodbyes' cuts (Ep205 #40–42).

**Answer.** See docs/areas/s2.md (the owner's Ep203/Ep204 and Ep205 playtests), docs/formats/s2/chores.md "Style idles" and the quirks it links.

Outputs are game-derived and stay under `$MCSM_DATA/evidence/anim9`.

**Files.**

- `joints_q.lua`: EXTRA_EVERY Lua for `research/2026-11-22/anim8/seek.sh` or a `gen/` script: while CJ_CHORE's controller is in [CJ_T0, CJ_T1], or while `JQ_GATE()` returns a time, each of CJ_AG's agents' world place and rotation, its named joints' (a helper agent attached to each in turn) and its controllers with their chores and animations ("JQ" lines).
- `style_probe.lua`: the Style keys of the maze's inmates as properties at `cs_Enter_1` 14.8 s ("SG" lines), then Inmate3's Style Guide set to XARA and MINECRAFTGM from Lua with a new Style Idle each, logged by `joints_q.lua`.
- `qte_init_probe.lua`: QTE_UI_Init wrapped to count its calls with the in-world right arrow's rotation at each ("QI" lines), and `A9_RT()`, that arrow's rotation before and after an `AgentRestore`; `gen/ep203r.txt` restores agents made, attached, captured and turned from Lua.
- `ep205_extra.lua`, `ep205_cut.lua`: the goodbyes' answer by its third button (the drive's tried counts), and `A9_CT()`, the `(manning)` cut's controller time (nameless to ControllerFind: Petra's priority-9900 controller 17.3 s long), to seek and gate on.
- `gen/` (not kept): the harness scripts, `seek_run.txt` with segments put in; `ep203s.txt` waits for a frame number, `ep205w.txt` and `ep205c.txt` seek a controller time. Run with `research/2026-11-20/ep203/run_exe.sh` or `research/2026-11-21/ep205b/run_exe.sh` and `SCRIPT=../../2026-11-23/anim9/gen/<script>` inside `winelock.sh --s2 <name>`; EXTRA_EVERY is the Lua files without their comment lines.
