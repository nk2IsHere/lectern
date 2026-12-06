# S2 native graphics: what the shader packs really hold

The measurement behind the one shader set ([decisions](../../../docs/memory/decisions.md) "One shader set").
Run either script with `dart --packages=<tree>/.dart_tool/package_config.json <script> <s2 install> <out.json>`.

- `measure.dart`: every distinct shader hashed exact, register-normalised and with literals left out; per effect how many remain; per feature bit how often it changes the shader; Mesh bodies per feature key.
- `mesh_split.dart`: how much of a Mesh pixel shader is the material and how much shared lighting (each material's opcode stream against the key's median body, longest common subsequence).
- `surfaces.dart`, `dump_material.dart`: the material bodies behind Ep201's CRCs, and one CRC's translated shaders per feature key.
- `gen_buffers.py`, `name_rows.dart`: seeded `lib/effects/buffers.glsl` from a slice's member table and rewrote the hand-written effects' row reads to its members.
- `diff/`: the differential check of the hand-written Mesh effect against the translated programs. `diff.swift` draws two shaders on the same inputs and compares every pixel; `sweep.py` runs a material's every feature key; the effect is `packages/mcsm_convert/lib/effects/mesh.glsl`; `surface_gen.dart` writes a material's surface from its translated shader (`dump_shortest.dart` dumps the inputs, `gen_surfaces.dart` runs every material, `sweepgen.py` sweeps the results; `dump_effects.dart`, `gen_passes.dart`, `gen_vertex.dart` and `sweeppass.py`, `sweepfx.py`, `sweepvs.py` do the same for scene passes, post effects and vertex stages). Surfaces are conversions of the game's shaders, so they stay in `$MCSM_DATA`.
