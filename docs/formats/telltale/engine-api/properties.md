# Properties, key callbacks and chore-written values (GameApp.exe)

How S1's property sets behave under the game's Lua: reads and writes, key callbacks and flushes, an agent's chain of sets, the values chores write into it and how they leave, and key removal.
The frame steps and flushes named here (flush #1 to #6, frame step 9 and 10) are those of [frame](frame.md) "The frame".

## Property sets [EXE 0x42d160, 0x42d460, 0x748210, 0x748450]

- A set has own keys and an ordered parent list; a read searches the own keys, then the parents depth-first.
- Runtime property sets are keyed `<agent>:<scene>`, and `Agent::Find` sees live agents only, so an agent whose scene isn't open is nothing by name. [EXE 0x4985e0, 0x55d910]
- **Writes** (`PropertySet`, `props[k] = v`, `AgentSetProperty`) to a key nothing defines are a no-op; nil is a no-op.
- A write to an existing key makes a **local override**; the parent is untouched.
- A value equal to the **local** value changes nothing.
- `GetKeyInfo(flags 2)` (0x42b150) looks only in the own keys along the write targets and creates the key fresh in the last target (0x42af50). [EXE 0x42b150, 0x42af50]
- `KeyInfo::SetValue` (0x42d160) guards only an existing value, so a write equal to an **inherited** value still creates the local key and fires the key callbacks. [EXE 0x42d160]
  QuickTimeEvent's `mProps["Game Selectable"] = true` on an agent prompt relies on it: ReticleSelection's callback adds the agent.
- **`PropertyCreate(set, key, type[, value])`** takes the type by Symbol (`"int"` is int32); an existing local key keeps its value and type.
- `PropertyMakeLocal` fires the key callbacks with an unchanged value.
- `PropertyClearKeys` deletes the set's callback records.
- `PropertyImport*` **create** missing keys, unlike `PropertySet`.
- `PropertyHasGlobal(set, parent[, recursive])` searches the parents **recursively** unless a third argument is given and false (nil counts as false), and is true when the set is the parent itself. [EXE 0x748ac0, 0x428c30]
  It calls IsMyParent (0x428c30); Button.lua's agent setup (dialog buttons inheriting `ui_button.prop` two levels up) depends on it.
- `PropertyMakeLocal` is `KeyInfo_SetValue` on a fresh key in the write target (0x42d6b0): there is no equality guard, so the key callbacks are queued even for an unchanged value. [EXE 0x42d6b0]
- `PropertyClearKeys` (0x42fbc0) drops every key-callback record of the set. [EXE 0x42fbc0]
- `PropSet_GetKeys` (0x429a30) lists the own keys and, with parents, the parents' too, unique, in unsigned CRC order. [EXE 0x429a30]
- `FindKeyOwner` (0x42ab50) answers the set that holds a key's effective value: the set itself, else its parents depth first. [EXE 0x42ab50]
- `PropertySet::RemoveKey` (0x42c200) first marks the record and notifies the children that inherit the key (0x42ca00: the set's record goes dirty and the set is queued; inheriting children that don't override the key are marked too), then removes the local key. [EXE 0x42c200, 0x42ca00]
- `ResetGame` resets a runtime set by dropping its local keys (0x42e8e0). [EXE 0x42e8e0]
- A released runtime set has every key callback cleared (0x497100). [EXE 0x497100]
- The key-callback test (0x428910) asks for one callback, or with none given, for any callback on the key. [EXE 0x428910]
- `PropertyGetKeyPropertySet(set, key)` returns the first parent, in order, that has the key (that parent's own answer when one of its parents has it too), and the set itself only when no parent has the key. [EXE 0x74af70, 0x42a9c0]
- `PropSet_Import` creates or overwrites the source's own keys in the destination (with a filter, only the filter's keys); with parents, each parent's keys are added where the destination lacks them, then the parent itself is added (only the filter when one is given). [EXE 0x42d9a0]

### Embedded sets

- An embedded PropertySet (a container's element, such as the prefs' DLC map entries) is one object: writes through its handle in one Lua state are there in the next. [LOCAL]
- An embedded PropertySet whose parent handle has no resource name (such as the camera lens sets' `edc3860abf5c8615`) inherits the parent prop's embedded set for the same key. [INF]
- An embedded set's parent handle without a name is an anonymous handle (`PropertySet::GetHandle` 0x428f20): it stands for the inheriting copy of the parent prop's embedded set for the same key, MakeKeyLocal's pattern. [EXE 0x428f20] [INF]

## Key callbacks and flushes [EXE 0x42d460]

- `PropertyAddKeyCallback` resolves a name at registration; duplicates are ignored.
- A write marks the record dirty, and the children that inherit the key.
- A **flush** runs each dirty record's callbacks as new threads with `(key Symbol, value re-read now)`.
- Two writes before a flush give one call.
- The flush runs its queue first in, first out (0x42d460), and a Lua key callback runs as a new thread at once.
- It loops while the queue is not empty, for at most 150 times the queue's length at its start, so the keys a callback writes run their callbacks in the same flush. [EXE 0x42d460–0x42d4a0]
  In Minecraft2.exe a chore camera cut's change callbacks (the scene's "Active Camera" key callbacks, in flush #5) make and set up a pan camera's NavCams, and those NavCams take their animation, mode and target before the frame's NavCam update ([walking](walking.md) "NavCams"). [ORACLE2 Cave Wonders first chored walk]
- The flush counter that every flush (`WaitForCallbacks`) advances is the global [0xdd97bc]. [EXE 0xdd97bc]
- `PropProcessCallbacks(set, 1)` runs the dirty callbacks of the set and of every set that inherits from it within the call: `Scene::RestoreAgent`'s Location Info write (0x49cc0a) reaches the agent props' handler 0x4ebfa0 inside the call. [EXE 0x49cc0a, 0x4ebfa0] [INF reading of flag 1]
- `PropertyHasKeyCallback(set, key [, fn])` with two arguments answers whether the key has any callback at all. [EXE 0x749c00]

## The agent chain [EXE 0x49cd40, 0x4ec410]

- `agent.mProps` X (+0x58, no own keys) → E (the transient embedded set, +0x5c, `AgentGetTransientProperties`) → R (the runtime set "`<agent>:<scene>` Runtime Properties", +0xac, persistent) → S (the scene file's AgentInfo props, `AgentGetSceneProperties`) → the class `.prop` files (`AgentGetClassProperties`, one return value each).
- **X's write target is R**: `agent.mProps[k] = v`, `AgentSetProperty`, `PropertyMakeLocal(agent.mProps, …)` and `PropertyRemove` land in R.
  So `PropertyIsLocal(agent.mProps, k)` is always false, and logic survives scene changes.
- `AgentHide` writes "Runtime: Visible" into R; chores write the agent props through the AnimationManager, equality-guarded.
- `AgentHide(agent, hide, true)` also walks the agent's live node children: a child node of the same agent (a bone) is descended into, a node of another agent gets the same visibility (set and written into its R when it differs) and its own children walked; so an agent attached at run time hides with its parent, and one detached does not. GameApp.exe's AgentHide walks them the same way. [EXE2 0x14049eb90, 0x1400835a0] [EXE 0x783966, 0x4edc90]
  Crafting.lua's highlight outline, attached under its preview mesh by `AgentAttach`, is hidden in the exe by the mode's first `UnhighlightCoord` and again by each placement's, so the table shows no outline under the still pointer but for the roll-on's 24 frames. [ORACLE2 Cave Wonders crafting, probe events: `$MCSM_DATA/evidence/cw2/oracle/p1`]

### Engine key callbacks from agent setup [EXE 0x4ee612–0x4ee683, 0x4ebfa0, 0x6d8de0, 0x4ec9d0, 0x6d8fcc, 0x6b1fd0, 0x6b1210]

- Agent setup registers engine key callbacks on X: "Runtime: Visible" → SetVisible (0x4ee612–0x4ee683), "Scene: Location Info" → re-parent the node and set its local transform (0x4ebfa0).
- They run at a flush like any callback.
- An attachment agent that isn't live makes 0x6d8de0 return no node (its name lookup 0x4ec9d0 fails, 0x6d8fcc).
  Then 0x4ebfa0 detaches the node to the scene root (0x6b1fd0 → 0x6b1210) and sets its local transform to `mInitialLocalTransform`.
- Example: `env_templeHubNight_cs_nowWhat_8` re-attaches `fx_waterBubblesEmitter01` from Axel to "Maya" (not in that scene) at 8.0 s.
  Its persistent "Emitter - Enabled" true (0x5080000) then spawns at the scene origin, not around Axel.

### Attach keys dropped with the movers [EXE 0x569bcd, 0x7df9b1]

- Clip keys that attach to an agent never reach the Location Info callback when the playing resource or chore agent has `mFlags & 1`: the value setup drops 0x400000 values with the movers (see [chore-values](../chore-values.md)).
- Example: `obj_headDragon_skM5_idle_donkeyStandA`'s attach to "Donkey" (in `cs_dragonCostume_12`), so the dragon costume stays on Reuben.
- Ep104's horse riders ("skM5_horse"/"Horse") are the same case.
- Such resources play 0x400000 clips in 1 Ep101 chore, 2 Ep102, 4 Ep103 and 41 Ep104. [LOCAL slice census]

## Chore-written values [EXE 0x95fae0, 0x95ed30, 0x95f5f0]

- Kind-5 values with flag **0x100000 (transient)** are written into E, the others into R.
- When the last controller driving a transient key is removed (+0x90: natural end, Kill, FadeOut completion; not Stop or end-pause), the key is **deleted from E** and R's value shows again.
  For `ControllerStop` see "ControllerStop keeps the keys" below. [ORACLE harness ControllerStop held keys]
- Persistent values stay in R.
- There is no saved original value.
- A mixed contribution ≠ 0 writes the mixer's value verbatim; at 0 the base (R with parents) is written.
- A Lua write during a transient animation lands in R and shows after the removal.
- 2,515 of the slice's 3,811 "Runtime: Visible" tracks are transient, such as Axel's in cs_treeHouse_1's master cut. [LOCAL slice census]
- Clips' own property tracks count too: the dragon costume's persistent "Scene: Location Info" attaches it to Reuben's head.
- The apply compares the chore's mixed value with the destination set's own value, not the resolved one, so a persistent value equal to a transient E key still lands in R. [EXE 0x95ed30, 0x95eee0–0x95ef3c]

### Every transient value of a playing chore holds its E key [EXE 0x95fae0, 0x95ffa5–0x960147, 0x95ed30, 0x95ee97–0x95eede, 0x42c200]

- AddAnimation registers a map +0x44 node for each kind-5 0x100000 value of the chore agent at Play, whatever its block and even with no samples.
  Only keys the agent's props lack are skipped.
- While the value gives nothing (no keys, outside its block, contribution 0), the apply writes the base, R with parents, into E, so E mirrors R and reads don't change.
- The key leaves E only when the chore goes, and that `RemoveKey` fires the key's callbacks.
- Ep105 New World Return: `env_newWorld_return_cs_chickenCrossing_10` has an empty transient "Scene: Location Info" on `obj_crownBenedict`, while its nested clip's persistent keys attach the crown to Isa (8.0 s) and detach it with an identity local transform (18.0 s).
  When the chore ends, the Location Info callback re-applies R's detached identity value and the crown goes to the scene origin, out of the shot, though "Runtime: Visible" is back to R's true.
  [ORACLE ep105 env_newWorld_return_cs_chickenCrossing_10]
- The keys of a nested chore or of a cut of a master cut count from the play of the root chore to its end, also while the cut's own contribution is 0.
  Ep101 `env_townFairHallBackstage_cs_fancyPotion_7` registers a transient "Scene: Location Info" on `obj_bottleIvorBad` in its cut "Grab Bad Potion" (6.43 to 7.28 s of 11.23 s).
  The bottle is at (−19.574, 1.002, 0.282) up to the last frame of the chore, where the cut "restage" places it, and at (−19.217, 1.002, 0.044) from the next frame on, the `mInitialLocalTransform` of the persistent key at 7.33 s in R.
  A `ControllerKill` at 10 s gives the same place. [ORACLE ep101 Backstage cs_fancyPotion_7]
  43 chores of S1 and 10 of S2 have such a key in a cut and not in the chore that plays. [LOCAL]
- AddAnimation skips the transient keys the agent's props don't define (0x95ffc0): they get no E key, no base write and no removal callback. [EXE 0x95ffc0]

### A transient Location Info value first captures the agent's placement into R [EXE 0x960164–0x96026f, 0x4d6b80, 0x6d8ce0, 0x4d6b00]

- When AddAnimation registers a kind-5 0x100000 value keyed "Scene: Location Info", it reads R's Location Info (0x4d6b80, create 1), replaces its transform with the node's local transform (node +0x1c, 0x6d8ce0), keeps R's attachment, and writes it back into R (0x4d6b00).
- So the E key's removal at the chore's end puts the node back where it was when the chore started, unless something wrote R since.
- The capture runs at every play; 0x960164 has no already-held test.
- Ep101 WildernessTile: the portal-room chore `env_wildernessTile_cs_portalRoom_1` (keyless transient Location Info on Jesse) writes Jesse's pose at its start into R, and at its end the removal leaves him there before `cs_nowWhat_1`.
  [ORACLE ep101 WildernessTile env_wildernessTile_cs_portalRoom_1]
- The crown above still goes to the origin: its clip's persistent detach rewrites R after the capture.
- Ep102 `env_magnusCourtyard_timer_chooseBetweenGriefers_2` (transient Location Info on Reuben) played and killed puts Reuben back where he stood, not at his scene-file placement.
  [ORACLE ep102 env_magnusCourtyard_timer_chooseBetweenGriefers_2]
- Ep105 `env_skylandThroneRoomNight_cs_mineCarts_2` replayed after Ivor and Lukas were moved: at its end Ivor, Lukas and Milo go back to those spots, and `obj_mineCart` (transient Location Info + transient absoluteNode) goes back to where it stood before the ride.
  [ORACLE ep105 env_skylandThroneRoomNight_cs_mineCarts_2]
- Ep108 `env_arenaSpleef_amb_gamesBegin_1`: `obj_heartRedstone` shown by `cs_negotiateTerms_15` (visibility only) stays where `cs_negotiateTerms_1`'s absoluteNode left it.
  [ORACLE ep108 env_arenaSpleef_amb_gamesBegin_1]
- Ep105 `adv_skylandTownDestroyed`, `cs_ivorRescue_1` (transient Location Info attaching `obj_bowA_skeleton01` to Skeleton01 with an identity transform at 1.96 s, plus a transient absoluteNode): with only the game's own instance, the bow's local under Skeleton01 is the same before and after the chore, to 0.1 mm.
  [ORACLE ep105 adv_skylandTownDestroyed cs_ivorRescue_1]
  When a second instance of `cs_ivorRescue_1` overlaps the first, the bow ends at identity: its end placement comes from the two instances' overlap.
  [ORACLE ep105 adv_skylandTownDestroyed cs_ivorRescue_1 overlap]

### The held key's removal can send props to the origin

- Ep102 `env_sorenInterior_cs_everyoneArrives_56`: `obj_bottleSplashSlowness` has a keyless transient Location Info, and its nested `skM1_action_ivorThrowsPotionOnGround` clip attaches it to Ivor and detaches it with an identity local transform at 6.8 s (hidden from 6.87 s).
  When the chore ends it goes to (0, 0, 0) and shows (hidden false); the scene origin is far outside the interior, so nothing shows on screen.
  [ORACLE ep102 env_sorenInterior_cs_everyoneArrives_56]

### The capture keeps R's own attachment, not the shown one [EXE 0x960216, 0x4d6b80]

- 0x960216 calls 0x4d6b80 on the set at agent +0xac: R with its scene-props parent, not E.
- When another playing chore holds an attach for the key in E, the node's local transform is relative to that parent, but R keeps its own attachment (usually none).
  So once every chore driving the key is gone, the node lands at that local transform under R's attachment.
- Ep106 CreepyMansionInterior: `bg_creepyMansionInterior_csTorqueDawgDies_linearBlocker04` holds `cam_cutscene` on Jesse when `cs_torqueDawgDies_11` plays (its own transient Location Info, keyed at 1.18 s).
  So cam_cutscene's R becomes (no parent, its Jesse-relative transform), and later the heyShadowLady keepAlive's absolute camera keys place it unattached.
  At `cs_heyShadowLady_2` 1.97 s and `_7` 1.84 s cam_cutscene stands at (−31.497, 1.239, −34.679) with no parent; at `env_jungleFortressNight_cs_doItAgain_5` 0.70 s `cam_jesse_MED` stands at (−3.805, 1.422, 4.930).
  [ORACLE ep106 CreepyMansionInterior cs_torqueDawgDies_11]
- Ep107 `adv_badlandsTown`: `env_badlandsTown_pamaIntro_amb_dodgeTownspeople_1_1` detaches the townspeople from `group_townspeople` and is played again (priority 100) while the first instance still runs.
  When it goes, each townsperson is re-attached to `group_townspeople` at its scene-file local transform (Townsperson07 local (−1.022, 0, −0.891)).
  [ORACLE ep107 adv_badlandsTown amb_dodgeTownspeople_1_1]
- At the switch the three plays each capture (group_townspeople, the node's local), and when the last ends the exe shows that capture for one frame, all hidden.
  At the next frame `amb_dodgeTownspeople_2_1`'s persistent attach puts them at their scene-file locals.
  Both frames are inside one RenderDelay hold, so no image shows them.
  [ORACLE ep107 adv_badlandsTown amb_dodgeTownspeople_2_1 switch frame]
- Ep106 `adv_creepyMansionSwampTile` (the swamp action, no input): through `amb_cemeteryShortcut_1`, `amb_waterfallTrope_1` and `amb_partingTheZombieSea_1`, each played while `freerun_tilingStage*` holds Jesse on `group_freerunJesseRig` in E or right after, Jesse stands where the R-own rule puts him.
  [ORACLE ep106 adv_creepyMansionSwampTile amb_cemeteryShortcut_1]
- Ep105 `adv_jungleFortressNight`: `amb_killZombieAxel_1` holds `fx_smokePuffDeathEmitter` on Zombie20 in E (its key at 1.69 s) while `amb_killSkeletonPetra_1` (its own transient Location Info) plays.
  When both are killed, the emitter is back on **Zombie21**, its scene-file attachment and R's own, at the Zombie20-relative local taken at the second play.
  [ORACLE ep105 adv_jungleFortressNight amb_killZombieAxel_1]
- Ep108 `adv_arenaLavaRace`: while `stageOneLavaPit` holds Ivor on `group_freerunJesseRig`, `cs_tunnelsConverge_4` (its own transient Location Info detaches Ivor) plays and ends.
  Ivor is then unattached, and `bg_arenaLavaRace_tunnelsConverge_blocker`'s transient absoluteNode runs him from (0.746, −0.001, −139.494) in world space.
  [ORACLE ep108 adv_arenaLavaRace cs_tunnelsConverge_4]
- Ep108 `group_competitorsYellow`: `adv_arenaLavaRace_stageTwo_freerun` (transient Location Info to `group_freerunJesseRig`, persistent absoluteNode (5.447, 0, 4.490)) and then `env_arenaLavaRace_action_amb_fightYellowTeam_1` (its own transient Location Info) are played and killed in turn.
  The group ends unattached at (5.447, 0, 4.490) world, for good: R's own (no) attachment with the rig-relative local taken at the second play.
  [ORACLE ep108 adv_arenaLavaRace amb_fightYellowTeam_1]

### One-frame pops at chore switches

- When one transient-Location-Info chore ends and the dialog plays the next, the exe shows the agent for one frame at R's captured value: a rig-relative local taken as a world placement.
- Ep106 swamp action: Jesse shows at (0, 0, 0) when `freerun_tilingStageTwo_1` ends and `amb_intoTheDrink_1` starts, and at the `cs_failEightLeggedFreaks_1`, `cs_failWaterFallTrope_1` and `amb_partingTheZombieSea_1` starts; at (0.272, −0.555, 5.808) at the `amb_waterfallTrope_1` start.
  [ORACLE ep106 adv_creepyMansionSwampTile chore-switch pops]
- When `freerun_tilingStageOne_1` ends and `amb_cemeteryShortcut_1` starts, the pop at (0, 0, 0) comes only after `EnginePostUpdate`: the dialog's kill and play run in `DlgManager::Update` (frame step 10) and the callback in flush #6, so a `Callback_OnPostUpdate` log misses it and a Lua key callback sees it.
  [ORACLE ep106 adv_creepyMansionSwampTile amb_cemeteryShortcut_1 pop]
- Where a pop lands depends on R's last capture, so a debug start and a full playthrough can differ.

### The key leaves E when the controller goes [EXE 0x95f5f0, 0x42c200, 0x5fdc7f, 0x5fdd68, 0x65617a, 0x55aec0, 0x7cb3d0, 0x7ceb50, 0x5fd746, 0x6562bb, 0x42d460]

- A natural end in `PlaybackController::UpdateAll` (frame step 2), a Kill, or a fade-out's end removes the chore agent's held transient keys that no other playing chore registers there and then.
  This runs after the end callbacks (+0x8c, 0x5fdc7f) and before the finish list (+0x90 is where 0x95f5f0 hangs); RemoveKey is 0x42c200.
- Their key callbacks run at the **next flush**.
  [ORACLE ep106 adv_creepyMansionSwampTile key removal timing]
- A natural end calls 0x95f5f0 from 0x5fdd68 ← 0x65617a (step 2), so its callbacks run at flush #1, before the frame's scripts.
- `ControllerKill` from a script thread removes the key at once: `PropertyIsLocal` on the transient set is false on the next line of the thread.
  The callbacks run at the next flush: #3 for a kill in the thread walk, #1 for one between frames.
- The dialog's kill of `freerun_tilingStageOne_1` when it plays `amb_cemeteryShortcut_1` comes from `DlgManager::Update` (0x55aec0 → 0x7cb3d0 → 0x7ceb50 → the node's Lua → Kill 0x5fd746).
  Jesse's Location Info callback then runs in flush #6 (return 0x6562bb), after `EnginePostUpdate` and before the render, so a `Callback_OnPostUpdate` log never sees that frame's pop.
- The flush is first in, first out (0x42d460), so these callbacks run after the ones already queued and before any queued later in the frame.
- Ep101 treehouse montage: when `cs_punchIt_2` (keyed Jesse unattached at the tree) ends, Jesse's R holds the stone-punching blocks (`obj_montageStonePunchingMineForestTreehouseBlocks`, the buildOrder chore's persistent attach, captured with an identity local transform).
  The dialog plays `cs_resourceMontage_1` in frame step 10, so its first values come a frame later, and for that one frame the exe shows Jesse at the blocks' origin (0.001, −97.295, 0.000), under the forest floor.
  The same happens for two frames when `timerCollectathon2-4` ends.
  [ORACLE ep101 adv_forestTreehouse cs_punchIt_2]
- Ep105 SkylandTownDestroyed, end of the swim: when `cs_leapOfFaith_5`'s cut and the chored movement end, the exe leaves Jesse where the swim left him, (−1.472, −3.736, −11.271), for the 18 s until `cs_leapOfFaith_2`'s jump moves him.
  [ORACLE ep105 SkylandTownDestroyed cs_leapOfFaith_5]
- Ep103 SorenPortalRoom: when `amb_helpGabetra_1` gives way to `cs_jumpInPortal_1`, SpiderCave01 stays where it was and SpiderCave02 goes to (−1.076, 0, −10.765).
  [ORACLE ep103 SorenPortalRoom cs_jumpInPortal_1]

### A chore removed after the values gives the Movers nothing [INF] [EXE 0x7dba80]

- A kill from a key callback at flush #5 comes after the frame's chore values but before the frame step 10 Movers, and the Movers mix only live controllers.
- Ep107 `adv_badlandsTownExcavated_attack_items`: its removal re-parents obj_flowerRose to group_selectablesAttackStation at (70.310, 0.159, 14.068), where the exe leaves it.
  [ORACLE ep107 adv_badlandsTownExcavated_attack_items end state]

### ControllerStop keeps the keys [EXE 0x74b740, 0x5fc310, 0x5fd750, 0x5fc6a0, 0x7deb10, 0x5fc2d0]

- `ControllerStop` (0x74b740 → 0x5fc310) clears paused and fresh (0x24) and, when active, calls 0x5fd750(0).
  That clears 0x10, walks 0x5fc6a0 down the children and calls the +0x94 list (0x7deb10's detach); it never calls the +0x90 list.
- Play (0x5fc2d0) calls 0x5fd750(1) when inactive, which reactivates the children and runs +0x94 again.
- So the chore stays registered until it is killed: right after `ControllerStop` the key is still local in E, and `ControllerIsPlaying` is false.
  [ORACLE ep106 adv_creepyMansionSwampTile ControllerStop freerun_tilingStageOne_1]
- At the next frame's apply E takes R's value (the stopped chore gives nothing, contribution 0), so Jesse leaves the free-run rig for R's captured placement and the callback runs with it.
  That is the placement the key's removal would give, so nothing shows the difference.
- `ControllerPlay` on the stopped controller resumes it from its time, with no new capture or play-time key: Jesse is back on `group_freerunJesseRig` at the next frame.
- A second play of the same chore, killed while the first is stopped, leaves the key in E, since the stopped one still registers it.
  Only the stopped controller's `ControllerKill` takes it out (false on the next line, callback at the next flush).
- The stopped controller's 72 chore agents reach 0x95f5f0 only at its kill (from Kill's +0x90 call, return 0x5fd746), never at its stops or the play.
- `ControllerPause` is not a stop: the chore stays active and keeps applying its value at its time (Jesse stays on the rig while paused).

### The resume re-applies ChoreAgent attachments [EXE 0x7df430, 0x7deb10, 0x5fd750, 0x6db490, 0x7df2fb]

- ChoreAgentInst::SetController (0x7df430) hooks 0x7deb10 on the controller's +0x94 list, which 0x5fd750 calls on deactivation and again on activation.
- 0x7deb10 tests the active flag (+0x2f bit 0).
  Active, it sets the WalkAnimator's chore-moved mark for an agent with an absoluteNode mixer (0x6db490) and writes the `mbDoAttach` attachment.
  Inactive, it detaches unless `mbLeaveAttachedWhenComplete` (0x7df2fb).
- Ep101 Town Fair: `ChorePlay("skM1_idle_otisHoldsAxe")` puts `obj_axeStoneA` on Otis's wrist_R at the next frame.
  After `ControllerStop` and a Lua `AgentDetach("obj_axeStoneA")` it stays unattached while stopped; `ControllerPlay` puts it back on Otis's wrist_R at the next frame.
  The write goes through the Location Info callback at the flush, so the same Lua line still reads no parent.
  [ORACLE ep101 TownFair skM1_idle_otisHoldsAxe resume]
- Detached while the chore plays, the axe stays detached, and `ControllerPause` + `ControllerPlay` of the playing chore (already active: no 0x5fd750) don't re-attach it.
- Every S1 ChoreAgent attachment leaves attached (159 in the eight slices, 86 distinct chores: sword, cookie, axe, bow, book, heart and horse holds), so the stop's detach never runs. [LOCAL slice census]

### Where S1 stops chores without killing them [EXE 0x6dc613–0x6dc687, 0x8115f0, 0x811ca7, 0x815910, 0x815b1c, 0x814d29, 0x6dbfef, 0x61266c, 0x63d0d1, 0x9c7b2e, 0x5fc310, 0x617f2b, 0x7d4024, 0x95ec13, 0x96e61c, 0x9e39a2, 0x9e4086]

- Lua `ControllerStop` is used only by the menus. [LOCAL Menu_EpisodeSelect.lua, Menu_Stats.lua]
- `Menu_EpisodeSelect.lua` stops the arrows' WalkAnimator idles at a slide and gives them `ControllerSetTime(…, 0)` + `ControllerPlay` at `SlideComplete`.
  It also stops the diorama's `ui_diorama_episode<n>Show` chore, which is never resumed or killed.
- `Menu_Stats.lua` stops the stats cube's rotation chore two frames after playing it.
- The one `ForestChasm_ControllerStopFreerun` call (Ep104 env_forestChasm) is in a script node whose visibility is `false`, and it names no defined function. [LOCAL]
- The arrows are also hidden and shown around the slide (`Menu_EpisodeSelect_HideArrows`), and a hidden agent's base layers stop and play again at the show (0x6dc613–0x6dc687).
  So the idles restart from 0 at `SlideComplete`: the right arrow's idle is stopped, its time held at 1.033, through the transition, and plays from 0 at `SlideComplete`. [EXE]
- The episode select's `AgentGetWalkAnimatorIdleController` on the hidden left arrow (episode 1) finds the stopped idle, so its `ControllerPlay` runs it while hidden.
- Engine-side stops without a kill: the NavCam's controller (0x8115f0 mode 1, 0x811ca7, 0x815910/0x815b1c when the camera is inactive, stopped at creation 0x814d29).
- The WalkAnimator's forward is stopped (0x6dbfef) after its SetTime, every frame the agent rests.
- The hidden base layers above are stopped and resumed at the show.
- Some controllers are stopped as they are made (0x61266c, 0x63d0d1, 0x9c7b2e).
- Every other Stop (0x5fc310) caller kills right after (0x617f2b, 0x7d4024, 0x95ec13, 0x96e61c; the dialog's Exchange, 0x9e39a2…0x9e4086), so the +0x90 list runs there anyway.

### A played chore's transient keys become E's own at once [EXE 0x960157, 0x42d6b0, 0x4a9660, 0x960164, 0x42d160]

- AddAnimation (0x960157) calls MakeKeyLocal 0x42d6b0 on E (agent +0x5c via 0x4a9660) for each kind-5 0x100000 value, then for "Scene: Location Info" the capture into R (0x960164).
- 0x42d6b0 copies the inherited value into a fresh local key through `KeyInfo::SetValue` 0x42d160, with no equality test.
- So right after `ChorePlay` returns, `PropertyIsLocal(AgentGetTransientProperties(a), key)` is true for each such key the agent's props define (false before).
  [ORACLE harness PropertyIsLocal after ChorePlay]
- Keys another playing chore already holds stay as they are and get no callback.
- The key holds the value E inherited from R **before** the capture, and its key callbacks run at the next flush with that value, changed or not.
- Then the chore's first apply writes its own value, with callbacks at flush #5 if it differs.
- Ep106 swamp, `freerun_tilingStageOne_1` played twice from a script thread with Jesse moved between: at the second play the flush puts Jesse at the first play's capture (−36.475, 0, −217.092), not where he stood; then the capture makes that his R.
  [ORACLE ep106 adv_creepyMansionSwampTile freerun_tilingStageOne_1 replay]
- Ep102 MagnusInterior (Axel branch), `cs_magnusFight_1` forced: at the next flush the "Runtime: Visible" callbacks of MaleGriefer05, MaleGriefer06 and FemaleGriefer06 run with `true` (unchanged, they were visible).
  Then the chore's own `false` on group_grieferB/C/D at flush #5 hides every griefer, and they show again after the chore.
  [ORACLE ep102 MagnusInterior cs_magnusFight_1]
- Ep105 JungleFortressNight opening: the play's callback puts Jesse at R's stale value (0.819, −116.263, −1.721) in flush #6, the next frame's apply at (14.388, 0.210, 13.248), then his Mover back to (−5.416, 0, 41.452).
  [ORACLE ep105 JungleFortressNight opening]
- Ep106 swamp `cs_Enter_1` forced: the play makes Bat_child05's visibility local in E.
  At the next frame group_bats01 is shown (the chore's value) and with it Bat_child05, although its own visibility is false; it is hidden again 822 frames later and stays hidden after the chore.
  [ORACLE ep106 adv_creepyMansionSwampTile cs_Enter_1]
- Ep104 forestChasm: after `cs_setupStageThreeFreeRun_1` and `adv_forestChasm_endermenHangingOut` the Endermen are shown and move with the free run.
  [ORACLE ep104 forestChasm cs_setupStageThreeFreeRun_1]
- Ep105 SkylandTownDestroyed: `amb_timerHelpGuard_1`'s play shows Spider02 at (0, −11.98, 0), Spider03, Spider05 and obj_bowA_skeleton.
  [ORACLE ep105 SkylandTownDestroyed amb_timerHelpGuard_1]

### Camera-change callbacks follow every Active Camera change [EXE 0x49b52c–0x49b583]

- With a chore's removal and the next chore's play-time key, the scene agent's Active Camera falls back to R (the Lua layer's camera) at the play and comes back to the chore camera with its first value.
- The exe runs the camera-change callbacks both times.
- Ep105 skylandTown: `cs_theInn_16` killed and `cs_theInn_17` played; CameraLens.lua applies theInn_17's 85 mm lens and the FOV is 28.558 five frames after the play.
  [ORACLE ep105 skylandTown cs_theInn_17]

### Order of the agents [EXE 0x95f1b0, 0x960530, 0x6323c0, 0x632570, 0x4edb90, 0x7838e9]

- Every agent's setup makes one AnimationManager, which its constructor appends to a global list (tail 0xdd596c, head 0xdd5968). [EXE 0xdd596c, 0xdd5968]
- The frame's apply (0x960530, frame step 9) walks that list from the head, so the agents' values are written, and their key callbacks queued for flush #5, in agent **creation** order (the scene file's order within a scene), not in the chore's agent order.
- Removal at +0x90 is different: AddAnimation hooks 0x95f5f0 onto the controller's +0x90 list once per chore agent at Play.
  That list (a circular list appended at the tail, 0x632570) is called head first (0x6323c0), so a killed chore's keys leave E in the **chore's** agent order.
- Breakpoints on Agent::SetVisible 0x4edb90 and AgentHide's hidden test 0x7838e9 show both orders in Ep102 NetherTransition (w/Axel).
  When `adv_theNetherTransition_tunnelTiles` starts, the SetVisible callbacks of its E writes come in scene order (`meshesA` #2, `fx_fireBlockFlames` #211, then `01`–`05` #215–222), while the nested `bg_theNetherTransition_tunnelTileVisibility` lists them 05…01 then the plain one.
  At its kill they come in the chore's order (`trackXXLA`, `trackXXLB`, `tunnelXXLA`, `tunnelXXLAA`, `lavaGroundB`, `lavaGroundA`, then Group.lua on `group_netherTrainTile`).
  [ORACLE ep102 adv_theNetherTransition tunnelTiles]
  [ORACLE ep102 adv_theNetherTransition tunnelTiles kill order]
- Why it shows: in the frame the tunnel chore starts, `obj_tunnelXXLTheNetherTransitionB` (scene #141) gets "Runtime: Visible" false in E and `group_netherTrainTile` (#142) gets "Group - Visible" true.
  In creation order the SetVisible(false) callback runs first and Group.lua's AgentHide(false) second: AgentHide shows the agent at once and writes R, which E masks, so the tunnel piece stays visible to the end of the chore.
  When the dialog node then sets "Group - Visible" false, Group.lua's AgentHide(true) finds it visible and writes R false, hiding it for good.
  In the chore's order, the closing AgentHide(true) would find it already hidden and write nothing, and the chore's removal would show it from R (true) for the rest of the scene.

### Mover values follow the same flag [EXE 0x7da840, 0x7da99a, 0x7daf10, 0x7daad0]

- A kind-4 transient (0x100000) `absoluteNode` goes to the Mover's mixer +0x74 (0x7da840 at 0x7da99a) and is mixed over the anchor for the frame only; when its chore ends the node returns to the anchor.
  See [chore-values](../chore-values.md) for transient movers.
- Persistent ones move the anchor and stay.
- A Location Info attach or any other external move of the node re-bases the anchor (the Mover's step 2, 0x7daf10), so a released transient attach that keeps the world transform leaves the agent where the cut put it.

## PropertyRemove [EXE 0x748010, 0x42c200, 0x42c234–0x42c2b4]

- `PropertyRemove` (binding 0x748010) is `PropertySet::RemoveKey` (0x42c200) on the set.
- RemoveKey hands itself on to the write target (+0x4c) whenever there is one (0x42c234–0x42c2b4), so the key goes from the last set along the write targets.
- Like any removal, it runs the key callbacks of the sets that now inherit the key, with the inherited value.
- Example: `env_townFairHallBackstage`'s `use_switch` script node removes `kIdleAnim` from Axel, Lukas, Olivia, Petra and Reuben (`AgentGetProperties`), which their `logic_freeWalk` logic node set to the "investigate" idles.
  The WalkAnimator's Idle callback then kills the investigate idle and plays the class idle again.
- `AgentRemovePropertyKeyValues(a, setA [, setB])` removes from the agent's props (its runtime set R) the keys of setB (setA unless exactly three arguments; parents included) that setA has; extra arguments are ignored, and nothing happens when setA is the agent's own props. [EXE 0x784420]
