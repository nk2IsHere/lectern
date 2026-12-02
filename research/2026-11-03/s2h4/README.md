# S2h: Enlighten's materials, gather details, probe consumers, the duster and the 30-scene sweep

**Question.** What fills each Enlighten system's material buffers (albedo, emissive, transparency), what the light gather's untraced filters are, who reads the probe sets' SH, what the GPU duster pass computes, and whether the port follows the exe in every Enlighten scene.

**Answer.** The gather takes the scene's render light list (not Static, LOD active at the quality level, not baked into its lightmaps). Mesh material instances queue their `Material - Enlighten …` values (agent properties under the material's runtime names, else the material's own) when the mesh is drawn, all three at its first draw; the SDK's dynamic-material workspace updates the buffers incrementally; probe-lit meshes walk the scene's LightProbeData tetrahedra and weight the four corner probes; the duster tests input points against the light's moment shadow map, once when a shadowed light is first gathered and again after some of its setters, and the update picks the result up three frames later; our translation run on the exe's own dispatches flips under 0.3 % of the bits; all 30 scenes follow the exe's code over a light change within one RGBM step.

**Docs.** docs/formats/s2/enlighten.md ("Materials", "Light gather", "Probe consumers", "Visibility", "The renderer's contract").

**Files.**
- `mat.gdb`, `order.gdb`, `probe.gdb`, `lookup.gdb`: gdb scripts for the S2 oracle (the material changes queued at a scene's load; their frame order against the Enlighten update and the draws; who reads a probe set's output; probe-lit meshes' lookups), run by `session.sh` (`$S2H4_GDB`, `$MAT_FRAMES`, `$MAT_STEPS`, `$S2H4_LUA`).
- `materials.py`: resolves a slice's Enlighten material values as the exe does and checks them against a `mat.gdb` log.
- `mat_vectors.py`, `probe_vectors.py`, `sweep_vectors.py`: Minecraft2.exe's own SDK code in the s2h2 emulator (dynamic materials over rounds of changes; the probe solve on random input lighting; every scene's chain over a light change). The random inputs come from `portable_rng.py`, whose draws the crate's tests make too; `emu_fixture.py` turns the vectors into the crate's `test/fixtures/enlighten_emu.json` (the materials' and probes' hashes, the sweep's lights and outputs at picked texels), which its `materials_emu`, `probes_emu` and `sweep_emu` tests compare with.
- `lookup.gdb`'s log of Cave Wonders gives the `LOOKUP` lines of the crate's `test/fixtures/probe_lookups_cavewonders.txt`, which its `probe_lookup_oracle` test replays.
- `shadow.gdb`, `dustcall.gdb`, `gather.gdb`: which gathered lights carry a shadow layer, when the duster pass dispatches and when its read-back arrives, and every entry of the scene's render light list with the fields the filter reads (Lua tells lights apart by their Enlighten intensities).
- `duster.sh` and `rdc_duster.py`: a RenderDoc capture of Cave Wonders with a shadowed light's radius nudged every frame (so the frame dispatches the pass), replayed on the workstation's GPU, each dispatch's constant buffers, input points, visibility words and the moment array's sampled mip dumped; `duster_gpu/` builds a Flutter GPU app on the mcsm9 engine (`run.sh`, `$MCSM_ENGINE_SRC`, `$MCSM_FLUTTER_GPU`) that runs our program on those dumps and writes its words beside them, which the crate's `duster_oracle` test reads from `$MCSM_DUSTER_CAPTURE` (the capture of Cave Wonders, `cap3`, is no longer kept).
- `sweep_oracle.sh`: the sweep's oracle side (debug starts, a light change from Lua, the s2h2 `state2.gdb` dumps); `buttons.sh` lists every episode's debug starts.

**Run.** The oracle scripts under the coordinator's `winelock.sh --s2 <name> …` with `$MCSM_WS_HOST` and `$MCSM_WS_ROOT`, as their headers say; the emulator scripts with `python3 -I` and `unicorn`, `pefile`, `capstone`, a few seconds a scene. The crate's fixture, from the 30 scenes' `.enl` files:
```sh
for e in "$MCSM_DATA"/s2enl/*.enl; do
  python3 -I mat_vectors.py "$e" /tmp/vec/matvec
  python3 -I probe_vectors.py "$e" "/tmp/vec/probevec/$(basename "$e" .enl)"
  python3 -I sweep_vectors.py "$e" /tmp/vec/sweep
done
python3 -I emu_fixture.py /tmp/vec/matvec /tmp/vec/probevec /tmp/vec/sweep ../../../packages/mcsm_enlighten/test/fixtures/enlighten_emu.json
```
The LOOKUP lines: `grep '^LOOKUP' <lookup log>` after the fixture's first line, which gives the source.
