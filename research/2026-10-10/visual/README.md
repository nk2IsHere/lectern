# Readers: S2 T3Texture and PE

**Question.** What is the layout of S2's T3Texture (mVersion 9), and where are things in the exe's PE image?

**Answer.** `tex_s2.py` reads the S2 texture header layout recorded in docs/formats/visual.md "T3Texture" (the Dart codec reads only S1's version 5 so far).
`pe.py` maps virtual addresses to file offsets in a PE image; `research/2026-10-12/sp4/lua_libs.py` uses it.

**Docs.** docs/formats/visual.md "T3Texture"; docs/formats/lua-runtime.md (the exe's Lua libraries).

**Files.** `tex_s2.py` (with `rd.py`, a little-endian reader, and `hdr.py`, the meta stream header), `pe.py`.

**Run.** `python3 -I tex_s2.py <file.d3dtx>`; `hdr.py` reads a catalog summary from `$MCSM_DATA/catalog/`.
