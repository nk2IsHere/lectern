# Walking, NavCams, triggers and style idles

How S1's exe moves agents over walk boxes (pathing, direct control, the walk animator and its base layers), drives NavCams and triggers, and plays style idles.
The walk box file format is in [scene](../scene.md) "WalkBoxes (`.wbox`)".

## Walk boxes [EXE]

- Walk boxes are world-space triangles; everything but the geometry and materials is recomputed at load.
- Agents use the scene agent's "Walk Boxes" property, which a key callback stores on the scene; Jesse's "Walk Animator - Walk Boxes" is null.
- `WalkBoxesPosOnWalkBoxes(pos, r [, wbox [, height]])` always returns a Vector3, (0, 0, 0) with no or empty boxes. [EXE 0x72e9d0]
  The result starts at zero and a null handle skips the search. [EXE 0x72eb02–0x72eb1c]
- An agent's walk boxes are its "Walk Animator - Walk Boxes" handle, else its scene's. [EXE 0x724ae0]
- A scene's walk boxes are its scene agent's "Walk Boxes" value. [EXE 0x724ae0]

### Disabling the area around an agent [EXE 0x72f130, 0x6c12e0, 0x72f530]

- `WalkBoxesDisableAreaAroundAgent(wb, agent [, pad])` takes the agent's Selectable box (MCD 0x6d5800, min at +0x10, max at +0x1c). [EXE 0x72f130, 0x6c12e0]
  The box is grown on every side by pad: a number for all axes, else a vector per axis; the default is 0.
  It is placed by the agent node's world rotation and position.
  Each tri of `wb` whose three corners, taken into the box frame (conj(q)·(v − t)), overlap the box gets the script-disabled flag 0x20; the overlap test is 0x6bb060, which starts from outcodes. [EXE 0x6bb060]
- `WalkBoxesEnableAreaAroundAgent(wb, agent)` runs the same sweep over the unpadded box and clears the flag. [EXE 0x72f530]
- With no agent, no Selectable or no boxes, neither call does anything.
- Ep102's Ellie interior uses them to keep Jesse's path off Olivia and Reuben. [LOCAL]

### Click position [EXE 0x72e500, 0x5f9040, 0x6c4bd0]

- `WalkBoxesGetClickPos([wbox | _, scene])` casts a ray from the scene camera through cursor 0's pixel (0x5f9040, clamped to the render area) onto the walk boxes. [EXE 0x72e500, 0x5f9040]
- The ray test is 0x6c4bd0, the general form of the walk boxes' down-ray. [EXE 0x6c4bd0]
- Per tri, the plane hit is clamped into the tri, and with height −1 the 3D distance ranks the tris.
- A distance under 1e-5 returns at once.
- The ray through the pixel comes from 0x5f9d10 → 0x5f9040 and is normalised; the boxes are tested with radius 0 and height −1, and boxes with no tris give (0, 0, 0). [EXE 0x5f9d10]

## Pathing [EXE]

- `PathAgentTo` runs A* over triangle portals (cost = the distance between crossing points), then a line-of-sight prune (no funnel); the radius is always 0.
- With no walk boxes `PathAgentTo` returns nil and `PathAgentToAndWait` returns at once.
- The PathMover is a Periodic that places the agent absolutely along the polyline at the forward clip's `relativeNode` z × the controller time scale × "speed scale" (`PathAgentSetSpeedScale`).
- It faces the agent by slerp with `min(dt · Turn Dampen 12.5, 1)`.
- The path controller has length 1.0, is not a contribution, loops, and runs at priority −549 after `WalkAnimatorUsePrioritiesVer2`, which Project.lua calls at boot.
- Arrival is seen the frame after `dist ≥ length` and Kills the controller; the waiter resumes inside the Periodic step.
- `PathAgentFacePos` is instant: a level FacePoint ([combat](combat.md) "Facing and turning"), which replaces the rotation, so a roll a chore's blocking left on the player goes at DirectControl.lua's first face (Ep101 Backstage `use_axel_1` ends with Jesse rolled 12°). [EXE 0x725c60]
- An agent's PathMover is made by the first PathAgent call that needs one (get-or-create) and updates in the Periodic step. [EXE 0x7256e0]
- `PathTo` (0x9c83d0) builds the path on the agent's walk boxes and plays a looping path controller; the PathMover's Update (0x9c7bc0, a Periodic) advances along it at the walk clip's speed and places and faces the agent absolutely at the path's point (0x9c7410); arrival kills the controller, releasing its waiters. [EXE 0x9c83d0, 0x9c7bc0, 0x9c7410]

## Direct control [EXE 0x95fbd8]

