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
2. **Casters kept per light.** mcsm branch `fix-instancetables2`: `local_shadow_casters.dart` (the env casters' spheres
   by placement, each light's casters from the casters that changed and the places of the moved ones),
   `shadowFaceTouched`, `shadowFaceAgain` and the face's draws in `mesh_draw_views.dart`, the camera blocks in
   `local_shadow_passes.dart` and the set of live agents in `shadow_cells.dart`. Its second commit, the faces that test
   only the moved casters, goes after step 3. Proof: `route_plan --digests --codec --native --rows` of the free walk,
   Fred Town, the cliffs and the office against step 1. The second commit's proof is the same against step 3.
3. **Members that hold.** `addMainPass` gives its unskinned opaque draws as rows in its opaque order (`_mainRows`,
   `_mainRowOrder` in `mesh_passes.dart`) and `agentRows` registers the roles per material of every row. Proof:
   captures of the free walk, Fred Town, the cliffs and the office with the sim in its isolate against step 2, the
   check mode of kept draws, D1, the allocation lint and check, the packages' tests and `flutter analyze` of the
   player.

## Next

4. **One table for a frame.** prismarine's step 2.
5. **The scene table in the plan.** prismarine's step 3, the gather's instances by agent and the frame source's changes.
6. **Rig volumes** from the posed joint table.
7. **S1's builder** on steps 3 and 5.
