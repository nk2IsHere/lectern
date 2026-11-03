# S2 Enlighten: the data and the exe's per-frame GI

**Question.** What is in S2's `.enl` files (EnlightenData), which lights feed Enlighten at run time, and what does Minecraft2.exe compute with them each frame?

**Answer.** All 30 `.enl` files parse with every layout fact checked; only Moveable lights with an Enlighten Intensity above 0 feed the input lighting; the exe's per-frame runtime and its outputs (RGBM×8 two-slice textures) were traced and dumped from the S2 Wine oracle.
`packages/mcsm_enlighten` reimplements it.

**Docs.** docs/formats/s2/enlighten.md.

**Files.**
- `enl_reader.py`: reader and structure dump; exit 1 if a file breaks a recorded fact.
- `scene_lights.py`: Moveable, Enlighten-feeding lights per S2 scene (an approximate name match).
- `exe_index.py`: a capstone cross-reference index of Minecraft2.exe (needs `pefile`, `capstone`).
- `oracle/`: the S2 oracle helpers: `s2h.lua` (property and light dumps through the harness), `explore.sh` and `hold.sh` (run under the coordinator's `winelock.sh --s2`), `s2gdb.sh` with `gdb/*.gdb` (gdb scripts run through winedbg on the workstation; `$MCSM_WS_HOST`, `$MCSM_WS_ROOT`), `decode_dumps.py` (decodes the dumped textures and input buffers; needs numpy, Pillow for PNGs).

**Run.** `python3 -I enl_reader.py <file-or-dir>`; `python3 -I scene_lights.py <dir with .scene/.enl files> [scene …]`; the oracle scripts as their headers say.
