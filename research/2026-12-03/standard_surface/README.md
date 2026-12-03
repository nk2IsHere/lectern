# The standard surface and its classifier

The question is which S2 materials the standard surface draws within the bar, the step B1 of the
[one shader set plan](../../../docs/superpowers/specs/2026-12-03-one-shader-set-plan.md). The answer, a count per
episode of materials, CRCs and draws, is in the [design](../../../docs/superpowers/specs/2026-12-03-one-shader-set-design.md)
under "Custom surfaces".

The standard surface is `packages/mcsm_convert/lib/effects/standard_surface.glsl`. `standardFields` in
`packages/mcsm_convert/lib/src/shader/standard_fields.dart` maps a material's generated surface to its fields,
with the role of each texture from the material record's keys. The scripts here check the mapping on the A/B
harness of the native effects ([s2native2](../../2026-11-10/s2native2/README.md)).

- `classify_dump.dart <overlay> <draws.tsv or -> <out>` writes, for each Mesh CRC of an overlay, the slice's
  program (a) and the same program with the standard surface and its binding in place of the generated surface
  (b), at one key per light model that the material is drawn with, and `crcs.json` with the mapping and the
  draws. A material that no draw takes is checked at its key with the most light and its plainest key.
- `classify_ab.py <out> <diff> <impellerc> [jobs]` compiles each pair with impellerc, draws both on the same
  random inputs with `diff.swift` (eight seeds, integer members held small, lights within reach) and prints the
  counts. A pair is within the bar when its worst relative difference is under 1e-3 with no NaN mismatch, the
  tolerance of the A/B sweeps.
- `mutate_ab.py <out> <diff> <impellerc>` changes one field's code of the standard surface at a time in every
  pair that binds it; the A/B must fail on them.

The draws come from `route_plan` over the owner's dump route of the episode, headless, with the draws of each
Mesh program counted per pass. The counter was a local change to `frame_route_plan.dart`, not kept.

```sh
swiftc -O research/2026-11-07/s2native/diff/diff.swift -o <scratch>/diff
dart research/2026-12-03/standard_surface/classify_dump.dart $MCSM_DATA/converted/game/ep201 <draws.tsv> <out>
python3 research/2026-12-03/standard_surface/classify_ab.py <out> <scratch>/diff $PRISMARINE_IMPELLERC 2
python3 research/2026-12-03/standard_surface/mutate_ab.py <out> <scratch>/diff $PRISMARINE_IMPELLERC
```

The pairs and results are converted from the game and stay in `$MCSM_DATA`.
