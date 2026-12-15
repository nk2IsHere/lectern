# The sim's movers phase in crowd scenes

The sim's `movers` phase (`GameSessionFrame.tick`, `_step('movers')`) runs `Mover::UpdateAll` (the world's
`AgentWorld.update`), S2's walker pre-pass, the listed path movers and the skeleton poses
(`Runtime.updatePoses`, the chore engine's poses pass). A census of the whole game on the RTX 4060 Ti puts the sim at
15 % of all time lost past 8.33 ms, 12 of those 17 s in Ep105's Sky City town (`adv_skylandTown`, route `ep105-A`,
2374–2417 s). There the player's `sim.tick` is 15.7 ms at p50 and 56 at p99, `g.movers` 8.1 and 39.5, `g.chores` 4.3
and 10.2. This design makes the phase's work cheaper without a change of state: the fingerprints of the routes and D1
stay byte-identical.

## Survey

The sim headless over Sky City and Ep102's Witherstorm escape (route `origperf-wither`, 757–800 s), each from a
snapshot that the build itself took. The probes, profiles and timings are in `$MCSM_DATA/evidence/movers/`.

Sky City's frame holds 289 agent states, 175 playing chores with 313 chore agent instances over 206 scene agents, 58
posed skeletons (42 shown in the town, 10 hidden agents in it and 6 of UI scenes) and 1,737 resource bindings. The
poses pass samples about 7,800 clip joints a frame that contribute: 4,350 of the town's crowd chores, 2,900 of the
look-at axis chores of the characters' eyes chores, 370 of face chores. The eyes chores take 45 % of the poses pass's
gather, the town's crowd chores 44 % and the face chores 9 %.

AOT `route_bench` on the M2 Pro (`dart compile exe` with its debug info, macOS `sample` at 1 ms, the snapshot's code
symbolized from the debug file) gives the tick's samples:

| Part | Share of the tick |
|---|---|
| Poses pass (`updatePoses`) | 61 % |
| of it: the chores' gather (sampling 6 %, nested mixes 4 %, look-at solves 5 %, the walk over bindings 15 %) | 48 % |
| of it: the agents' mixes (`_finishPose`) | 12 % |
| Values pass (`updateChoreValues`) | 20 % |
| Lua (scripts and `EnginePostUpdate`) | 8 % |
| `AgentWorld.update` (`Mover::UpdateAll`) | under 2 % |

`JointFrame._general`, the mix of a joint with several entries, is 13 % of the tick. Lookups by name (map and set
probes, string compares, `lowerName`) are 12 % of the tick, spread over more than 30 callers, none over 1.2 %. The
record cast of a binding's bound joints (`_boundOf`, a slow type test) is 3.6 %.

The look-ats' target worlds, kept for one solve by target agent and node, were tried and dropped: Sky City's 66
look-ats a frame have 66 targets. The memo found none of 46,398 again.

Work skipped by unchanged inputs does not pay: 11 % of the contributing clip joints keep their time and contribution
from one frame to the next. So do 10 % of the chore agent instances. 19.6 of the 58 posed skeletons keep their pose bit
for bit, most of them the hidden characters, whose eyes chores still solve and mix.

Allocation of the sim by phase (`alloc_run --phases`, the movers phase split for the survey): `Mover::UpdateAll` 17 KB
a frame at the median, the poses 4.9 KB, the whole sim 158 KB. The Mover of each moving agent made a node value, the
blends' values and vectors and a new Mover state each frame.

## Design

The arithmetic of the mixes is the exe's, operation for operation. It stays. The design takes out the work around
it and the Mover's allocation.

- **Pose plans.** A binding of an animation resource keeps a plan (`_PosePlan`, `engine_pose_plan.dart`): the clip's
  bound joints for the skeleton, the pose layer's first, with the joint that each writes after mirroring (−1 for none
  or a zero mask weight), its mask weight and its key hints. It also lists the joints that the clip does not animate,
  with their weights, for an additive mask's identity entries. The plan holds while the clip, the skeleton, the group mask and
  the mirror table are the same objects. The binding keeps its group mask by skeleton. The gather reads lists by
  index; no record is cast and no mask is looked up per binding a frame.
- **The Mover in kept values.** `_move` (`world_movers.dart`) computes the step-2 rebase, the velocity, the blends and
  the additive parts into kept quaternions and vectors, with the same products as `AgentWorld.blend` and
  `JointOps.applyAdditive`. Each world record keeps one Mover state and writes its anchor and written transform in
  place. Nodes that implement `AgentNodesInPlace` (the session's agents) read and write the seven numbers without a
  value. Other nodes take a value as before. The world's walks over the states, the movers and the scan go through
  tear-offs made once. The runtime's scan stamp is the last record while it holds. Its list of written agents is
  empty without a write.

## Exactness

Each change keeps the operations and their order. The plan's lists give the same joint, weight and hint index for each
sample as the loop over the bound joints did. The Mover's in-place products round to float32 at the same steps as the
vector and quaternion operators did. Snapshots write the same fields. The kept states and memos
are on `snap_diff`'s ignore list.

## Proof

- `route_bench --fingerprint` of Sky City (from a snapshot at 2356.6 s to 2417 s), the escape (637.9 to 800 s),
  Ep201's Beacon Town (route `ep201-owner`, 0 to 470 s) and Ep204's Fred Town (the alloc window's snapshot to
  1640 s): byte-identical to the base tree.
- D1's `route_bench` fingerprint against the reference's, `alloc_check`, the packages' tests, the lints and the
  Flutter analysis of the player.
- `world_movers_test.dart`: the Mover through in-place nodes and through nodes of values, 200 random frames.

## Out of scope

- S1 mixes every skeleton each frame. Minecraft2.exe mixes only the skeletons of agents that drew or are in view.
  GameApp.exe's mixes of hidden agents' skeletons are not traced. A traced rule would take the 10 hidden characters'
  mixes out of Sky City's poses pass. It changes their poses and needs an oracle check first.
- The mixes themselves (`JointFrame._general`, the additive slerps) and the lookups by name spread over the tick.
