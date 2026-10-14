# WalkAnimator: a chore-valued "Walk Animation - Forward" (0x6ddbb0)

Traced 2026-10-14 for Petra gliding in ForestStage `cs_competition_21`. Implementation: commit 49b3e93 (mcsm_chore, mcsm_runtime, mcsm_game). Disassembly: `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm`.

## The key change (0x6ddbb0)

- **Same value:** if the new value equals the old one (0x5356b0) and a controller exists, return. Otherwise kill the old controller (0x5fd710) and clear +0x5c and +0x64. An empty value (0x6e1580) prints a console line and makes no controller. The agent+0xb0 defer through 0x6323c0 is untraced. [EXE]
- **New controller (both kinds):** ctor 0x5fcca0. [EXE]
  - priority `[0xd892dc]`: −599 in the PE, −549 after `WalkAnimatorUsePrioritiesVer2`;
  - flags |= 0x40 (loops);
  - length from 0x6e1750: the animation's +0x18, else the chore's `mLength` (+0x20).
  - The animation is tried first (linked with flags −3, no Mover).
- **Chore branch** [EXE]:
  - At 0x6ddfa5: `Chore::Play(chore, &ci, [0xd892dc], remap this+0xc0, ctrl this+0x60, 0, 0, 0)`. The chore plays on the forward controller itself, with the WalkAnimator's remap (Idle Agent Remap, then default → owner). `Chore::Play` doesn't clear the loop flag.
  - 0x7dcd30 then looks for the agent-inst whose chore agent name (`ChoreAgent+0x4`, not the remapped name; a Symbol compare, so case-insensitive) equals the owner's name (agent+0x28).
  - Found: +0x5c = that agent-inst's +0x60 Animation (its per-name mixers, 0x6e0cc0). Not found: a console message [text INFERRED] and +0x5c stays null.
- **Tail, when +0x5c is set** [EXE]: +0x64 = the value named `relativeNode` (Symbol 0xdf8c98, found by 0x568c80) — for a chore, the agent's relativeNode mixer; then SetContribution(0) (0x5fce10) and SetName (0x5fc2a0). Neither branch calls Play.

## The velocity read

- Update 0x6db930 (at 0x6dbcc7) and 0x6db7c0 (`AgentGetForwardAnimVelocity`'s helper, called at 0x7567c7) evaluate +0x64 at the controller's time (+0x18), with the contribution forced to `[0xc2c674]` = 1.0 and restored; 0x6db7c0 also sets flag bit 0x01000000 temporarily (0x5fc280). [EXE]
- For a chore this is the chore agent's mixed relativeNode at its resource times. For Petra: `skM1_move_petraWalkHoldPickAxe.anm` (block 0–0.8 s, scale 1). The output-struct field roles are [INFERRED]; the port uses the main translation.
- The rest of Update (fades, scale, Pause/SetTime/Stop) is as for an animation; SetTime drives the chore's resources, so the legs cycle.

## Mover consequence

CreateAgents links each agent-inst with flags −1 (0x7de3f8 → 0x95fae0), which sets the Mover bit [EXE]. So a chore forward's relativeNode also reaches the Mover's velocity mixer +0x78 (0x7da840) [INFERRED], masked by an absolute mover at weight 1 or by the PathMover. The port routes `relativeNode` (and every kind-4 value of an mFlags & 0x20000 resource) to a velocity channel (`AgentState.relative`), integrated by the Mover, never to the absolute mover.

## Where the key comes from

`cs_competition_21` resource 18 is a `KeyframedValue<AnimOrChore>` writing the key. Petra's walk chore has two agents, `Petra` and `obj_pickaxeStoneA`; `mChoreSceneFile = logic.scene`.

## Open

1. ~~The slicer doesn't follow AnimOrChore values a chore writes into agent keys.~~ Resolved: the slice walk follows `KeyframedValue<AnimOrChore>` key values (commit 20492a3 and its typed-handle follow-up); ep101 reslice 5 carries `skM1_move_petraWalkHoldPickAxe` for skM1_petra.
2. Petra jumps toward the origin at 916–918 s: **as the exe** (REPORT-unwrapped-clip-movers). `cs_competition_21`'s `skM1_minecraftGM_walk.anm` (resource 83, priority 52, flags 0, no kind-7 T) is added unwrapped and absolute [EXE 0x7e07d5..0x7e07e6, 0x6ed366, 0x7e04f6]. Petra's blocking (resource 27) is keyed off from 6.3828 to 10.7743, so the in-place walk cycle decides her Mover from the camera cut at 6.3829 to the cut at 8.9923, where resource 67 (priority 800, identity T) takes over. That shot's camera faces away from both the origin and her route, so the shipped game never shows it. Pinned by `mcsm_chore/test/unwrapped_mover_data_test.dart`; no engine change.
