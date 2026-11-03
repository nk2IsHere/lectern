# S2a: S2 textures and meshes

**Question.** How do S2's T3Texture (mVersion 9) and D3DMesh (mVersion 45/46, T3MeshData) read, decode and convert, and does the conversion hold up against references?

**Answer.** Every texture and mesh copy in all S2 archives reads, writes back byte for byte and converts; every pixel format decodes texel-exact against a reference; skinned and lightmapped meshes render correctly from our GLBs; the one v46 mesh needs a second T3MeshLOD version, solved from its CRC.

**Docs.** docs/formats/telltale/visual/textures.md and meshes.md, the S2 sections; docs/superpowers/specs/2026-11-03-s2a-textures-meshes-design.md.

Outputs are game-derived and stay under `$MCSM_DATA`.
Dart scripts run with `dart --packages=<worktree>/.dart_tool/package_config.json`.

**Files.**

- `s2_sweep.dart <install> [--jobs=N] [--png] [--only=tex|mesh]`: every copy of every texture and mesh read and converted in memory (textures decoded at every layer and mip, meshes to validated GLBs); nothing written.
- `s2_asset_census.dart <install> [tex|mesh]`: counts texture region layouts, swizzles, mesh attributes, buffers, batches and material property types.
- `s2_mesh_stats.dart <install>`: decodes every mesh attribute and prints ranges (normal and tangent lengths and w, UV ranges per set and format, weight sums, blend indices against the palette).
- `tex_reference_dump.dart <install> <out> <name.d3dtx>...` and `tex_reference_check.py <out> [--sbs=<dir>]`: our decode against ffmpeg's DDS decoder, a block-compression decoder written from the D3D spec, IEEE half and D3D's channel rules; side-by-sides with `--sbs`.
- `exe_enum_values.py <Minecraft2.exe> <prefix>...`: the values of the exe's meta enum descriptions (eSurface_, eTextureLayout_, eTxColor…), read from the start-up code that fills them.
- `vcrc_solve.py`: version CRCs from member lists; finds T3MeshLOD c73ac2d7.
- `make_sample.dart <install> <out> [--sets=<set,...>] [--rig=<name> --skeleton=<skl>] <file>...`: converts meshes (or one rig) and their textures for looking at; `--sets` mounts an episode's own copies.
- `render_glb.py <glb> <out.png> [...]`: a software renderer for our GLBs (CPU skinning with joint poses, albedo, normals, UV sets, a lightmap through a scale and offset).
- `khronos_validate.js <glb>...`: Khronos' glTF validator over GLBs (`NODE_PATH` at a `gltf-validator` install).
