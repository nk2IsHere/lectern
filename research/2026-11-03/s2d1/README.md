# S2d phase 1: S2's shaders, lighting and frame

**Question.** How Minecraft2.exe picks and runs its SM5 shaders for a material, what the lightmap atlases, probes and volumes hold, which passes a treasure-room frame draws, and whether the shipped DXBC can be carried into our engine exactly.

**Answer.** Programs are keyed by effect, features, the material's pass CRC and quality in five `t3fxpack` packs; the lightmap is RGBM ×6 squared with an L1 SH direction slice and a key-light visibility slice; the frame is a G-buffer pre-pass, compute, moment shadows, HBAO, a forward Mesh pass, glow, motion blur, depth of field, FX_PostColor and SMAA; a translator from the shipped DXBC to GLSL compiles through impellerc.
Design: `docs/superpowers/specs/2026-11-03-s2d-look-design.md`; facts: `docs/formats/s2/shaders.md`, `lighting.md`, `frame.md`.

**Files.**
- `fxpack_s2.py`: inflate a pack, index its shader and program tables (checks they end at the header size), dump one shader blob.
- `dxbc_disasm.py`: a DXBC SM4/5 disassembler (fxc-like listing, with the pack blob's binding table).
- `dxbc_glsl.py`: the prototype DXBC → GLSL 4.60 translator for impellerc (vertex and pixel shaders, the opcodes the post and Mesh shaders use).
- `exe_tables.py`: decodes the effect, feature and parameter tables from the oracle's memory dumps into JSON (needs `pefile`).
- `probe_s2.py`: reads and checks S2 `.probe` files (tetrahedral mesh and SH sets).
- `spv_caps.py`: lists the version, capabilities and extensions of SPIR-V modules (DXVK's dumps).
- `oracle/look.sh`: the first oracle session (DXVK shader dumps, RenderDoc captures at cs_Enter_1 1.0 s and at the first choice, 90 acceptance frames, the table dumps through `tables.gdb`), with `prefs.lua`.
- `oracle/look2.sh`: the second session at s2a3's view (3.533 s): RenderDoc with DXVK's descriptor heap and buffers off so the capture replays, the prefs and EnvLights (`look2.lua`), and the pass-by-pass replay through `rdc_frame.py`.
- `oracle/look3.sh`: three cold runs at 3.567 s, plain, without the key light, without the other lights.
- `oracle/frame_graph.py`: one capture's pass list from `renderdoccmd convert -c xml`, each draw named by pack shader and effect through DXVK's dumps.
- `oracle/rdc_frame.py`: runs inside qrenderdoc: every draw's state and each pass's colour targets as PNG.

**Run.**
- Packs: `mcsm extract <s2> --glob='*.t3fxpack' --out=<dir>`, then `python3 -I fxpack_s2.py inflate <pack> <bin>`, `index <bin> <json>`, `dump <bin> <index> <blob>`; `python3 -I dxbc_disasm.py <blob> --table`; `python3 -I dxbc_glsl.py <blob> <out.glsl>`, then `impellerc --metal-desktop|--vulkan|--opengl-es --input=<glsl> --input-type=frag|vert --sl=<out> --spirv=<out.spv>`.
- Oracle sessions: `data/work/coordinator/winelock.sh --s2 <name> research/2026-11-03/s2d1/oracle/look.sh` (or `look2.sh`, `look3.sh`); they write to `data/evidence/s2d1/`.
- qrenderdoc on the workstation needs a display (the oracle's Xvfb) and a `HOME` whose `.local/share/qrenderdoc/UI.config` reads `{"rdocConfigData": 1, "Analytics_TotalOptOut": true, "CheckUpdate_AllowChecks": false, "Tips_HasSeenFirst": true}`, or its first-run dialog blocks the script.
- `python3 -I exe_tables.py <Minecraft2.exe> <fx_tables.bin> <param_tables.bin> <out.json>`; `python3 -I probe_s2.py <files>`.
  The table dumps and the decoded `exe_tables.json` are kept in `$MCSM_DATA/evidence/s2d1/oracle/tables.zip`; `research/2026-12-02/evidence/evidence_zip.py extract` gives them as files.
