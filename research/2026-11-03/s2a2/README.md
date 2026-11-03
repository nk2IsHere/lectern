# S2a (second half) probes: T3MaterialData

**Question.** Where does S2's `T3MaterialData` live, what is its wire layout, and does our typed mirror of it re-encode every instance exactly?

**Answer.** It is always a PropertySet value (material props, and the property sets inside meshes); its members are followed by `u32 n; n × {u32 slot; T3MaterialCompiledData}`; all 49,280 instances in every copy of every S2 archive re-encode byte for byte through the mirror.

**Docs.** docs/formats/s2/materials.md.

Outputs are game-derived and stay under `$MCSM_DATA`.

**Files.** Run from `tools/mcsm` with `dart run ../../research/2026-11-03/s2a2/<file>`.

- `material_sweep.dart <s2 install> [--jobs=N] [--out=stats.json]`: finds every T3MaterialData by its PropertySet value group, reads it and checks the mirror round trip; prints totals and failures.
- `slots.dart <meta file>`: each T3MaterialData's compiled slots, pass types, parameter counts and buffer sizes.
- `classes.dart <meta file>...`: the class table of MetaStream files.
- `xref.py <exe> <va>...`: rip-relative `lea`/`mov` references in Minecraft2.exe's `.text` to the given addresses.
