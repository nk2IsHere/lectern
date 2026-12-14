# A change-driven S2 build: plan

The steps of the [design](2026-12-14-change-driven-build-design.md). Each step keeps the design's proof: the plan
digests of the free walk and of the dense ids' scenes against main, D1, the free walk's captures on Metal and the alloc
lint, then a timing pair against main.

## Built

1. **The source's own memo and the ids.** `SceneAgent.id`, given by the frame source to each agent object that it makes
   and again after the agent is let go, the numbers shared by every source over one runtime; the source's key memo of
   an agent on the agent object, and the agent that skins a sharing agent kept in that memo.
2. **Place and pose versions.** `SceneAgent.placeVersion` from the source's kept world and `poseVersion` from its
   joint state, with a data test over BeaconTown's free walk. An unattached agent whose local transform holds keeps its
   world and frame without making them again; an agent attached to another agent's root keeps its world while the
   parent's world is the same object and its local transform holds.
3. **Agent memos by id.** `AgentMemo` tables for the light kinds, the mesh draws' agent keys and the rig lights.
4. **The shadow scene.** Each agent's union of its casting meshes' world boxes kept by its versions, the fold in the
   agents' order; the skinned casters' runs kept with the shadow draw list, each run's world box by its place version
   and its rectangle while the key light's rotation holds.
5. **The gather.** The kept draws of each kind held by the agent's versions, its rig and its swaps; the frame's rigs
   once per rig agent; a kept rig's lights found again only in another agent list.
6. **The rigs' views.** Each member's volume kept by its pose version and mesh list.
7. **Camera-side reuse.** The camera's view test once per agent's run of draws; the main pass's order kept while its
   draws and keys hold.

## Next

- The source told by the replica's deltas which agents changed (anchors, pose records, key marks), so its update and
  the stages' walks visit the changed agents only.
- The rig members' volumes from the joint table without the palette's rows, and the attached lights' frames by their
  parents' versions.
- GPU culling of the skinned draws and the rig casters.
- Measure on the owner's Windows machine.
