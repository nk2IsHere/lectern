# Research scripts, 2026-10-10 (reference only, not product code)

These are throwaway Python and Dart scripts written by research agents while working out the formats now documented in `docs/formats/`. They're kept here because they are the only working implementations of a few hard-won decoders, so they are worth having when the Dart converters are written.

**Rules for this folder**

- Nothing here is part of the product. The product is pure Dart, in `packages/` and `tools/` (see `docs/memory/decision-pure-dart-telltale-lib.md`).
- Port the logic into Dart with tests. Don't import or run these from product code.
- They contain no game data. Many have hard-coded paths into a session scratchpad that no longer exists, so expect to edit paths before running anything.
- `vdb.py` reads TelltaleToolKit's `data/versiondb/global.vdb.json` at run time (a local clone). TTK is reference material only; none of its code is copied here.
- Disassembly excerpts from the game executables are kept off-repo, at `/Volumes/external/mcsm-data/research/2026-10-10/visual/re/`.

## Contents

- `REPORT-containers.md`, `REPORT-narrative.md`, `REPORT-visual.md`: the full research reports (evidence and sources).
- `visual/`, `narrative/`, `lua/`, `audio/`: the research agents' tools.
- `lua/data/`: the engine Lua API tables (function names, groups, call counts). Facts only, no script content.
- `probes/`: early probes from the first night (container layouts, CRC check, RTTI demangling, Blowfish table generator).
- Off-repo, because they're derived from game content: script disassembly, decoded dumps and sweeps, in `/Volumes/external/mcsm-data/research/2026-10-10/`.

## The scripts that matter most

| Script | What it does |
|---|---|
| `visual/cspk1.py` | Decodes S1 `CompressedSkeletonPoseKeys` (reverse-engineered from `GameApp.exe`) |
| `visual/cspk2.py` | Decodes S2 `CompressedSkeletonPoseKeys2` (from `Minecraft2.exe`) |
| `visual/mesh_s1.py` | Reads S1 D3DMesh v18 |
| `visual/mesh_s2.py` | Reads S2 D3DMesh v45 / T3MeshData |
| `visual/propset.py` | Reads the embedded material PropertySets in S2 meshes |
| `visual/tex_s1.py`, `visual/tex_s2.py`, `visual/bc.py` | Read T3Texture and decode BC1/BC3 |
| `visual/skl_s1.py` | Reads Skeleton (both seasons) |
| `visual/anm.py` | Reads the Animation container and KeyframedValue |
| `visual/solve_s2.py`, `visual/vcrc.py` | MSV6 version-CRC formula and solver |
| `narrative/meta.py` | Generic MSV5/MSV6 reader driven by version-DB member lists, with block-exact checks |
| `narrative/*_report.py` | Readers for scene, chore, dlg, landb and wbox, plus link dumps |
| `lua/luac52.py` | Lua 5.2 float-number bytecode parser |
| `lua/scan_globals.py`, `lua/build_api.py` | Engine API surface analysis |
| `audio/fsb5.py`, `audio/fsbvorbis2ogg.py`, `audio/mpegwalk.py` | Lossless FSB5 → Ogg/MP3 |
| `audio/vorbis_regen*.py` | Regenerates Vorbis setup packets via a Homebrew libvorbis 1.3.7 install |
| `audio/fmodstrings.py` | Decodes the strings bank's GUID → path table |