- Minecraft2.exe's player walks by its new walk animator instead: DirectControl.lua only writes the stick's direction and speed, and blend graphs' root motion moves the player; see [s2/walk-animator](../../s2/walk-animator.md).
- Direct control is Lua: DirectControl.lua steps the agent by `speedScale · AgentGetForwardAnimVelocity · GetFrameTime()`, clamps with `WalkBoxesPosOnWalkBoxes(…, 0, wb, 1)` and sets the position.
- The walk clip's root motion never moves the agent: the WalkAnimator links it with flags −3, clearing the Mover bit. [EXE 0x95fbd8]

### A stale, aliased direction under ChoredMovement [EXE 0x72e9d0]

- Navigate.lua passes its own `mDiscreteDir` Vector to `DirectControl_SetDPadDirection`, which stores the reference. [LOCAL Navigate.lua]
- Once ChoredMovement is active, key events go to `ChoredMovement_SetJoystickDirection` but still change that Vector in place, so DirectControl, whose Update thread runs whenever Navigate is enabled, moves the player too.
- A Vector handed to `DirectControl_SetDPadDirection` and then changed in place (`v.y = 1`) makes `DirectControl_IsMoving()` true with ChoredMovement active.
  [ORACLE ep107 BadlandsTownConstruct]
- With no walk boxes (Ep107 BadlandsTownConstruct: `PathAgentGetWalkBoxes(Jesse)` is nil) `WalkBoxesPosOnWalkBoxes` returns (0, 0, 0), so DirectControl sets the player's node to the origin each frame. [EXE 0x72e9d0, 0x72eb02–0x72eb1c]
- A chore mover at weight 1 hides it; a partial weight blends it in, because Mover step 2 re-bases on the moved node.
- With the driving chore at contribution 0.5 the exe puts Jesse at x −9.42 for −18.84.
  [ORACLE ep107 BadlandsTownConstruct climb]
- The Ep107 climb's snaps come from this: [Q-ep107-tower-climb-direction-alias](../../../quirks/Q-ep107-tower-climb-direction-alias.md).

## The Mover's relativeNode [EXE 0x7da840, 0x7daf10]

- `relativeNode` values, and every kind-4 value of a relative resource (mFlags & 0x20000), go to the velocity mixer +0x78, never the absolute one.
- The Mover integrates it first each frame: `anchor.t += node.q · lerp(0, rel.t, w) · dt · scene scale`, with the rotation dropped.
- w is the controller's contribution; the controller's time scale doesn't enter.
- w is not capped at 1, unlike a pose group's weight ([chore-mixing](../chore-mixing.md)): a resource `contribution` curve keyed 0, 1, 1, 0 in smooth mode (3) overshoots to 1.125 between its 1 keys, and the root motion speeds up by that much.
  Ep201 caves, Jesse's `skM1_jesseHoldSwordReady_quickAttackB.chore` (contribution keys 0, 0.0714, 0.9038, 1.0667): his steps over frames 183–197 of the fight are the relativeNode key × the uncapped curve × dt to 5 decimals, about 7 % further in all than at w ≤ 1. [ORACLE s2g1 cw16]
  With more than one entry the shown group's largest weight is the w, as for poses but uncapped. [INF]
- A paused controller, or one under a paused parent, adds nothing.
  [ORACLE ep103 SorenInterior]

## The walk animator [EXE 0x4f05c0]

- The WalkAnimator (MCD 0x4f05c0) follows the motion: it measures the local velocity from the previous position, fades the forward clip in or out over 0.1 s, and advances it at `measured z / clip z` (at least 1.0 in Navigate mode).
- Walk and run share one clip in S1 (`skM1_move_minecraftGMWalkFast.anm`, `relativeNode` z 2.7167282 m/s); only the speed scale, 1.0 or 1.5, differs. [LOCAL]
- setUpAgent registers every agent whose props inherit `module_walk_animator.prop` with the WalkAnimator (SetAgent), with no test of kind or skeleton, so base layers (idle, face, eyes) play in the setup pass for flipbooks, torches, camera drifts and crowd idle managers too. [EXE 0x6e0bd0]
- AgentModules_Setup builds the module components at agent setup, before the Lua setup callbacks; it makes the WalkAnimator through 0x6e0bd0. [EXE 0x56e950]

### The forward's controller state [EXE 0x6db930, 0x6ddbb0, 0x6eda60, 0x6dbc21, 0x5fc2f0, 0x6dbfe7, 0x6dbfef, 0x5fc310]

- The forward is made inactive and never played. [EXE 0x6ddbb0]
  For a chore-valued forward `Chore::Play` (0x6eda60) doesn't play it either. [EXE 0x6eda60]
