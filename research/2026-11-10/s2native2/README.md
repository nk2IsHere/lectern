# S2 native effects: the A/B sweep

The check behind every native engine effect ([spec](../../../docs/superpowers/specs/2026-11-07-s2-native-graphics-design.md) "N3 so far"): each shader of the shared pack's engine programs, translated and as the slicer splices it natively, run on the same random inputs and compared value for value (relative above 1, failing past 1e-3 or on a NaN mismatch).

- `ab_dump.dart <s2 install> <out> [effect…]`: writes `<out>/<effect>/<stage>_<index>.{a,b}.<ext>` through the slicer's own `NativeMesh`, with each program's pass and folder, and `.refused` where the slicer would keep the translation.
- `ab_sweep.py <ab dir> <diff> <cdiff> <impellerc> [effect…]`: compiles both with the engine's impellerc and compares them: pixel stages with every target folded into the first, vertex stages as pixel stages with every output and the position folded in, kernels by dispatch. It holds integer buffer members small (`int_words.py` over `buffers.glsl`) and brings the environment lights within reach (`LIGHT_REACH`, default 10).
- `cdiff.swift`: the compute counterpart of `../../2026-11-07/s2native/diff/diff.swift`: buffers by type and textures by name, multisampled inputs filled per sample, every written texture and buffer compared; `SHOW`, `SHOW_WORST` print what it bound and what differed.

Run with `dart --packages=<tree>/.dart_tool/package_config.json`; the dumps and results stay in `$MCSM_DATA/evidence/s2native2/`, as they are converted from the game.
