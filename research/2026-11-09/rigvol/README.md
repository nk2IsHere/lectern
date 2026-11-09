# The cinematic rig self-shadow's volume

Question: what volume does Minecraft2.exe fit a cinematic light rig's self-shadow camera to?
In the recap the exe's volumes were far larger than any union of the members' rest-pose mesh boxes, and the port's smaller one cut off Reuben's posed head.

Answer: per member agent, every mesh of its `D3D Mesh List` (hidden ones too), each T3MeshBoneEntry's bind-pose sphere moved through its bone's skinning matrix as posed now, as the box centre ± radius, unioned in the agent's root space.
It gives the exe's rig camera to 0.001 in all fourteen rig passes of four recap captures (Jesse, Reuben, Axel, Lukas, Olivia, Petra); Reuben's volume is the 1.92 sphere of his hidden dragon costume's body bone.

- `mesh_bones.dart <s2 install> <name.d3dmesh>…` prints each mesh's T3MeshData box and sphere and its bone entries (bone, box, sphere) as JSON:
  `dart --packages=.dart_tool/package_config.json research/2026-11-09/rigvol/mesh_bones.dart <s2> <meshes…> > bones.json`.
- `pose_dump.dart <slice> <script> <chore> <time> <agent|*>…` boots the headless session as `s2_plan_check.dart` does and prints each agent's world matrix and, per mesh, its palette's skinning rows as posed then (`STEPS=<n>` steps further). It needs the Lua native library, so it runs with `dart run` from `packages/mcsm_game` (copied into its `tool/` for the run), e.g. `… PreviouslyOnMC201 cs_Enter_16 36.296 '*'`.
- `check.py <oracle st dir> <pose.json> <bones.json>` matches each rig pass of a capture (`research/2026-11-03/s2r/oracle/frame.sh`, `rdc_state.py`) with the agent whose posed volume fits its BufferCamera, and prints the largest difference.

Captures: `$MCSM_DATA/evidence/s2r/oracle/{shpig,mbgroup,recap16,mbjesse}` (cs_Enter_16 at 36.296, 13.733, 16.033, 40.083 s).
Docs: [formats/s2/lighting.md](../../../docs/formats/s2/lighting.md) "Cinematic rig shadows", [areas/s2.md](../../../docs/areas/s2.md).
