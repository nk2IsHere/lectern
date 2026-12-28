# research

Scripts that a documented fact or a test depends on, kept so the fact can be checked again.
Each investigation directory has a README: the question, the answer, the docs section it fed and how to run it.

Rules:
- A directory stays only while a fact in `docs/formats/` or a test cites one of its scripts; the investigation notes themselves are not kept here, and the story of a finding goes in its commit message.
- Scripts read game data, disassembly and outputs from `$MCSM_DATA` (or the repo's gitignored `data/`) and print or write there; nothing derived from the games is committed.
- Tests call `mcsmPath('research/…')`: that resolves under `$MCSM_DATA` (the gitignored research data: disassembly, dumps, decrypted chunks), not to this directory.
- New investigations: `research/<yyyy-mm-dd>/<topic>/` with a README of at most 60 lines.

| directory | what it checks | docs |
|---|---|---|
| [2026-10-10/audio](2026-10-10/audio/README.md) | FMOD Studio 1.x bank event model, strings bank, Vorbis setup rates | formats/fmod-bank.md, formats/audio.md |
| [2026-10-10/sp2h](2026-10-10/sp2h/README.md) | GameApp.exe's resource-set order against our VFS | formats/lua-and-resdesc.md |
| [2026-10-10/sp3d/oracle](2026-10-10/sp3d/oracle/README.md) | the game's FMOD 1.06 as a reference renderer | formats/fmod-bank.md, formats/audio.md |
| [2026-10-10/sp3e](2026-10-10/sp3e/README.md) | light probes and the camera Light Composer | formats/visual.md |
| [2026-10-10/sp3e2](2026-10-10/sp3e2/README.md) | the specular band fit | formats/visual.md |
| [2026-10-10/visual](2026-10-10/visual/README.md) | S2 T3Texture layout; PE reader | formats/visual.md, formats/lua-runtime.md |
| [2026-10-12/sp4](2026-10-12/sp4/README.md) | the reference Lua 5.2.3-float build, snippet corpus, exe Lua libraries | formats/lua-runtime.md |
| [2026-10-14/postfx](2026-10-14/postfx/README.md) | scene post colour (FX_PostColor, FX Color) | formats/visual.md |
| [2026-10-18/fmod-leftovers](2026-10-18/fmod-leftovers/README.md) | FMOD polyphony, property 9, scatterer pitch | formats/fmod-bank.md |
| [2026-10-18/session-oracle](2026-10-18/session-oracle/README.md) | a capture's audio session through FMOD 1.06 | formats/fmod-bank.md |
| [2026-11-02/s2h1](2026-11-02/s2h1/README.md) | S2 Enlighten data and the exe's per-frame GI | formats/s2/enlighten.md |
| [2026-11-02/s2h2](2026-11-02/s2h2/README.md) | the Enlighten jobs' maths: an emulator of the exe's code, the oracle's state dumps | formats/s2/enlighten.md |
| [2026-11-02/s2survey](2026-11-02/s2survey/README.md) | S2 survey probes: Lua, meta classes, dlogs, textures | formats/lua-and-resdesc.md, metastream-and-files.md, narrative.md, visual.md |
| [2026-11-03/s2a1](2026-11-03/s2a1/README.md) | S2 textures and meshes: sweeps, reference decodes, renders, enum values, CRC solve | formats/telltale/visual/textures.md, meshes.md |
| [2026-11-07/s2native](2026-11-07/s2native/README.md) | what S2's shader packs really hold, the measurement behind native graphics | memory/goals.md |
| [2026-11-09/delay](2026-11-09/delay/README.md) | the recap's game time against the wall clock in the exe and the player | areas/s2.md, areas/perf.md |
| [2026-11-09/rigvol](2026-11-09/rigvol/README.md) | the volume a cinematic rig's self-shadow camera fits: posed bone spheres | formats/s2/lighting.md |
| [2026-11-10/walkin](2026-11-10/walkin/README.md) | S2's direct control and new walk animator against the exe: drives, records, comparisons | formats/s2/walk-animator.md |
| [2026-11-11/look201](2026-11-11/look201/README.md) | S2's crafting items and result preview against the exe | quirks/Q-ui-s2-crafting-item-sizes.md |
| [2026-12-02/evidence](2026-12-02/evidence/README.md) | the archive form of the captures that research scripts read | areas/testing.md |
| [2026-12-03/standard_surface](2026-12-03/standard_surface/README.md) | the S2 materials that the standard surface draws within the bar, on the A/B harness | superpowers/specs/2026-12-03-one-shader-set-design.md |
| [2026-12-04/material_gltf](2026-12-04/material_gltf/README.md) | the glTF materials of a slice against the Khronos validator and the `MCSM_material` schema | formats/port/material-extension.md |
| [2026-12-29/mouths](2026-12-29/mouths/README.md) | voice lines without lip sync, and mouths made from their words and voice | quirks/Q-ep102-olivia-repeater-line-no-lipsync.md, modding.md |
