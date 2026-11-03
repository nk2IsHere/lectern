# S2 Enlighten: the per-frame maths, checked

**Question.** How do Minecraft2.exe's Enlighten jobs compute (input lighting, the irradiance solve, the bounce, probes, directional visibility), and does our plain-float reimplementation match the exe within tolerance?

**Answer.** Every stage was traced and reproduced in `packages/mcsm_enlighten`; the stage tests compare it with whole-state dumps from the S2 Wine oracle (adv_rivalTown, adv_caveWonders) and with the exe's own code run in an emulator.

**Docs.** docs/formats/s2/enlighten.md, "The per-frame maths".

**Files.**
- `enl_emu.py`: runs the exe's own Enlighten code (loader fix-ups, buffer creation, DoDirectInputLighting, the bounce add, SolveIrradianceTask, the bounce update, SolveEntireProbeSetTask) on a scene's `.enl` data in unicorn (needs `unicorn`, `pefile`; the exe from `$MCSM_S2_EXE` or the nearest `s2/Minecraft2.exe`).
- `oracle/state.gdb`, `oracle/state2.gdb`: gdb scripts that dump every system's buffers, lights, visibility and output (and, in `state2.gdb`, the light structs, falloff tables and probe outputs) per frame, from main-thread breakpoints only.
- `oracle/s2gdb.sh`: runs such a script through winedbg's gdb proxy on the workstation (`$MCSM_WS_ROOT`, the work dir as `$S2GDB_WORK` or the current one).
- `oracle/session1.sh`, `oracle/session2.sh`: the dump sessions the stage tests read (runs A–D in adv_rivalTown, P0/P1 in adv_caveWonders), run from the Mac under the coordinator's `winelock.sh --s2` with `$MCSM_WS_HOST` and `$MCSM_WS_ROOT`; dumps land in `$MCSM_DATA/evidence/s2h2/oracle/`.

**Run.** `python3 -I enl_emu.py <scene.enl>`; the sessions as their headers say; then `cargo test` in `packages/mcsm_enlighten/native` reads the dumps.
