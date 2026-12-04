# The glTF material reader against the compiled records

The question is whether the S2 builder can take a draw's values from the glTF description of its material and get
the same plan as from the compiled record and the property chain, step B3 of the
[one shader set plan](../../../docs/superpowers/specs/2026-12-03-one-shader-set-plan.md). The answer is in the design's
"The reader".

- `write_overlay.dart <overlay> <out>` writes the glTF materials of a game folder's overlay, through its dependencies,
  into `<out>`. A mod overlay of a copy of the game folder holds the output under the overlay's name, such as
  `<mod>/ep201/meshes/`, with a `metadata.yml` that depends on the overlay.
- `compare.dart <slice>` compares, for every material, the switches that the builder takes from the description with
  the record's and the chain's and counts the materials without a description.
- `census.dart <slice>` counts the records with pre-shaders, runtime names, a legacy blend key and UV transforms and
  the pass sets whose layout or pre-shader code differs between materials.

Each runs from `tools/mcsm`, as `dart run ../../research/2026-12-04/material_reader/<script> <args>`.

The plans of the acceptance moments come from `route_plan --rows` over the copy with the mod and over the game folder
with `main`. They are compared byte for byte. The copies, the mod and the plans are converted from the game and stay
in `$MCSM_DATA`.