- Each moving frame Pauses it (0x6dbc21 → 0x5fc2f0: activate when inactive, set paused and a fresh 0x24), then sets its contribution and time. [EXE 0x6dbc21, 0x5fc2f0]
- A fade-out frame changes neither flag.
- At rest, or in a frame in which a chore moved the agent (+0x6c), it gets SetTime(0) and Stop (0x6dbfe7, 0x6dbfef → 0x5fc310: paused and fresh cleared, deactivated). [EXE 0x6dbfe7, 0x6dbfef, 0x5fc310]
- Stop keeps the contribution (+0x1c), so a walk cut short by a chore resumes at that contribution, and `ControllerGetContribution` reads it.
- So Jesse's forward (priority −549, 0.8 s) answers `ControllerIsPlaying` false and `ControllerIsPaused` false standing, true and true walking and while the walk fades out, and false and false again at rest.
  [ORACLE ep101 Backstage free walk]
- `ControllerIsPlaying` (0x74c2a0) is active (bit 0x1000000) or fresh (0x4). [EXE 0x74c2a0]
- `ControllerIsPaused` (0x74c400) is the parent's answer when there is a parent (+0x80), else bit 0x20. [EXE 0x74c400]
- No shipped Lua reads these flags on the forward; DirectControl.lua reads its contribution (`PlaySettleAnimation`). [LOCAL]

### A chore-valued forward [EXE 0x6ddbb0]

- The new controller is the same for an animation and a chore: looping (0x40), at `[0xd892dc]` (−599; −549 after Ver2), with the AnimOrChore's length (0x6e1750: the animation's, else the chore's `mLength`). [EXE 0x6e1750, 0xd892dc]
  The animation is tried first.
- With only `mhChore`, the chore plays by `Chore::Play` on that controller, at that priority, with the WalkAnimator's remap (this+0xc0: Idle Agent Remap, then `default` → owner).
- The velocity source is the `relativeNode` mixer (Symbol 0xdf8c98) of the chore's agent-inst whose chore agent name equals the owner's name. [EXE 0xdf8c98, 0x7dcd30]
  The match (0x7dcd30) is a Symbol compare against the unremapped name; the mixer is on the agent-inst's +0x60 Animation.
  If no agent matches, a console line is printed and there is no velocity.
- The controller has contribution 0 and is named; neither branch calls Play.
- Update (0x6dbcc7) and `AgentGetForwardAnimVelocity` (0x6db7c0) read that value at the controller's time, with its contribution forced to 1.0 (`[0xc2c674]`) and restored. [EXE 0x6dbcc7, 0x6db7c0, 0xc2c674]
  SetTime then drives the chore's resources, so the legs cycle at `measured z / velocity z`.
