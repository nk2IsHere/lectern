# S2 Enlighten: the per-frame maths, checked

**Question.** How do Minecraft2.exe's Enlighten jobs compute (input lighting, the irradiance solve, the bounce, probes, directional visibility), and does our plain-float reimplementation match the exe within tolerance?

**Answer.** Every stage was traced and reproduced in `packages/mcsm_enlighten`; the stage tests compare it with whole-state dumps from the S2 Wine oracle (adv_rivalTown, adv_caveWonders) and with the exe's own code run in an emulator.

**Docs.** docs/formats/s2/enlighten.md, "The per-frame maths".

**Files.**
- `enl_emu.py`: runs the exe's own Enlighten code (loader fix-ups, buffer creation, DoDirectInputLighting, the bounce add, SolveIrradianceTask, the bounce update, SolveEntireProbeSetTask) on a scene's `.enl` data in unicorn (needs `unicorn`, `pefile`; the exe from `$MCSM_S2_EXE` or the nearest `s2/Minecraft2.exe`).
- `oracle/state.gdb`, `oracle/state2.gdb`: gdb scripts that dump every system's buffers, lights, visibility and output (and, in `state2.gdb`, the light structs, falloff tables and probe outputs) per frame, from main-thread breakpoints only.
- `oracle/s2gdb.sh`: runs such a script through winedbg's gdb proxy on the workstation (`$MCSM_WS_ROOT`, the work dir as `$S2GDB_WORK` or the current one).
- `oracle/session1.sh`, `oracle/session2.sh`: the dump sessions (runs A–D in adv_rivalTown, P0/P1 in adv_caveWonders), run in this order from the Mac under the coordinator's `winelock.sh --s2`; their dumps are added to the archive `$MCSM_DATA/evidence/s2h2/oracle.zip`, session 2's D replacing session 1's.
- `oracle/enlighten_fixture.py <oracle.zip> <out.json>`: the values that `mcsm_game`'s `test/s2_enlighten_data_test.dart` compares with, into its `test/fixtures/s2_enlighten_oracle.json`.
- `oracle/crate_fixture.py <oracle.zip> <out.json>`: Rival Town's lights, visibility, incident and input lighting, bounce and materials at picked clusters, which the crate's `vis_oracle` and `input_oracle` tests compare with, into `packages/mcsm_enlighten/test/fixtures/enlighten_oracle.json`.

**Run.** `python3 -I enl_emu.py <scene.enl>`; the sessions as their headers say; the two fixture scripts with Python 3.14, which reads the archive's zstd entries.

**Pitfall.** A run's gdb counts its frames by the update breakpoint and can wait for one more frame after the session's steps (P0 in adv_caveWonders): one more harness `step 1` lets it write its last dump and detach.
