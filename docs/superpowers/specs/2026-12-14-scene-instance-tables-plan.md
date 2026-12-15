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
4. **One table for a frame.** prismarine branch `instancetables3`: `runner_pulled_shared.dart` (`_SharedRows`, the
   object and material rows and layer words that the pulled passes of a frame share, their role rows written once a
   run, their frame buffers with the ranges of each pass's prepare), the pass table in `runner_pulled_table.dart` with
   its instance rows, members and boxes. Proof: D1, captures of Beacon Town, Fred Town and the courtyard with the sim in
   its isolate against step 3, the check mode of kept draws and prismarine's lints.
6. **Rig volumes** and the skin tables. mcsm branch `fix-instancetables3`: `SceneAgent.skinTable` and the frame
   source's `_skinRow` and `_posePalette` (`runtime_frame_rows.dart`), the rig volume in place (`rig_volume.dart`), the
   view world's root joint (`mesh_draw_views.dart`) and the batched skinning's palettes (`mesh_skin_batch.dart`) read
   in the table. Proof: `route_plan --digests --codec --native --rows` of the free walk, Fred Town, the cliffs and the
   office against step 3, the data test of the skin table against the bones rows, D1 and the allocation lint and
   check. With it a skinned draw keeps its skinning slot (`mesh_skinning.dart`). A moving agent's kept draws that
   bind its BufferObject by role or none hold while only its world moves under the same keys and refreshes
   (`_frameHolds` in `mesh_draw_kept.dart`). Proof: the same digests, the check mode of kept draws and D1.

## Next

5. **The scene table in the plan.** prismarine's step 3, the gather's instances by agent and the frame source's changes,
   in three parts that each keep the plans byte-identical:
   - 5a. The replica stamps the agents whose anchors, pose records or property sets a snapshot changed
     (`GameView.apply`). The frame source lists the frame's changed agents from the stamps. A change of the agent
     list, the scene or the texture swaps lists every agent. A changed agent lists its attached and skeleton-sharing
     agents.
     Proof: `route_plan --replica --digests` of the four windows against step 6 and a check mode in the player that
     gathers every agent and compares.
   - 5b. The gather keeps each agent's run of draws and visits the changed agents only. The G-buffer, the main pass and
     the cascades keep each agent's rows and register the roles that the kept rows bind once a frame by pass.
   - 5c. prismarine's step 3: the runner walks only the members of the rows that a message changed.
7. **S1's builder** on steps 3 and 5.
