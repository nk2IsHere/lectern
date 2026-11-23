# Combat, movement, struggles and QTEs

The S1 engine calls behind combat and scripted movement (facing, turning, physics movers, controller fades, controller lists), and those behind struggles, QTEs and the montage.

## Facing and turning [EXE 0x783af0, 0x6b1c80, 0x677d10, 0x726130, 0x725c60, 0x787e90]

- `AgentFacePos(a, pos)` (0x783af0) is `Node::FacePoint` (0x6b1c80): pos into the parent's frame, minus the local position, eps-normalised, then `Quaternion::SetDirection` (0x677d10) replaces the local rotation. [EXE 0x783af0, 0x6b1c80, 0x677d10]
  The result is a full look, pitch included, roll 0.
- SetDirection keeps the identity unless |dir| is in [0.99999899, 1.00000095], so facing one's own position resets the rotation.
- `PathAgentFaceAgent(a, b)` (0x726130) and `PathAgentFacePos` (0x725c60) first zero the target's y in a's own frame, then call FacePoint. [EXE 0x726130, 0x725c60]
- `AgentTurnTowards(a, degPerSec, pos)` (0x787e90) returns done: it takes one frame's step `deg·0.0174532924 × frame dt` (unscaled) toward `atan2(x, z)` of pos in a's frame. [EXE 0x787e90]
  Within a step it turns the whole angle and returns true, else it turns ±step and returns false.
  The yaw post-multiplies the local rotation.
  Callers loop it once per frame.
- SetDirection's band [0.99999899, 1.00000095] is two float constants of the exe. [EXE 0xc43f98, 0xc46db0]

## Physics movers [EXE 0x71e490, 0x71e5c0, 0x6431f0, 0x643760, 0x71f940, 0x642cd0, 0x642fd0]

- `PhysicsMoveAgentToByTime/BySpeed(a, pos, time|speed, applyToNode, gravity)` (0x71e490 / 0x71e5c0 → 0x6431f0 / 0x643760) and `PhysicsStopMovingAgent(a [, fireDone])` (0x71f940 → 0x642cd0) work on a per-agent ObjData that is also a Periodic, prepended, so the newest runs first.
- MoveTo always stops the agent's current move first; within 1e-8 (squared) of the target it ends there.
- BySpeed uses `T = |Δ|/speed` and does nothing at all, not even the stop, at distance 0.
- The start is the node's local position, and the target is taken in the same frame.
- `v = Δ/T`; with gravity `a.y = −9.8` and `v.y = Δy/T + 4.9·T`.
- Update (0x642fd0) adds `(GetTotalTime − last) × S` to the elapsed time, S being the agent's scene time scale. [EXE 0x642fd0]
- When the elapsed time reaches T the mover is done without a last write, so it stops one step short of the target.
- Otherwise it writes `start + v·t + ½·a·t²` to the local position when applyToNode is set.
- A done mover fires the done-moving callbacks at the end of each update it gets (0x6431cf–0x6431e4); one in the moving list then goes in that frame's sweep, one outside it stays until it is stopped or replaced ("The moving list and StopMovingAgent"). [EXE 0x6431cf–0x6431e4]
- A destroyed agent's mover goes with its node.

### The moving list and StopMovingAgent [EXE 0x642cd0, 0x642f7f, 0x6432fe, 0x419a80] [EXE2 0x140341e00, 0x1403422d0, 0x1403413fe, 0x140343110]

- MoveTo stops the agent, then takes the mover its node already has, or makes one; only a new mover joins the moving list (and the Periodics), so a reused one is set up again in place, outside the list if it was out. [EXE 0x6432fe] [EXE2 0x1403413fe]
- StopMovingAgent looks for the agent's index in the moving list and does nothing when it is not there.
  Otherwise it destroys the mover its node has (firing the done-moving callbacks first when asked), then removes the list entry at that index.
- The mover's destructor stops its agent again, which (the ObjData already gone from the node) removes the agent's entry; the outer stop then removes the entry at the same index once more: the next agent's, or the last one's when the agent was last. [EXE 0x642f7f] [EXE2 0x1403422d0, 0x140343110]
  That agent's mover runs on to its end, and no stop reaches it, nor a MoveTo's stop: its mover is reused outside the list.
