# A change-driven S2 build: plan

The steps of the [design](2026-12-14-change-driven-build-design.md). Each step goes into main on its own with the
design's proof: the plan digests of the free walk and of the dense ids' scenes against main, D1, the free walk's
captures on Metal and the alloc lint, then a headless timing pair against main.

1. **The source's own memo and the ids.** `SceneAgent.id`, given by the frame source to each agent object that it makes
   and again after the agent is forgotten; the source's key memo of an agent on the agent object, without the map by
   name in each frame's update.
2. **Place and pose versions.** `SceneAgent.placeVersion` from the source's kept world and `poseVersion` from its
   joint state, the joint state's frames numbered over all agents. Tests: a moved world and a moved pose move their
   versions, a held one does not, a shared skeleton's change moves the sharer's pose version.
3. **Agent memos by id.** `FrameMemory.agentMemo`'s slots as tables by id with the name map for agents without one;
   the light kinds, the mesh draws' agent keys and the rig lights through them.
4. **The shadow scene.** Each agent's union of its casting meshes' world boxes kept by its versions, the fold in the
   agents' order; the skinned casters' runs kept with the shadow draw list.
5. **The gather.** The kept draws of each kind held by the agent's versions, its rig and its swaps; the frame's rigs
   once per rig agent.
6. **The rigs' views.** Each member's volume kept by its pose version and mesh list, its world corners by its place
   version, the rig's camera while every member and the key light hold.
7. **Measure and docs.** Real-time pairs of the free walk on the M2 Pro and the RTX 4060 Ti, perf.md's "Kept frame
   state" and a measurement section, the open items.

Left for a later plan: the source told by the replica's deltas which agents changed, and GPU culling of the skinned
draws.
