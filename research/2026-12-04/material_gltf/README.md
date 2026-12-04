# The glTF materials of a slice

The question is whether the glTF materials that the slicer writes are valid glTF with a valid `MCSM_material`, step
B2 of the [one shader set plan](../../../docs/superpowers/specs/2026-12-03-one-shader-set-plan.md). The schema is in
[material extension](../../../docs/formats/port/material-extension.md) and the counts are in the design's "Writers and
readers".

- `mcsm slice <s2 install> --episode=Minecraft201 --only=materials --out=<out>` writes the part from the install.
  `writeGltfMaterials(<overlay dir>, write: …)` of `tools/mcsm/lib/src/slice/slice_material_gltf.dart` writes the
  same from a game folder's overlay, through its dependencies, into another folder.
- The Khronos glTF validator's command line release (2.0.0-dev.3.10 from its GitHub releases, not kept here) runs
  over that folder with the textures that its glTFs name copied beside it, `textures/<stem>.png`, and writes a
  `*.report.json` beside each file. A config of `max-issues: 0` keeps every issue.
- `check_extension.py <schema doc> <folder>` validates every `MCSM_material` and its texture infos' swizzles against
  the two schemas of the doc (`jsonschema`), checks that the files of each custom surface, values function and
  vertex function exist, counts the materials with the depth passes' fields and counts the validator's reports by
  issue code.

```sh
gltf_validator -c config.yaml <folder>
python3 research/2026-12-04/material_gltf/check_extension.py docs/formats/port/material-extension.md <folder>
```

The viewer check draws a few meshes of the folder in three.js (`GLTFLoader`, r160) in a headless Chromium, before and
after the writer, with the normal maps swizzled by the extension's note. The page, the pictures and the folders are
converted from the game and stay in `$MCSM_DATA`.
