# The sim's movers phase in crowd scenes: plan

The steps of the [design](2026-12-15-sim-movers-design.md). Each step keeps the design's proof: the four routes'
fingerprints against the base tree, then D1, `alloc_check`, the alloc lint and a timing pair against the base tree.

## Built

1. **The tool.** `route_bench` gives each section's p99.
2. **Pose plans.** `_PosePlan` in `engine_pose_plan.dart`, kept on `ResourceBinding.posePlan`. The binding keeps
   its group mask (`ResourceBinding.mask`). The gather's clip block reads the plan; `_boundOf` and `_sampleHints` are
   gone.
3. **The Mover in kept values.** `world_movers.dart`, `AgentNodesInPlace` on the session's nodes,
   `JointOps.mulInto`, the world's walks through tear-offs, the runtime's kept scan stamp and the empty written list.
   `world_movers_test.dart`.

## Next

- An oracle check of GameApp.exe's skeleton mixes of hidden and off-screen agents, then the rule in
  `EngineRules` if it skips them.
- The poses pass's per-agent layers and states by the engine's agent slots in place of the maps by name
  (`_perAgent`, the states and poses maps). The world's records by agent key.
- The values pass's walk over bindings, by the same plans.
