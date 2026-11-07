# S2 native graphics: what the shader packs really hold

The measurement behind "One set of shaders for both seasons" ([goals](../../../docs/memory/goals.md)).
Run either script with `dart --packages=<tree>/.dart_tool/package_config.json <script> <s2 install> <out.json>`.

- `measure.dart`: every distinct shader hashed exact, register-normalised and with literals left out; per effect how many remain; per feature bit how often it changes the shader; Mesh bodies per feature key.
- `mesh_split.dart`: how much of a Mesh pixel shader is the material and how much shared lighting (each material's opcode stream against the key's median body, longest common subsequence).