- A sweep walks the moving list from its end and destroys the mover of each listed agent whose mover is done, whose destructor's stop takes that agent's entry out (one entry). [EXE 0x642ac0] [EXE2 0x140342af0]
  GameApp.exe does the same: of three agents moved in order, the first one's finished mover has fired its done-moving callback once and left the list 20 frames on. [ORACLE ep102 boot, Wine: `research/2026-11-21/ep203b/s1physprobe.txt`]
  Ep102's Nether transition ghast fight depends on it: CombatGhastAI.lua's done-moving callback yields, then hides the fireball and marks it terminated. After a fireball swatted back reaches the ghast, GameApp.exe calls it once and the ghast's next fireball flies shown and live; a done mover that kept firing would hide that next fireball as soon as it is shot (the port's play before this rule, which never reached Jesse's "Time to move, buddy!"). [ORACLE ep102 "Ghast Fight w/Olivia", each fireball swatted back within 4 m: `research/2026-11-21/ep203b/s1fight.txt`, `s1fight.lua`]
  In Minecraft2.exe a 0.5 m move's mover is gone (`PhysicsGetMovingAgentPos` reads 0) from the scripts of the frame after its last update, and with three agents moved in order the first one's finished mover is no longer in the list 20 frames on. [ORACLE2 debug menu: `research/2026-11-21/ep203b/physprobe3.txt`, `physprobe4.txt`]
