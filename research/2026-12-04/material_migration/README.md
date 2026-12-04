# The materials migration

The question is whether the format step of the materials part (game format 1 to 2) gives each overlay the glTF fields
of its materials, the values functions of the fields that agents override and S2's stored streams by their new names,
while the player draws the same frames, step B4 of the
[one shader set plan](../../../docs/superpowers/specs/2026-12-03-one-shader-set-plan.md). The results are in the
plan's B4 text.

- `check_values.py <folder>` runs the values function of every standard material of a folder of glTF materials on
  its `parameters` and compares each field it sets with the glTF field, which holds the result of the material's own
  values. `write_overlay.dart` of `../material_reader/` writes such a folder from a game folder's overlay.
- `compare_part.dart <part dir> <overlay dir> <folder>...` compares the files of a slice part, such as
  `mcsm slice … --only=materials --into=folder`, with an overlay's view of the same paths, byte for byte.
- `compare_classification.dart <part dir> <overlay dir>` compares S1's material classification (`TtMaterial`) of
  every glb of a part with that of the overlay's glb, the values of texture sidecars left out.
- `glb_json.dart <overlay dir> <path>` prints the JSON chunk of a glb of an overlay.

The Dart scripts run from `tools/mcsm`, as `dart run ../../research/2026-12-04/material_migration/<script> <args>`.

The migration ran with `mcsm game update --migrations-only --slice=<episodes>` on a copy of the game folder with the
treehouse, the treasure room and Ep201 and their seasons. The copies, the parts and the plans are converted from the
game and stay in `$MCSM_DATA`.
