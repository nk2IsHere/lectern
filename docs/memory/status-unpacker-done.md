---
name: status-unpacker-done
description: Sub-project 1 (telltale library + mcsm CLI) is implemented and verified on both seasons; where outputs live; what is next
type: project
---

As of 2026-10-10, sub-project 1 is implemented on branch `telltale-unpacker`:
- `packages/telltale`: pure Dart. Archives, Telltale Blowfish, Lua decode + 5.2 loader, resdesc sets, GameVfs, sniffing, meta headers, symbol table built from the exe's RTTI.
- `tools/mcsm`: CLI with `info`, `ls`, `cat`, `extract`, `verify`, `catalog`.

Results on real data:
- `verify` passes 175/175 S1 and 221/221 S2 archives (0 failures).
- Catalogs are in `/Volumes/external/mcsm-data/catalog/{s1,s2}/`.
- Numbers are in `docs/reports/2026-10-10-unpacker-run.md`.

**Why:** later sub-projects read original data only through this layer.

**How to apply:** use `GameVfs.mount(GameInstall.open('s1'))` to read game files. Use the catalogs to plan converter work: which classes and versions exist and how many files of each. Next on the roadmap ([[decision-vertical-slice]]) is sub-project 2 for the Ep101 opening slice. It starts with its own brainstorm and spec. Open questions:
- the frequent unresolved type hashes, now known to be `ScriptEnum:*` names (see `docs/formats/visual.md`), which the symbol table should harvest from script/prop strings;
- unregistered localisation archives;
- an actual FMOD 2.03.x load test of the 1.06/1.09 banks;
- the slow external drive ([[storage-external-drive]]).
