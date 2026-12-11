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
   lookups and `agentRows` by entry index, the look's agent keys.
7. **The look builder's names.** `NameIds` in `prismarine_kept`; the mesh draws' and materials' Expandos as fields or
   lists by id, the particle groups' keys, the audio bridge's parameter names, `symbolOf` out of the frame.

## Runner

8. **Frame roles.** `FrameRole.id` and the writer's role tables by id (prismarine, with its pin in mcsm).
9. **The runner's names.** Shader records and uniform entries resolved once per kept draw, a `NameIds` for the rest
   (prismarine, with its pin in mcsm).

## End

10. **Docs and the full corpus.** perf.md's measurements and runtime.md's lookups; one full corpus after the last step.
