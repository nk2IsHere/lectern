# Scene instance tables: plan

The steps of the [design](2026-12-14-scene-instance-tables-design.md). Each step keeps its proof and goes into main
alone with a timing pair against main.

## Built

1. **The runner's tables.** prismarine branch `instancetables`: `runner_pulled_table.dart` (the slots, the shared object
   and material rows, the members), `changed_ranges.dart` (the ranges that each frame's buffer takes),
   `row_space.dart` (the material rows' places), the walk and the role rows in `runner_pulled_parts.dart`, the prepare
   in `runner_pulled.dart` and `FrameRunner.lastPulledCounts`. mcsm branch `fix-instancetables`: the culls read
   members (`compute/pulled_cull.comp`, `compute/pulled_cull_cascades.comp`) and the player reports
   `count.render.pulled.*` and `render.pulledPrepare`. Proof: D1, captures of Beacon Town with the sim in its isolate,
   of Fred Town and of the courtyard against main, the allocation lint, the packages' tests and `flutter analyze` of
   the player.

## Next

2. **Casters kept per light.** `local_shadow_passes.dart` keeps each face's caster list with the light's place version
   and the casters' versions. Proof: `route_plan --digests --codec` of the free walk, Fred Town and the cliffs.
3. **Members that hold.** `addMainPass` gives its unskinned opaque draws as rows (the G-buffer's `agentRows`). Proof:
   captures of the free walk, Fred Town, the cliffs and the office with the sim in its isolate.
4. **One table for a frame.** prismarine's step 2.
5. **The scene table in the plan.** prismarine's step 3, the gather's instances by agent and the frame source's changes.
6. **Rig volumes** from the posed joint table.
7. **S1's builder** on steps 3 and 5.
