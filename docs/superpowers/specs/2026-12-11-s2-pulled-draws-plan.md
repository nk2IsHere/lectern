# S2's draws on the pulled path: plan

The steps of the [design](2026-12-11-s2-pulled-draws-design.md). Each step goes into main on its own with its checks
and an A/B against main. The building starts after the frame codec's change of the passes that it sends anew at Fred
Town is in main: a pulled pass keeps its prepare only while the codec keeps its pass object. The probe of the runner
and the census of the design stay outside the landings. They are in `$MCSM_DATA/evidence/s2pull/` and are applied to a
working tree for the measurements.

Every A/B is two or three rounds back to back, main and the step in turns, at Fred Town (1,605–1,617 s of route
20261121-214458), the tower office (1,605–1,617 s of 20261122-122038), the cliffs (805–817 s of 20261121-214458) and
the damaged town (405–417 s of 20261129-020303). It runs on the M2 Pro through the measure lock and on the RTX 4060 Ti
at 3840 × 2160, with each pair's load. It reports the record, the frame gap and the GPU's own time at the median and the
90th percentile, with the probe's ms of the passes that the step moves. The A/B stops once its direction is clear.

## Step 1: bucket keys by what the pulled stages read

1. prismarine, `runner_pulled.dart`: `_makePulled` keys a draw's blocks and non-material textures only where its
   pulled vertex or pixel stage declares them, from the stages' `ShaderRecord`s, the records that `_makeStagePlan`
   reads for its binds.
2. A test of the runner: two draws that differ only in a block that neither pulled stage declares share a bucket. Two
   that differ in a declared block do not.
3. mcsm: the pin.
4. Checks: the probe's buckets a run of `cascadeShadows` at the cliffs and the office, captures of the five windows of
   the design and D1 against main on the M2 Pro and the RTX, the check mode of kept draws and the validation layer at
   the cliffs, the A/B at the cliffs and the office.

## Step 2: whole prepares past new draws

1. prismarine, `runner_pulled.dart` and `runner_kept.dart`: `_pulledFormsReplaced`, raised where `_pulledOf` makes a
   form in place of one whose scene is gone and where a cooked scene is let go. `_keepWhole` and the check before
   `_restoreWhole` read it in place of `_pulledFormsEpoch`, which the kept draws' stamps keep.
2. A test of the runner: a pass held over two runs keeps its whole prepare when a draw of another pass is new, and
   prepares anew after its cooked scene is let go.
3. mcsm: the pin.
4. Checks: the probe's whole prepares a run of S2's and S1's pulled passes, captures of the five windows, the Town Fair
   and the chasm and D1 against main on both machines, the check mode, the A/B at the Town Fair and Fred Town.

## Step 3: the local lights' shadow maps

1. prismarine, `runner_pulled_data.dart`: `PulledLayout.unculledPrefixes` and `isUnculled(name)`, which takes a name
   of `unculled` or one that starts with a prefix of `unculledPrefixes` and allocates nothing. The cull of
   `runner_pulled.dart` asks it. `docs/areas/render.md` says so.
2. mcsm, `assets.dart`: `slicePulledLayout` gets `passPrefixes: ['localShadow ']` and
   `unculledPrefixes: ['localShadow ']`, with its doc. look.md's "Code" says that the local lights' maps draw pulled.
3. Checks: the probe's records, buckets and whole prepares of the local shadow passes, their record ms and the GPU's
   own time against the budget of the design, captures of the five windows and D1 against main on both machines, the
   plan digests of the five windows unchanged, the check mode and the validation layer at Fred Town and the cliffs, the
   A/B at the four windows.

## Step 4: the cinematic shadows

1. mcsm, `depth/prez.vert`: the static feature `PULLED` in place of `#define PULLED 0`. Its form at 1 reads the vertex,
   the rows and the skinning output through `bodies/pulled.glsl` as `depth/shadow.vert` does, with the terms of the
   plain form's position. A test of `tools/mcsm` keeps the pulled rows equal to the builder's, as for the other pulled
   programs.
2. `slicePulledLayout`: `cinShadow ` in `passPrefixes` and `unculledPrefixes`.
3. The census over each S2 episode's routes of the corpus: the cinematic shadow draws whose programs are pre-Z library
   forms. With none, the step ends here. With some, `library_cook.dart` writes the pulled forms of `depth/prez` as it
   does those of `depth/shadow`. Each episode with such draws is cooked again: `mcsm cook --programs` into a clone
   of the game folder and captures against the live folder. The coordinator then cooks the live folder's programs
   again, `cooked.zip` alone.
4. Checks: the probe's draws and buckets of the cinematic shadows, the captures of the five windows and D1, the plan
   digests (the form ids of `depth/prez` change and are listed), the A/B at Fred Town and the cliffs.

## Step 5: docs

1. perf.md: the census, the probe and the A/B of each step.
2. look.md and s2.md: S2's pulled passes and the items not checked.
3. prismarine's render.md: bucket keys by declarations, whole prepares past new draws and the unculled prefixes.
4. The census and the probe again over the five windows. One prepare for a group of passes, faces as per-draw data and
   the passes of one draw go into perf.md's open items with their numbers.
