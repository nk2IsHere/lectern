---
name: status-s2-survey
description: S2 survey done 2026-11-02 — what the S1 stack reads of Season 2 today, what's new (D3D11/SM5 look, T3Texture v9, D3DMesh v45, CSPK2, T3MaterialData, Enlighten, new menus), the Wine oracle reaching Ep201's first choice, and the first-slice target (treasure room)
type: project
---

Survey by agent s2survey, 2026-11-02 (research only; [[decision-s2-start]]). Evidence: `data/evidence/s2survey/` (gitignored). Probes: `research/2026-11-02/s2survey/`. Format facts went into docs/formats (ttarch/metastream/visual/narrative/fmod-bank/lua-and-resdesc, tagged [LOCAL]).

**What already works on S2**
- **Archives:** `mcsm verify s2` passes all 221 archives and 196 loose Lua files. No Oodle data, no new TTARCH version.
- **Lua:** all 322 scripts are Lua 5.2 float32 bytecode, the same header as S1. `mcsm_lua` undumps and re-dumps every one byte for byte.
- **Banks:** fmod_bank decodes and rebuilds all 14 banks; voice remuxes to Ogg.
- **Narrative classes:** with an S2 type registry they round-trip byte-exact (chore, dlog, landb, scene, wbox, imap, skl, estore, epage …). The registry is generated: gen_meta_types on TTK's S2 vdb, plus version picks from S2's own class tables (`data/evidence/s2survey/lua/s2_pick.txt`). Today's CLI fails only because `MetaTypeRegistry.s1` is hard-coded (meta_json_job, slice_job, convert_job).
- **Flow:** dlogToFlow converts 72 of the 77 dlogs. The other 5 need the new DlgNodeCancelChoices and DlgNodeStoryBoard kinds.

**What's new (rough effort)**
- **Readers (M):** T3Texture v9 (cubes, 3D volumes, 2D-array lightmap atlases; no BC7), D3DMesh v45/T3MeshData and CompressedSkeletonPoseKeys2. Python readers for all three are in research/2026-10-10/visual.
- **Look (L):** a D3D11 renderer with SM 5.0 DXBC shader packs, the `T3MaterialData` material system (every mesh, 290 props), per-scene lightmap atlases, SH volumes and cube probes, HBAO and Bokeh DOF.
- **Enlighten (XL):** real-time GI in 30 scenes (`.enl`, an opaque Geomerics blob), including Ep201's beaconTownOutskirts and caveWonders.
- **Audio (M):** FMOD 1.09 DSPs channelmix/objectpan/multiband EQ and timelocked multi instruments.
- **Engine names (M):** 114 new names plus 119 S1-known names the port never bound.
- **Menus and dialog UI (L):** an S2 menu widget framework (MenuStack, Carousel …) and a new dialog UI (DialogChoices, DialogInstanceManager), which is [[goal-s2-menus]].
- **Lua exe profile (M):** the x64 MSVC 2015/UCRT runtime, so S1's x87/CRT quirks need re-checking.

**Oracle**
- Minecraft2.exe (x64, D3D11 FL 11_1, no shipped debug menu) runs under Wine 11 + DXVK 3.1.1 on the workstation. It ran in its own prefix, `/mnt/storagelinux/mcsm/agents/s2survey/prefix`, on Xvfb `:91`, launched with `data/evidence/s2survey/oracle/s2wine.sh`. It went from the title screen through the menus and the S1 import prompt into Ep201's first timed choice.
- It loads at 0x140000000 under Wine.
- 1,425 Lua bindings were located (`oracle/s2_lua_bindings.tsv`).
- An S2 harness needs a 64-bit dxgi/d3d11 proxy (S1's is d3d9), a game-loop hook, Lua access through those bindings, and the shipped DebugMenu Lua in place of the missing DebugLoader. RenderDoc captures it.

**First slice:** `adv_orderHallTreasureRoom201`, from its intro to the first choice (1,135 files, 83 MB, lightmapped, no Enlighten). With the new-game recap `adv_previouslyOnMC201` it is 2,092 files, 388 MB.

**Open for the user:** the Enlighten fidelity level; online features (TellNet/Crowd Play, the HLS video menu, accounts); where the S1→S2 save import takes its choices from; which Jesse look; whether the slice includes the recap.

**How to apply:** the S2 roadmap spec starts from this. Order suggested: readers + registry → S2 harness → treasure-room playback → look → recap → episode.
