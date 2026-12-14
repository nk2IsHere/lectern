# Dense ids for names: plan

The steps of the [design](2026-12-10-integer-ids-design.md). Each step goes into main on its own with its proof:
the checks of the design's "Exactness and proof" and a timing pair against main.

## Sim

1. **Agent keys and the scene manager.** `SliceAgent.key`, `SliceIndex.agentKey` and `isRuntimeKey`, the live-agent
   resolver by key, `SceneManager`'s list by agent key beside its ordered map (`findAgent`, `agentOf`, `findAgentIn`,
   `attachTarget`), the extractor's runtime and text checks by key, the
   runtime's lists by entry index for its sets and views, the creation rank by key. The frame message's run-time
   entries carry their keys and the replica checks them. Tests: keys of manifest and run-time agents, a snapshot read
   gives the same keys, the replica's keys match.
2. **The chore engine and the world by agent key.** The chore engine's per-agent tables (`_keptStates`, `_last`,
   `_current`, `_perAgent`, `_depth`, the gates) by agent key beside the states map; the world's anchors, attachments
   and poses by agent key, the deltas' walks unchanged; `PoseStore` by key. A chore instance resolves its agents' keys
   at its start.
3. **Property keys.** `PropKeys` and its CRC column, `PropKeys.named` for key names; the sets keep their keys by CRC
   (design, "Property keys").
4. **Changes per key.** `KeyMarks` per store, marked by every write and removal and raised by every change of
   structure and snapshot read; `SceneAgent.keyMarks`; the look's agent keys (`_agentKeysIn`, `_AgentKeys._holds`
   and its refresh), S1's agent sets, the particles' `readsSame` and VFX group entries and the frame source's mesh
   keys read again only the keys marked after their tick. Proof: the plan digests, the captures and timings of the
   tower office and the damaged town. Steps 3 and 4 go into main together.
5. **Scenes and clips.** `GameScene.index`, `ui` and `byName`; the extractor's text candidates by scene index; an
   animation binding's clip kept on the binding (design, "Scene indexes and file keys").

## Builder

6. **The replica by key.** `GameView`'s live agents by key, `MapAgentNodes` by agent key, `RuntimeFrameSource`'s agent
   lookups and `agentRows` by entry index, the look's agent keys. The frame source's and the builder's part goes on in
   the [change-driven build](2026-12-14-change-driven-build-plan.md): agent numbers of the source and agent memos by
   number.
7. **The look builder's names.** `NameIds` in `prismarine_kept`; the mesh draws' and materials' Expandos as fields or
   lists by id, the particle groups' keys, the audio bridge's parameter names, `symbolOf` out of the frame. The
   change-driven build takes over the builder's lookups by agent.

## Runner

8. **Frame roles.** Not built. Profiles of the Town Fair, the chasm, the cliffs and Fred Town on the RTX 4060 Ti on
   prismarine10 with kept draws ([perf](../../areas/perf.md) "Dense ids") put `FrameRole.of` at 0.4 to 1.4 % of the
   build isolate and every lookup under the plan writer's roles at 1.1 to 2.5 %, most of them by bytes object, which
   a role id would not remove. In the runner a role id saves no lookup: a draw binds a role by its empty block, and
   the role of a block is found through the same identity map as the bytes of the role for the frame.
9. **The runner's names.** A draw keeps the pulled set for which a run loaded its pulled programs (prismarine, with
   its pin in mcsm). The retained rendering work already resolves the shader records and uniform entries of a kept
   draw once in its runner state. The walk of the pulled loads still looked up every draw of a pass whose rows changed
   by shader id in each frame, 4 to 7 % of the runner's time on the UI thread. The `NameIds` for the rest is left
   out: a draw made new in a frame holds its names as strings, and the id of a string costs the lookup that it would
   replace.

## End

10. **Docs and the full corpus.** perf.md's measurements and runtime.md's lookups; one full corpus after the last step.
