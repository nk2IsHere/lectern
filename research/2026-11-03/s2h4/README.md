# S2h: Enlighten's materials, gather details, probe consumers, the duster and the 30-scene sweep

**Question.** What fills each Enlighten system's material buffers (albedo, emissive, transparency), what the light gather's untraced filters are, who reads the probe sets' SH, what the GPU duster pass computes, and whether the port follows the exe in every Enlighten scene.

**Answer.** Mesh material instances queue their `Material - Enlighten …` values (agent properties under the material's runtime names, else the material's own) when the mesh is drawn, all three at its first draw; the SDK's dynamic-material workspace updates the buffers incrementally; probe-lit meshes walk the scene's LightProbeData tetrahedra and weight the four corner probes; the duster tests input points against the light's moment shadow map; all 30 scenes follow the exe's code over a light change within one RGBM step.

**Docs.** docs/formats/s2/enlighten.md ("Materials", "Light gather", "Probe consumers", "Visibility", "The renderer's contract").

**Files.**
- `mat.gdb`, `order.gdb`, `probe.gdb`, `lookup.gdb`: gdb scripts for the S2 oracle (the material changes queued at a scene's load; their frame order against the Enlighten update and the draws; who reads a probe set's output; probe-lit meshes' lookups), run by `session.sh` (`$S2H4_GDB`, `$MAT_FRAMES`, `$MAT_STEPS`, `$S2H4_LUA`).
- `materials.py`: resolves a slice's Enlighten material values as the exe does and checks them against a `mat.gdb` log.
- `mat_vectors.py`, `probe_vectors.py`, `sweep_vectors.py`: Minecraft2.exe's own SDK code in the s2h2 emulator (dynamic materials over rounds of changes; the probe solve on random input lighting; every scene's chain over a light change), the vectors the crate's `materials_emu`, `probes_emu` and `sweep_emu` tests read from `$MCSM_DATA/evidence/s2h4/`.
- `sweep_oracle.sh`: the sweep's oracle side (debug starts, a light change from Lua, the s2h2 `state2.gdb` dumps), read by the crate's `sweep_oracle` test; `buttons.sh` lists every episode's debug starts.

**Run.** The oracle scripts under the coordinator's `winelock.sh --s2 <name> …` with `$MCSM_WS_HOST` and `$MCSM_WS_ROOT`, as their headers say; the emulator scripts with `python3 -I` and `unicorn`, `pefile`.