- `PhysicsMoveAgent` (S2) stops the agent and takes or makes its mover the same way. [EXE2 0x140341bb0, 0x140341c5e]
- In Minecraft2.exe, four leaps started in one frame and stopped in that order 11 frames later: the first and third stop, the second and fourth run to their ends; a mover so freed and set up again by a later MoveTo is not stopped either. [ORACLE2 debug menu: `research/2026-11-21/ep203b/physprobe.txt`, `physprobe2.txt`]
- Ep203's hallway spider fight meets it: a spider whose entry an earlier stop took out leaps at Jesse, hits him, and `EndLeap`'s stop leaves its leap running to its end, into the next exchange of blows. [ORACLE2 ep203 Prison Hallway, the maze's first spider fight: `research/2026-11-21/ep203b/trace.lua`, `phys.lua`]
- The mover's constructor (0x642730) makes an ObjData of type 0x644640 on the agent's node, found by the name Symbol at 0xdd47e8 that other ObjData lookups use too. [EXE 0x642730, 0x644640, 0xdd47e8]
- The agents with a mover are in one global `DCArray<Ptr<Agent>>`. [EXE 0xdd8cc0]
- MoveTo's 1e-8 threshold is the float constant at 0xc3cf30. [EXE 0xc3cf30]

### Done-moving callbacks [EXE 0x71e310, 0x6326a0, 0x642c70, 0x6323c0, 0x442940, 0xdd8cbc, 0x512b40, 0x642d5c]

- `PhysicsSetDoneMovingCallback(name)` appends `lua_tolstring(arg 1)` ("" when not a string) to one global Callbacks list (0xdd8cbc), with no duplicate check; the list is never cleared. [EXE 0x71e310, 0x6326a0, 0x6323c0, 0x442940, 0xdd8cbc]
- 0x642c70 calls them in insertion order with the agent's name. [EXE 0x642c70]
- Each is a LUAFunction call, so a new script thread resumed at once (0x512b40), and the callback may Yield. [EXE 0x512b40]
- `PhysicsStopMovingAgent(a, true)` fires them before it stops a mover. [EXE 0x642d5c]
- Ep101 never registers one; Ep102's CombatGhastAI.lua registers `CombatGhast_FireballFinishedMoving`, which hides a spent fireball, on every ghast's init. [LOCAL CombatGhastAI.lua]

## Controllers [EXE]

- `ControllerFadeIn(c, t [, eased])` (0x74b9d0 → 0x5fd080): with t > 0 and a non-zero effective contribution (+0x1c), the contribution restarts at 0 and fades back to that value, not to 1. [EXE 0x74b9d0, 0x5fd080]
  At t = 0 the contribution is set to 0 and fades are cancelled.
  Whatever t, the controller is then activated, fresh and unpaused.
- `ControllerSetTimePercent(c, p)` sets the time to length × p in float32. [EXE 0x74cd60, 0x5fca50]

### A played chore's time against the frame [EXE 0x5fdc61]

- `Play` leaves the controller fresh, and the next `PlaybackController::UpdateAll` only clears that flag, so a chore played in frame N reads time 0 through frame N+1 and dt·k at frame N+1+k. [EXE 0x5fdc61]
  [ORACLE ep101 treehouse opening]
- The treehouse opening plays the master cut `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` at t = 0.05 (frame 3) at a fixed 1/60 s, so its time is t − 0.0667. [LOCAL]
- At the same master-cut time the cutscene camera `cam_cutsceneChore` (position, rotation, Field of View 34.3472) has the chore's mover value to 1e-4 at 0.95, 2.45, 6.95, 8.45 and 10.0 s, so the opening's crane has no time or height offset. [LOCAL]
  [ORACLE ep101 treehouse opening camera]
- The public footage's mismatch at the crane is the footage's own frame timing. [FOOTAGE ep101 treehouse opening]

### A chore dies with any agent it plays on [EXE 0x95f260, 0x95ebf0, 0x5fc310, 0x5fd710, 0x7df780]

- An agent's destruction destroys its AnimationManager (0x95f260 → 0x95ebf0), which Stops (0x5fc310) and Kills (0x5fd710) every controller in it. [EXE 0x95f260, 0x95ebf0, 0x5fc310, 0x5fd710]
- `Chore::Play` puts each playing chore's own controller there for every chore agent (see `AgentGetControllers` below).
- So a scene's close kills each chore that has one of its agents, a paused one included.
- AspectRatio.lua's `ChorePlayOnAgent("ui_menu_aspectRatio.chore", "ui_menuPause")`, paused at the screen's aspect, goes with each pause menu. [LOCAL AspectRatio.lua]
- It holds for the agents a chore found when it was played: CreateAgents (0x7df780) binds the agents there are then, and an agent made later under one of its agent names doesn't get the chore's controller. [EXE 0x7df780]
- Ep101's `env_townFairDestroyed_cs_petraStruggle_1` names `ui_struggle_*` agents that the struggle's UI scene adds after the cut starts, so closing that scene leaves the cut playing.
- `env_wildernessTile_use_portal_1`, played while `ui_panicMeter` is open, is killed by `SceneRemove("ui_panicMeter")`: `ControllerGetLength` is nil two frames later, at 0.30 of 2.83 s.
  [ORACLE ep101 wildernessTile use_portal_1]
- In the chase PanicMeter.lua closes that scene 1.3 s before the use chore's end. [LOCAL PanicMeter.lua]

### `AgentGetControllers` [EXE 0x7888f0]

- `AgentGetControllers(a)` (0x7888f0) returns the AnimationManager's controllers, a `std::set` and so in pointer order, 1-based; `{}` without a manager. [EXE 0x7888f0]
- `Chore::Play` adds the chore's own controller to every chore agent's manager, an agent with no resources in the chore included, not the per-resource controllers.
  [ORACLE ep108 adv_arenaLavaRace_action_triggerChoreJumpIntoHole]
- With agents `qte` (one resource) and `trigger_choreFreerun_tunnelTwoIntoTheHole` (none), both return exactly the ChorePlay controller.
- Ep108's lava race kills that trigger chore through this list in `cs_outOfRunway`.
- Nested chores' controllers are in no manager, and clips are.
  [ORACLE ep106 adv_creepyMansionSwampTile freerun_tilingStageOne]
- During `freerun_tilingStageOne` Jesse lists exactly `jesse_eyes_default` (−548), `jesse_face_default` (−1001), `adv_jesseRunNoMove` (−1000, the WalkAnimator's idle) and the freerun's one controller.
  `group_freerunJesseRig`, `cam_freerun`, `qte_freeRun` and the scene agent list the freerun's controller (the scene agent also its sky chore), and none of them lists the cut's nested file chore (priority 1) or the stage's nested `skM1_jesse_to*`, `*_blink` or `walkSpreadOut` chores.
  Each zombie and skeleton also lists its controllers with no chore: the WalkAnimator's forward clip (−549, stopped or paused when it doesn't walk) and its animation idle (−1000).
- In the Ep101 treehouse montage Reuben, Axel, Olivia and the dragon costume parts list theirs the same way; `obj_headDragon` gets nothing from `adv_forestTreehouse_reubenInTreehouseIdle.chore`, which names it only in its nested `skM5_idle_reubenStandA_dragonAttached`.
  [ORACLE ep101 treehouse montage]
- A remapped play goes to the agent the remap names: `ChorePlay("jesse_face_default.chore", 100, "Jesse", "ZombieA02")` is on ZombieA02, while `ChorePlayOnAgent("adv_jesseRunNoMove.chore", "ZombieA03")`, whose chore has no `default` agent, stays on Jesse.
  [ORACLE ep106 adv_creepyMansionSwampTile remapped plays]
- The only shipped Lua that reads the list is the lava race's trigger kill; `ReticleCameraControl.lua`'s use is inside `IsToolBuild()`. [LOCAL]
- An agent's destruction ends the same set, so a nested-only agent ends nothing.

### `ControllerGetChore` [EXE 0x74dee0, 0x6eda60, 0x6ec000, 0x770610]

- `ControllerGetChore(c)` (0x74dee0) returns the chore object `Chore::Play` attached to the controller (the controller's object list, the ChoreInst's chore). [EXE 0x74dee0]
- That is the file's master cut when it has one (0x6eda60 → 0x6ec000; see [chore](../chore.md) "Master cuts"): an embedded chore whose `ResourceGetName` is nil, whose `ChoreGetBaseChore` (0x770610) is the file and `ChoreGetMasterCut` itself, and whose `ChoreGetLength` and `ChoreGetAgents` are the cut's. [EXE 0x6eda60, 0x6ec000, 0x770610]
  [ORACLE ep106 env_creepyMansionSwampTile_action_freerun_tilingStageOne_1]
- For that Ep106 chore the name is nil, the base is the file, the length is 8 (the file's is 10) and `#ChoreGetAgents` is 71 (the cut's 72 agents in a 0-based table; the file has 63); replaying the base plays the cut again.
  Ep101 `env_forestTreehouse_cs_resourceMontage_11` behaves the same.
- Without a master cut it answers the file's handle, which is the same Lua table as a property's handle of the file: `ControllerGetChore(scrubber.mScrubController) == mProps["Chore Scrubber - Chore"]` and `rawequal` are both true for `collectaton1_1`.
  [ORACLE ep101 collectaton1_1]
- So ChoreScrubber.lua's `ControllerGetChore(agent.mScrubController) ~= chore` always holds for a scrubber chore with a cut (Ep101 `choreScrubber_punchThatTree_2`, `collectaton2-4_1`), and each OnEnabled restarts the scrub controller. [LOCAL ChoreScrubber.lua]
- The engine's own plays carry names too: style idles, `*_face_default`/`*_eyes_default`, base-layer and WalkAnimator chores.

### `ChoreGetBlockingKeysTable` [EXE 0x76d640, 0x6f4e50]

- `ChoreGetBlockingKeysTable(chore, agent)` (0x76d640) finds the chore agent (none → nil) and the resource `"<agent> blocking"` (0x6f4e50, by Symbol among all the chore's resources), which is created empty when missing. [EXE 0x76d640, 0x6f4e50]
- Each kind-4 `KeyframedValue<Transform>` gives one table of 9 numbers per key: time, tangent, translation xyz, rotation xyzw.
- Indices run from 1 and continue across tables; all the tables are returned, or nil when no number was pushed.

## Cursor, camera and enemies [EXE]

- `AgentIsUnderCursor(a)` (0x77ce00 → 0x6551f0 → 0x81af90) hit-tests a's Selectable at cursor 0's pixel through its scene's camera, with no hidden test; the Lua checks `AgentIsHidden` itself. [EXE 0x77ce00, 0x6551f0, 0x81af90]
- `CameraGetWorldPosFromLogicalScreenPos(cam, pos, depth)` (0x7738d0 → 0x5f8b20) raises the depth to the near clip, with no own-depth-below-0.001 rule here; without a Camera it returns (0, 0, 0). [EXE 0x7738d0, 0x5f8b20]
- Enemy death functions get the agent's name: Combat.lua's local `RunFunction(func, agent)` runs `DoString(func .. "(\"" .. AgentGetName(agent) .. "\")")` on a new thread. [LOCAL Combat.lua]
- The shipped `ZombieDeath(agentName)` (CombatZombieAI.lua from minecraft_107) indexes that string (`agentName.mProps[...]`, bytecode line 147). [LOCAL CombatZombieAI.lua]
  The string metatable is stock, so it raises "attempt to index field 'mProps' (a nil value)" before `ChorePlayOnAgent("skM1_action_zombieDies.chore")`, and in the shipped game that chore never plays.
- What the player sees is the Death Dialog (the `cs_zombieDeathBlow*` cutscenes: the swing, the smoke puff, the zombie hidden); `Combat_DoDeath` runs that dialog itself, and its own thread sets `Combat Enemy - Enabled` false 0.75 s later. [LOCAL] [FOOTAGE ep101 gamezard 1630–1652 s]
- `AgentIsUnderCursor` takes the Selectable from the global list and hit-tests it through 0x655430, with no scene or occlusion test either. [EXE 0x655430]

## Struggles, QTEs and the end of a slice [EXE]

- QuickTimeEvent.lua's `ThrottleInput` ignores input for 0.6 s after a success (`mInputTime = GetTotalTime() + 0.5`, then 0.1 s), so a prompt shown again inside that window can't be won. [LOCAL QuickTimeEvent.lua]
- `ChoreGetPropertyKeysAsStrings(chore, agent, property)` (0x76ced0) finds the chore agent by name; its property resource is the resource named like the agent, and it takes the first control whose name is the property. [EXE 0x76ced0]
  For each key it returns `time, tangent mode, ToString(value)` at 3i+1…3i+3.
  It returns nil when there are no keys, or no such agent, resource or control.
  Bools stringify as `True`/`False`. [INF]
  The Lua passes the master cut.
- `SceneRestoreAllAgents(scene)` (0x73b000 → 0x49ccd0) is `AgentRestore(agent, 0x0fffffff)` (`Scene::RestoreAgent` 0x49ca00) for every agent of the scene. [EXE 0x73b000, 0x49ccd0, 0x49ca00]
- `AgentGetChildren` (0x77f4e0) lists a skeletal agent itself once per root joint, after its attached children. [EXE 0x77f4e0]
  The root bone nodes hang under the agent's node and are owned by it.
  This is inferred from `QuickTimeEvent_UI`, which calls `ipairs(AgentGetChildren(<skinned arrow>))` with no nil check. [INF]
- `Scene::RestoreAgent`'s mask bit 1 restores the agent's scene Location Info and transform, bit 2 its start visibility; `AgentRestore(agent, n)` passes mask 1 for n ≤ 1, else 2, and no n means all bits. [EXE 0x49ca00]
- The restore puts an agent Lua made back at the transform its scene Location Info holds, the one `SceneCaptureAgentInfo` last captured: attached, captured, then turned 45° and moved, a restore takes it back to the captured rotation and place and keeps its parent. [ORACLE2 ep203 Prison Maze - Return, `$MCSM_DATA/evidence/anim9/oracle/rs`]
  `QTE_UI_Init` runs once per QTE agent's setup (twice on the maze return's frame 49), and `AgentCreate` returns the live arrows the second time, so that run captures their turns (`ui_quicktimeEventInWorld_arrowRight` (0, 90, 0)), and the `AgentRestore` of each prompt's show keeps them. [ORACLE2 ep203 Prison Maze - Return, `anim9/oracle/qi`]
- An agent Lua made has the scene Location Info its `AgentCreate` gave it (the given transform, no attachment) until `SceneCaptureAgentInfo` writes another, so restoring it drops an attachment Lua made since: in Minecraft2.exe the light composer's look dummies, attached to their characters in `EngineOnSceneOpenFinished`, are unattached the next frame by BeaconTownTwisted.lua's scene init (`AgentRestore(agent, 1)` over every agent of the scene, acts 2 and 3), and stay at the origin. The composer then reads a yaw of 0 for every character there, and each rig's yaw is its zone's rotation alone. An agent made and attached outside a scene open keeps its parent. [ORACLE2 ep205b attA2, oaC, rigA3: `$MCSM_DATA/evidence/ep205b/oracle`]

### The montage cannot fail [LOCAL]

- The long waits with no input are the exchange chores' master-cut lengths: 60, 60, 30 and 45.6 s.
- Mashing finishes a struggle early, through `Struggle - Dialog End`.
- This needs `ui_struggle.scene`, because `Struggle.lua` waits for `ui_struggle_mashProgressFill`.

### Leaving the treehouse [LOCAL]

- The treehouse leaves through `LoadScript("ForestStage.lua")` → `SceneOpen("adv_forestStage")`, which opens the next scene after the exe's close-all.
