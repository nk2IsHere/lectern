# S2a (second half) probes: T3MaterialData, CSPK2, flows

**Question.** Where does S2's `T3MaterialData` live, what is its wire layout, and does our typed mirror of it re-encode every instance exactly? Does every S2 CompressedSkeletonPoseKeys2 value decode, and what does its playback depend on? Do all dlogs convert to flows, and do S1's flows stay as they were?

**Answer.** It is always a PropertySet value (material props, and the property sets inside meshes); its members are followed by `u32 n; n × {u32 slot; T3MaterialCompiledData}`; all 49,280 instances in every copy of every S2 archive re-encode byte for byte through the mirror. All 27,291 CSPK2 values in 29,804 `.anm` copies decode with their value streams used exactly. All 77 S2 dlogs convert; S1's 121 flows are byte-identical before and after the new node kinds.

**Docs.** docs/formats/s2/materials.md, docs/formats/telltale/visual/animation.md "CompressedSkeletonPoseKeys2 (S2)", docs/formats/port/flow.md, docs/formats/s2/dialog.md.

Outputs are game-derived and stay under `$MCSM_DATA`.

**Files.** Run from `tools/mcsm` with `dart run ../../research/2026-11-03/s2a2/<file>`.

- `material_sweep.dart <s2 install> [--jobs=N] [--out=stats.json]`: finds every T3MaterialData by its PropertySet value group, reads it and checks the mirror round trip; prints totals and failures.
- `slots.dart <meta file>`: each T3MaterialData's compiled slots, pass types, parameter counts and buffer sizes.
- `classes.dart <meta file>...`: the class table of MetaStream files.
- `xref.py <exe> <va>...`: rip-relative `lea`/`mov` references in Minecraft2.exe's `.text` to the given addresses.
- `cspk2_sweep.dart <s2 install> [--jobs=N] [--out=stats.json] [--dump=<anm>]`: decodes every CSPK2 value of every `.anm` copy and counts channels, first and last keys, extrapolation past the last key and stream order; `--dump` prints one clip's channels.
- `flow_sweep.dart <install> <out dir>`: writes every winning dlog as a flow and counts the flow notes; diff two runs' outputs to show flows unchanged.