- A chore's agent-insts link with flags −1 (0x7de3f8 → 0x95fae0), but the forward's controller is paused (Update's 0x5fc2f0), and a paused controller's relativeNode doesn't move the agent. [EXE 0x7de3f8, 0x95fae0, 0x5fc2f0]
  So the forward chore never pushes its owner: DirectControl's AgentSetPos alone moves the player, at the clip's speed.
- With Jesse's `skM1_move_jesseWalkHoldAmulet.chore` forward, W held moves her at exactly 2.717 m/s and she stops the frame W is released.
  [ORACLE ep103 SorenInterior]
- `ChorePlay` of the same chore pushes her at relativeNode × contribution (0.5 → half) whatever its time scale (2, 0.5 and 0 alike); `ControllerPause` stops the push, also while `ControllerSetTime` advances it by hand.
  [ORACLE ep103 SorenInterior ChorePlay]
- Example: Petra's `skM1_move_petraWalkHoldPickAxe.chore` (agents `Petra`, `obj_pickaxeStoneA`) is set by `env_forestStage_cs_competition_21` (resource 18). [LOCAL]
- `AgentGetForwardAnimVelocity` forces the root controller's contribution to 1.0 at 0x6db7f8 and restores it after reading the velocity. [EXE 0x6db7f8]
- The WalkAnimator plays its forward chore with `Chore::Play` alone at 0x6ddfa5, so its controller stays inactive until its first activation runs the attachments. [EXE 0x6ddfa5]
- The forward's controller gets contribution 0 once its velocity source is found. [EXE 0x6de0dd]

### Base layers [EXE 0x6dfca0, 0x6dd2d0, 0x6dd780, 0x6de120]

- Base layer priorities after Ver2: idle −1000, idle face −1001, eyes −548.
- With "Idle Force Start" < 0 the idle starts at a random time with a random time scale in "Idle Scale Range" (0.85–1.15).
- `SetAgent` (0x6dfca0) registers a key callback each for Idle (0x6dd2d0), Idle Face (0x6dd780) and Eyes (0x6de120).
- A new AnimOrChore Kills the old controller and plays the new one at the key's priority with no fade, the idle randomised again; an equal value with a live controller returns.
- A chore can therefore repose a character through its idle: the montage's push-ups set Jesse's `Walk Animation - Idle` to `skM1_idle_jesseReubenOneArmPushUp{Right,Left}Ready.chore`, while `cs_resourceMontage_15`'s own push-up resources are disabled. [EXE]
- An AnimOrChore holding an animation plays that clip on the owner by its own looping controller, linked with the Mover, not as a chore; see [chore](../chore.md) "Animations owned by props".
- `WalkAnimatorUsePrioritiesVer2` switches the base layers to these priorities; Project.lua calls it at boot. [EXE 0x74ea10]
- The WalkAnimator's `SetAgent` runs right after its constructor, in agent setup. [EXE 0x6e0ca4, 0x6dfca0]
- `Idle Agent Remap` is registered before the base-layer keys; a change re-fires them, running layers stay, and later plays take the new map. [EXE 0x6dcde0, 0x6dcf5a, 0x6dd390]

### Hidden agents [EXE 0x6dd3be, 0x4edc34, 0x6dc5c0, 0x7838fa, 0x42c6a0, 0x5fc2d0, 0x5fc310]

- Hidden agents play no base layers: the key callback, after killing a different old controller, checks the agent's hidden flag (+0xb0) and starts nothing for a hidden agent. [EXE 0x6dd3be]
- `Agent::SetVisible`, also called at once by `AgentHide` (0x7838fa), hands the change to the agent's WalkAnimator (0x4edc34 → 0x6dc5c0). [EXE 0x7838fa, 0x4edc34, 0x6dc5c0]
- On hiding, the WalkAnimator Stops (0x5fc310: deactivated, time kept) its three layer controllers (+0x10, +0x14, +0x18). [EXE 0x5fc310]
- On showing, it fires its key callbacks again (0x42c6a0: Eye Look-At targets, then each layer, which now start) and Plays them (0x5fc2d0) from where they stopped. [EXE 0x42c6a0, 0x5fc2d0]
- It also shows or hides `<agent>_shadow`.
- The exe's hidden `group_mobs` has no `adv_newWorld_mobsFall` playing until `AgentHide(false)` starts it, and `AgentHide(true)` stops it again.
  [ORACLE ep105 New World]
- In Ep105's first New World visit the hidden `group_skyblockResidents` has no controllers, so its idle `adv_newWorld_return_amazedCrowd` (the return crowd, and a blocking of the Sheep at (−26.90, 1.01, −21.47), priority −1000) doesn't play.
  The Sheep stays on its own `sheepSwim` idle in the water at (−9.578, −1.243, 0.719).
  The freefall that opens the visit shows no mobs: `group_mobs` is hidden, its `adv_newWorld_mobsFall` idle has no controller, and the mobs stand hidden at the origin at `amb_freeFall_1` 0.03 and 3.03 s.
  [ORACLE ep105 New World first visit]

### The hide is a stop, the show a resume [EXE 0x6dc613–0x6dc687, 0x6dd2d0, 0x6dd38e, 0x6dd398, 0x6dd3be]

- The hide Stops +0x18 (Eyes), +0x10 (Idle) and +0x14 (Idle Face); the show runs the callbacks, then Plays the same three. [EXE 0x6dc613–0x6dc687]
- Axel's `AgentGetWalkAnimatorIdleController` is the same controller object before the hide, while hidden and after the show.
  `ControllerIsPlaying` is false while hidden with the time held; its own contribution stays 1, and `AgentGetControllers` still lists it.
  At the show it plays again from the held time, and the show's frame doesn't advance it (Play's fresh flag); then it advances 1/30 s a frame.
  [ORACLE ep101 Town Fair Axel hidden]
- Nothing is played anew, so the show makes no Location Info capture, no play-time transient keys and no style registration.
- A hidden layer keeps its chore's held transient keys and style keys, because the stop runs no +0x90 list; see [properties](properties.md) "Chore-written values".
- The Idle callback (0x6dd2d0) compares the stored value first: a same-file value returns at once (0x6dd38e), a different one Kills the old controller (0x6dd398) and only then tests the hidden flag (0x6dd3be). [EXE 0x6dd2d0, 0x6dd38e, 0x6dd398, 0x6dd3be]
  So a layer whose key changes while hidden is gone, and the show's callbacks play the new one with a new random start.
  Play on a layer played that way only re-arms its fresh flag.
- With Axel hidden, setting `Walk Animation - Idle` to `skM1_idle_axelHoldsCookie.chore` and back to `skM1_idle_axel.chore` leaves the stopped idle dead and `AgentGetWalkAnimatorIdleController` nil; at the show a new idle starts at 0.0000, since his "Idle Force Start" is 0.
  [ORACLE ep101 Town Fair Axel idle change]
- In Ep102 NetherTransition `dummy_mover_tunnelTiles` is hidden as its Idle key empties, and the key is `adv_theNetherTransition_tunnelTiles.chore` again when the cart exit shows it, so the exe plays the tunnel anew with a random start (0.9714 s at 1.005 speed in one run).
  [ORACLE ep102 NetherTransition cart exit]
- While a mover chore is stopped its agents stand at their base placement.
  In Ep106 "Graveyard Trap", `group_endermites`' idle `adv_creepyGraveyardTrap_endermitePit` (absoluteNode only, 40 mites) moves `obj_endermite04` to (1.414, −30.989, 3.009) at 0.4062 s while shown.
  Hidden, from the next frame it stands at (2.591, −30.989, −0.537), its scene placement, until the show; in the show's frame it is still there, and the next frame it is back on the chore at the held time.
  [ORACLE ep106 Graveyard Trap]
- A stopped base-layer chore that drives other agents stops for all of them: hiding the Ep101 ForestStage `dummy_crowdIdleManager` stops `adv_forestStage_crowdPart1`, which is then not playing in GenericMaleFair09's controllers either (time held at 25.18), and the show resumes it there.
  [ORACLE ep101 ForestStage crowd]
- The hide's three Stops are at 0x6dc613–0x6dc62b and the show's three Plays at 0x6dc66f–0x6dc687, Eyes, Idle, Idle Face in that order. [EXE 0x6dc613–0x6dc62b, 0x6dc66f–0x6dc687]
- The show path of the WalkAnimator's visibility handler fires its key callbacks, then Plays the three layers. [EXE 0x6dc632–0x6dc687]

## The look-at node [EXE 0x6dfa80, 0x6916a0, 0x690710, 0x756800]

- "LookHere" is a skeleton additional node the WalkAnimator find-or-creates at "Look-at Target Node Position" (0, 1.5, 0) under the agent root. [EXE 0x6dfa80, 0x6916a0]
- `AgentGetWorldPos(a, node)` searches the bones, then the additional nodes; a missing node gives nil.
- FindNode (0x690710) compares the joints' Symbols with the name's Symbol, and the bone node it returns is the live, posed one. [EXE 0x690710]
- `AgentGetLookAtPosition` creates the node if it is missing. [EXE 0x756800]

## NavCams [EXE 0x8163f0, 0x815a70]

- Agents whose props inherit module_nav_cam and module_camera get a NavCam at setup.
- Only Track and Time modes do anything in the treehouse.
- cam_nav_treeHouse itself is a Lua pan cam: ReticleCameraControl.lua makes two hidden NavCams (cam_reticleH/V) tracking the H and V chores, and `SyncCamera` copies cam_reticleV's world pose onto it every post-update.
- Track samples the animation for the time that best centres the target in the frustum, then damps toward it with α = Dampen · dt.
- Track returns at once when the scene time scale is ≤ 0.
- `CameraSettle(cam [, b = true])` reads its second argument only when there are exactly two; it sets the NavCam's snap flag to b and, with b, updates the NavCam at once (0x815a50); without a NavCam it does nothing. [EXE 0x7728c0, 0x815a50]
- `CameraGetSettled(cam)` is true for a camera without a NavCam. [EXE 0x7736a0]
- `CameraSetNavTarget(cam, agent)` writes the agent's name to "NavCam - Target Agent" and does nothing when either is missing. [EXE 0x772c70]
- `CameraSetNavTargetOffset` and `CameraSetNavHome(cam, x, y, z)` write three numbers to "NavCam - Target Offset" and "NavCam - Home Position". [EXE 0x772d70, 0x772e90]
- `CameraSetNavMode(cam, name)` writes the mode name (eNone … eAnimation_Pos_ProceduralLookAt) to "NavCam - Mode"; `CameraSetNavResetOnActivate(cam, b)` writes "NavCam - Reset on Activate"; `CameraSetNavChore(cam, chore)` writes the chore handle to "NavCam - Animation". [EXE 0x772fb0, 0x7734b0, 0x773590]
- The NavCam is a component with its own MCD (0x772200), made at agent setup (0x8163f0). [EXE 0x772200, 0x8163f0]
- `NavCam::UpdateAll` moves each active NavCam along its "NavCam - Animation": Time mode plays it at "Animation Time", Track mode solves the time that best centres the target (0x8106e0), and the pose is damped toward the animation's transform at that time (0x8115f0). [EXE 0x815a70, 0x8106e0, 0x8115f0]
- The track solver samples the animation every 0.1 s, keeps the time whose camera has the target nearest its view axis (anywhere, and inside the frustum), then refines around the inside best with a tenth of the step while the step stays above 1e-4. [EXE 0x8106e0]
- Lua may write a NavCam's `NavCam::EnumMode` by value name; the names number from 1 in value order (`eNone` is 1). [EXE 0x5cec32]

### In Minecraft2.exe

- `CameraSettle` (0x1404ad5f0) finds the agent's NavCam and calls 0x14043d130, which stores the snap flag (+0x172) and with true runs the NavCam's update (0x14043d150) at once. [EXE2 0x1404ad5f0, 0x14043d130]
- The NavCam keeps its keys in members that key callbacks set (`MethodOptimizedImpl<NavCam, …>` per key type, registered at setup, 0x14043bdc0), so a Lua write reaches it at the next flush. [EXE2 0x14043bdc0]
- A pan camera's rig (Minecraft2ReticleCameraControl.lua) is made in the camera-change callback of the cut to that camera: the two NavCams are created, given their animation, mode, target, dampen and limits, and the horizontal one attached to the camera's parent.
  At a chore camera cut that callback runs in flush #5, which runs the keys it wrote before the frame's NavCam update ([properties](properties.md) "Key callbacks and flushes"), so both NavCams update in the cut's own frame: with their targets at the origin, each poses at its animation's time 0 (the vertical one 10° below the horizontal on CaveWonders' `cam_chored_move`), and the next frame damps toward the solved times. [ORACLE2 Cave Wonders first chored walk, `$MCSM_DATA/evidence/navcam/oracle/cw1`]
  That first pose lasts: the reticle's proxies are placed from the camera itself each frame, so the vertical NavCam's track keeps the pitch it starts from.
- `ResetThreaded` settles nothing at a cut: the rig's `SetCamera` thread starts the reset before `ReticleCameraControl_ActivateCamera` lists the new camera, so its loop finds no active camera and the reset ends at once, in the exe as in the port. [ORACLE2 Cave Wonders first chored walk]
- A follow camera's player proxy is put each frame, in the reticle's script thread, at `AgentGetWorldPos(player, "NavCam - Target Agent Node")`; a walking player's PathMover moves the node only at the Movers, after the script step and the NavCams, so the proxy and the horizontal NavCam's track follow where the player stood after the last frame ([s2/bindings](../../s2/bindings.md) "Pathing and movers"). [ORACLE2 ep201 Beacon Town - Freewalk]

### The Ep102 ghast-fight pan cam

- `cam_ghastCombat` (Field of View 60, `cam_pan.prop`, `Pan Cam - Keep Agent On Screen` true) sits on `cam_ghastCombat_parent`, which is on Jesse's own node, and takes cam_reticleV's pose every post-update. [LOCAL]
- With the mouse still, the exe holds horizontal pan time 1.0 (its clamp) and vertical about 0.43: camera pitch 19.87°, yaw 26.60°.
  [ORACLE ep102 ghast fight Axel branch]
- A leftward mouse flick of about −0.07 to −0.11 of the width per frame over four frames drives the vertical NavCam to its clamp: the exe pitches up to 25.15°, yaw 25.45°, over about 1 s of game time.
  The framing that results, Jesse's head and bow at the bottom-right corner with the ghast centred, is the exe's own response to that mouse motion.
- The camera follows Jesse's node.

## Triggers

- Triggers test box against box (a sphere reject, then an oriented-box separating-axis test) against their targets, with an inside list.
- The sphere reject skips pairs whose bounding spheres are apart by more than a rounding margin. [EXE 0x9b9330]
- A target already overlapping gets Enter on the first update.
- A destroyed agent leaves every inside list without an Exit.
- A Trigger is made at agent setup for each agent whose props inherit module_trigger. [EXE 0x6d76a0]
- A destroyed agent's own trigger goes with it. [EXE 0x6d74c0]
- A Trigger (`.?AVTrigger@@`, ctor 0x6d75b0) is made at agent setup for agents whose props inherit module_trigger; the frame updates the triggers in creation order (0x6d83a0). [EXE 0x6d75b0, 0x6d83a0]
- The box test against a target (0x6d7d90) updates the inside list first, then runs the callback. [EXE 0x6d7d90]
- Minecraft2.exe tests a disabled trigger's targets too: a target in its inside list leaves it with Exit, as one no longer overlapping does, and none enters until the trigger is enabled again; Ride B's camera pitch trigger (`trigger_chore_golemCamPitch`, Minecraft2Trigger.lua's chore trigger) so stops `cam_combat_wonderlandRideB_pitch.chore` when the snow golem fight's last cutscene disables it, and with it that chore's transient `Walk Animation - Eyes` key (`jesse_lookAt_headNeck.chore`), so Jesse's cutscenes after it play his own `jesse_lookAt_eyes.chore`. [EXE2 0x140396ca8–0x140396d2d, 0x140398c10] [ORACLE2 ep202 Ride B debug start: the trigger disabled at frame 32832 with Jesse inside, its chore killed at 32833, `research/2026-11-20/ep202s/rb_trig.txt`; Jesse's look-at controllers through eatThis_4, `rb_lookctl.txt`]
- The callbacks (0x6d79b0) run a named global function as a new thread: `fn(trigger)` for a named target, `fn(target, trigger)` for any Selectable; an empty name calls `<target>Entered<trigger>()` or `<target>Exited<trigger>()`. [EXE 0x6d79b0]

## Style idles [EXE 0x7ffb40, 0x800ab0, 0x7feff0, 0x61a2d0]

- Agents whose props inherit module_style.prop (every character) have a Style.
- Its keys are "Style Guide"…"Style Guide5" (a `<name>.style` StyleGuide), "Style Idle"…"Style Idle5", "User Idle 1–5" and "Style Idles On".
- A "Style Idle" value is a palette class, `Class(Group)`, a `.chore` or `.anm`, or the name of a property holding one; this is how "User Idle N" works.
- `Style::SetupAgent` gives an agent its Style; with persistent behaviour it registers the key callbacks at setup. [EXE 0x803640, 0x8037cf–0x803e37]
- The persistent-behaviour flags are `[0xe0fcdc]`–`[0xe0fce0]`, one per index, and the manual-control flag is `[0xe0fce1]`. [EXE 0xe0fcdc, 0xe0fce1]
- The Style writes "Style Idles On" into the runtime props (the property write in mode 1). [EXE 0x4024b0]
- The "Style Idles On" key callback re-applies every persistent index when true (`ReapplyAll`) and stops them when false. [EXE 0x802810, 0x7ff660]

### Registration [EXE 0x96e5f0, 0x95fae0, 0x7de43c, 0x95fef1–0x95ff02, 0x95ff81, 0x6ee2fb, 0x7df970, 0x7e09a5–0x7e09b6]

- A chore's values with flag 0x1000 register their controller as the key's owner when it plays; a second owner is refused.
- A "Style Idle" registration sets "Style Idles On" true.
- Its removal (+0x90: a kill, the end) turns "Style Idles On" false.
- In Ep103 TheEndMansion `use_axelAndOlivia`, the looping `bg_theEndMansion_axelAndOlivia_keepAlive` owns Olivia's style idles and is stopped and killed when the dialog exits (the Exchange's stop and kill, 0x96e5f0); her −600 body and mood idles end then and the walk animator's idle shows. [EXE 0x96e5f0]
  [ORACLE ep103 TheEndMansion use_axelAndOlivia]
- A bare `ControllerStop` runs no +0x90 list, and the chore stays registered.
  [ORACLE ep103 transient keys after ControllerStop]
  That its style keys stay registered too is inferred. [INF]
- Nested style values count: AddAnimation (0x95fae0, called at 0x7de43c with the chore agent instance's per-name mixers at +0x60) tests each mixer's flags for 0x1000 (0x95fef1–0x95ff02) and calls `Style::AddController` with the played chore's controller (0x95ff81). [EXE 0x95fae0, 0x7de43c, 0x95fef1–0x95ff02, 0x95ff81]
- A nested chore's per-name mixers enter the parent agent instance as values (0x6ee2fb → 0x7df970), and a mixer created for a value takes its flags but 0x4000 (0x7e09a5–0x7e09b6). [EXE 0x6ee2fb, 0x7df970, 0x7e09a5–0x7e09b6]
  So a "Style Idle" keyed only inside a nested chore registers the top chore exactly like its own.
- This covers every master cut, since the played cut nests the original that holds the keys: 86 Ep101 chores, `cs_treeHouse_1` and the mine's `(9-10) cs_bridgeEscape_8` among them. [LOCAL census]
- It also covers 29 Ep101 chores whose moods sit in a nested chore, such as the credits' `cs_bridgeEscape_26` → `env_wildernessMine_bridgeEscapeFalling2` (Jesse FearX/HappyA/FearA, Petra AngryA/NormalA/HappyA/FearX). [LOCAL census]
- Without nested registration those cutscenes would keep the base `*_face_default` (NormalA) face between their 1.1 s `skM1_<char>_to<Mood>` transitions, which carry the face only for their own window; the shipped game shows Petra's FearX open mouth in the credits. [FOOTAGE ep101 gamezard 1975–2050 s]

### Persistence and apply [EXE 0x5fc7b0, 0x619f76–0x619f93, 0x6172f0, 0xc2d438, 0x5fc660]

- With `StyleIdleUsePersistentBehavior()`, which S1 calls at boot, the values stay in R: "Style Idles On" true re-applies every index from the props; false kills every idle.
- Apply plays the class's group idle as a looping chore at −600, remapping `default` to the agent.
- The same class and group keeps playing.
- A change crossfades over "Style Idle Transition Time" (0.2 s; the group's override when ≥ 0; 0 for an `mInstantChange` class) and kills the old idle at the fade's end.
- With a live previous idle, index 1 plays at the previous priority + 1, and index 2 demotes the previous to −601.
- The new idle starts at the previous one's time (SetTime 0x5fc7b0 with the previous status's controller time, 0x619f76–0x619f93), so the two loops cross-fade in step. [EXE 0x5fc7b0, 0x619f76–0x619f93]
- When its fade ends (0x6172f0) it drops back to −600 (`[0xc2d438]`, SetPriority 0x5fc660) before the old one goes. [EXE 0x6172f0, 0xc2d438, 0x5fc660]
- In `cs_potionOfSwiftness_3`, Gabriel's SurpriseA at 0.768 → WorryA starts at 0.768 at −599 with contribution 0, then rises by 1/12 a frame at 1/60 s; the frame it reaches 1 it is −599 over SurpriseA at −600, and the next frame it is −600 and SurpriseA is gone.
  [ORACLE ep102 SorenInterior cs_potionOfSwiftness_3]
- `StyleIdleUsePersistentBehavior` makes every index persistent, `StyleIdleSetPersistentBehavior(i)` one index (1-based), and `StyleIdleSetManualControl` turns on manual control, which also makes every index persistent. [EXE 0x78beb0, 0x78bee0, 0x78bf30]
- The priority is set at 0x61ab22–0x61ab96 and the crossfade starts at 0x619b60. [EXE 0x61ab22–0x61ab96, 0x619b60]

### Wire format [EXE]

- `StyleGuide` holds a counted list of `ActingPaletteClass` (`mName`, `mAlternateNames`, `mDefaultPaletteGroupID`, `mInstantChange`, counted groups with `mIdle`, `mIdleTransitionTimeOverride`, transitions).
- `ActingOverridablePropOwner` flags 0xBEEFF00D are followed by a u32, and by a PropertySet when it is 0.

## Walk-box and pathing calls

- `WalkBoxesValidatePosition(wb, pos)` answers whether pos is on the boxes. [EXE 0x72ee40]
- `WalkBoxesDisableTri(wb, i [, disable = true])` disables or enables tri i, 0-based. [EXE 0x72ecc0]
- `PathAgentGetWalkBoxes(a)` returns the agent's walk-box handle, or nil. [EXE 0x727fe0]
- `SceneSetWalkBoxes(scene, wbox)` writes the scene agent's "Walk Boxes", whose key callback sets the scene's boxes. [EXE 0x73cb70]
- `PathAgentTo(a, pos)` returns the path controller's table, or nil. [EXE 0x7257f0]
- `PathAgentToAndWait(a, pos)` waits on the path controller's end: arrival, `PathAgentStop` or a new path kills it. [EXE 0x725970]
- `PathAgentSetSpeedScale(a, s)` ignores 0. [EXE 0x7276c0]
- `PathAgentSetMaxPathLength(a, n)` writes the agent's "Max Path Length", read at the next `PathAgentTo`. [EXE 0x727f00]
- `PathAgentGetUsePosition(a, target)` is the target's position plus its world "Use Direction" (default +z), normalised, times the sum of both agents' "Walk Radius". [EXE 0x727790]
- `PathAgentDoesPathReachDestination(a)` answers whether the path's last point lies within 0.01 of the requested end. [EXE 0x728160]

## Walk-box queries

- The closest point in a tri (0x6c1c60) answers whether the point is inside (or one was found) and the point; its inside test allows 1e-5 (the float constant at 0xc46dac). [EXE 0x6c1c60, 0xc46dac]
- FindTri (0x6c56a0) finds the tri containing a point, disabled ones included, the nearest by projection distance, or none. [EXE 0x6c56a0]
- The nearest-point query (0x6c50b0 with height −1) projects vertically onto the usable tris; with another height it is the down-ray (0x6c4bd0) from `p + (0, h, 0)`; tri 0 seeds the best without the disabled check. [EXE 0x6c50b0, 0x6c4bd0]
- The path build (0x6c65b0) is a portal A* over a `std::set` keyed by f, so a node with an equal f is dropped (0x6c8b90), then a line-of-sight prune, not a funnel. [EXE 0x6c65b0, 0x6c8b90]
- The line-of-sight test (0x6c47b0) answers 0 when no portal is crossed, 1 when the line clears every portal and 2 when one blocks it. [EXE 0x6c47b0]
- The prune's step (0x6c5770) gives the next node and the waypoint; its slope test uses the float constant 0.009999 at 0xc4c0e0. [EXE 0x6c5770, 0xc4c0e0]
- The closest point on one segment to another segment is 0x9b7490. [EXE 0x9b7490]
- `SampleAtDist` (0x6e8ed0) walks the segments by distance, clamped; past the end it is the last point. [EXE 0x6e8ed0]
