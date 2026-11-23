# Scenes, controllers and cameras

How the exe opens, adds, sets up and draws scenes, how playback controllers start, end, fade, scale and carry sound volume, and how a scene's camera layer works.

## Scenes [EXE 0x4a3590, 0x4a32a0]

### Open, add and remove

- `SceneOpen(name, fn, arg)` fills a single pending slot (last wins) with a code string: `"<name>()"` with one argument, `fn .. '("' .. arg .. '")'` with three, `fn()` with two.
- At a scene change the runtime property sets are released, which also clears the `ui_overlay` fade. [EXE 0x497100]
- `SceneAdd` queues (first code wins; an empty code with one argument).
- `SceneRemove` queues.
- Processing happens at frame step 5.
- A pending open runs RemoveAll: every dialog is stopped without its finished callbacks, and every scene is closed, its agents' tables dead.
- Then it activates the scene: agents are created, the active list is sorted by "Scene Render Priority" ascending, then agent setup (0x4ee940) runs.
- Then it runs the code as a thread, then `EngineOnSceneOpenFinished` as a thread, then clears the slot, so a SceneOpen issued meanwhile is dropped.
- The add loop re-reads its queue; re-adding an active scene re-runs its code.
- `SceneIsActive` is false until the scene is processed.
- `SceneGetBottomScene` is the first active scene that isn't hidden.
- `SceneGetActiveSceneNames()` without `true` repeats the head's name (an exe bug).
- `SceneDeleteAgent(scene, name)` takes a string or number name (an agent table is "", which matches nothing), finds the AgentInfo by name Symbol, destroys its agent and removes the info at once. [EXE 0x73b3f0]
- `SceneCaptureAgentInfo(scene, agent [, which])` truncates which and honours only 1 or 2 (otherwise the mask is 0x0fffffff); mask & 1 writes the scene props' "Scene: Location Info" as the runtime Location Info with the node's current local transform, mask & 2 writes "Scene: Start Visibility" as the current visibility; it is the inverse of AgentRestore. [EXE 0x73e380, 0x49c670]
- `SceneSetAgentStartPosition(scene, name, x, y, z)` sets the position of the named AgentInfo's scene-props Location Info; the agent does not move until a restore. [EXE 0x73bbf0, 0x6d8d20]
- `SceneFind` (0x73b8c0) returns the Handle<Scene> of a loaded scene, active or not, else nil. [EXE 0x73b8c0]
- `SceneGetActiveSceneNames` is at 0x73b0a0. [EXE 0x73b0a0]
- A pending open's RemoveAll is `Scene_RemoveAll` (0x49bf00). [EXE 0x49bf00]
- `SceneOpen` and `SceneAdd` build their code string at 0x73ccc0. [EXE 0x73ccc0]
- `SceneDeleteAgent`'s deferred-delete flush (0x49a041–0x49a082) destroys the info's live agent and removes the info from its scene. [EXE 0x49a041–0x49a082]
- At a scene change, the runtime props R of a transient agent, or of an agent of an "Exclude From Save Games" scene, lose their keys and key callbacks, so the agent made again later starts from its scene data. [EXE 0x497100, 0x49712a, 0x4971f6–0x497205, 0x49737b]
- An agent's transient props E die with the agent. [EXE 0x4eca40]
- R's third clear case is an R with one own key, "Runtime: Visible" equal to "Scene: Start Visibility", whose parents are already gone. [EXE 0x497100]

### Agent setup order [EXE 0x4ecbb0, 0x4ecc99–0x4eccca, 0x4ee940, 0x4ee96b, 0x4ee9c6–0x4eeb1c, 0x6561d0]

- Agent setup (0x4ee940) runs per agent the setup callbacks as main pcalls and the Location Info attach, then a full property flush.
  It returns at once on an empty queue.
- Every new agent goes to the tail of one queue (0xdd5464: head 0xdd5468, tail 0xdd546c, links +0x10 / +0x14).
- 0x4ee940 sets the queue up head first, so a scene's agents are set up in the order `Scene_Activate` creates them: the scene agent, then the scene's AgentInfo list in file order.
  The setup loop's per-agent points 0x4ee997 and 0x4ee9d9 see Ep107 Town Excavated Dawn's `Townsperson01`, `03`, `04`, `02`, … in the order the .scene lists them. [EXE 0x4ee997, 0x4ee9d9]
  [ORACLE ep107 TownExcavatedDawn]
- An agent made while a pass runs is queued, not set up then: the nested 0x4ee940 returns at once on the busy flag 0xdf5170, and the running pass reaches it after the agents queued before it.
  Example: GenerateLookAtTargets makes `obj_lookAt<Name>` and `…Eyes` from the WalkAnimator's `Eye Look-At Properties` callback with Lua `AgentCreate`; in Dawn all 36 `obj_lookAtTownsperson<n>(Eyes)` are set up after the last scene agent.
  [ORACLE ep107 TownExcavatedDawn]
- The loop reads an agent's successor before setting it up, so agents made during the last queued agent's setup wait for the next pass: the frame's own call at step 9 (0x6561d0), or the next activation.
- The agent exists (findable by name) from its creation, before its setup, and `AgentAttach` (0x4ed470) moves its node at once. [EXE 0x4ed470]
  The exe's first active Dawn frame already has every `obj_lookAtTownsperson<n>` held at (0, 1.7979, 1.5) under its owner by the owner's face chore.
  [ORACLE ep107 TownExcavatedDawn]
- Agent setup's return on an empty queue, with no flush, is at 0x4ee980. [EXE 0x4ee980]
- `AgentModules_Setup` makes an agent's module components (Footsteps2, then the WalkAnimator, triggers, NavCams, styles, Text2) before the Lua setup callbacks run. [EXE 0x56e950, 0x56ea89, 0x805810]

### A scene whose scene agent starts hidden is hidden from its activation [EXE 0x4edb90, 0x4995a0, 0x4941d0, 0x4ec54c]

- `Agent::SetVisible` (0x4edb90) writes the agent's +0xb0 only on a change and, for the scene agent (0x4995a0), the scene's hidden flag +0x31 (0x4941d0).
- The agent's "Runtime: Visible" comes from "Scene: Start Visibility" (0x4ec54c), and the setup's flush runs SetVisible with it.
  [ORACLE ep106 PreviouslyOn]
- S1's start-hidden scene agents are those of `logic.scene`, `ui_bgMusic_menuPause.scene`, `ui_fryingPan`, `ui_popupNetwork` and `ui_popupNetworkBig`. [LOCAL]
  Menu_Pause_StartBGMusic shows `ui_bgMusic_menuPause` with `SceneHide(scene, false)` once it is active.
- So `logic.scene` is never the bottom scene, even where it is activated before the 3D scene.
- In a new game of Ep102–108, PreviouslyOn opens the recap scene (render priority 1), Logic.lua adds `logic.scene` (0), and SceneLoader adds each Ep10x copy (0) after it.
  The exe's active list is then `logic.scene(h), adv_previouslyOn<copy>, adv_previouslyOnMC10x, ui…`, with the copy as the bottom scene.
  [ORACLE ep106 PreviouslyOn]
- The copy's cutscene chores name the original scene (`adv_orderHallTreasureRoom.scene`), which binds to the copy's scene agent through CreateAgents' bottom-scene fallback, so their "Active Camera" (`cam_flintSteel_attached`) is the copy's camera.
- An agent starts visible (+0xb0 clear); SetVisible on the scene agent hides its scene through 0x4edc50. [EXE 0x4edc50, 0x4941d0]

### Drawing [EXE 0x482ba0, 0x4828b0, 0x485370]

- Every active scene that isn't hidden makes a scene record, with its camera from `Scene::GetCamera` and its "Scene Render Layer".
- The records are insertion-sorted by layer, then render priority, then activation.
- A record without a camera is skipped. [EXE 0x48539a]
- The loop is scene-major, each record drawn with its own camera.
- Only the first record gets the GBuffer, glow and post chain (the record index is tested at 0x4854fb); later ones draw over it. [EXE 0x4854fb]
- Several 3D scenes can be drawn at once.
  Ep102's recap keeps `adv_previouslyOnMC102` (layer 1: only the hidden Narrator and `cam_previouslyOn`) open while SceneLoader adds an Ep101 copy (layer 0, priority 0).
  So the copy is drawn first with its own (chore) camera, and the recap scene over it, after the UI scenes of layer 0.

### LoadScript and resets [EXE 0x55e260, 0x518130]

- LoadScript pends a reset run at the next ScriptManager update: `InputMapperDeactivateAll()`, the engine's Lua refs dropped, every thread killed, a new state, `_engine.lua`, `_system.lua`, `loaded = false`, then the script on the main state.
- A LoadScript issued meanwhile waits a frame.
- A ResetGame or LoadGame tears down at frame step 10 (SaveLoadManager::Update 0x55e260 → ScriptManager_Shutdown 0x518130) and runs its script at step 11 of the same frame, so no input dispatch (step 6) ever runs with no Lua state open.
- How input maps survive the reset: see [input](input.md).

## Controllers [EXE 0x5fdc00]

### Start, end, kill and stop

- The Lua `ChorePlay` binding is 0x76bd30. [EXE 0x76bd30]
- A fresh controller (after Play, Pause or FadeIn) is only cleared by the next UpdateAll, so a chore played in frame N first advances in N+2 and shows t = 0 meanwhile.
- Past its length the controller reaches its end; the next UpdateAll fires the end callbacks, deactivates it unless paused, and sets it finished.
  End-paused controllers finish too, holding their pose.
- `Kill` fires the end callbacks synchronously, and again on a second kill.
- `ControllerStop` deactivates with no end callbacks (waiters stay stuck) and without the removal.
  The chore keeps its place in the AnimationManager, with its held transient keys and its style keys, until it is killed.
  `ControllerPlay` resumes it with its children (0x5fc2d0), re-applying its ChoreAgent attachments (0x7deb10 on the activation). [EXE 0x5fc2d0, 0x7deb10]
  [ORACLE harness]
  See [properties](properties.md) "Chore-written values".
- `ControllerFadeOut(c, t[, eased])` completes into an end; with `t ≤ 0` it finishes at once and releases no waiter.
- A controller with a length below 1e-4 is killed by its first update.
- `FadeIn(t)` with t > 0 restarts the contribution at 0 and fades it to the controller's target; t ≤ 0 leaves it. [EXE 0x5fd080]
- `ControllerIsPlaying` is active or fresh.
- `ChorePlay(c)` plays at priority 100 and `ChorePlay(c, nil)` at 0; remap pairs follow at 3, 5, ….
  It never loops and isn't bound to a scene until `ControllerSetScene`, which scales its dt by the scene's time scale.
- A controller's `additive` mix is 1 − `additive(t)` (0x5fc500). [EXE 0x5fc500]
- The controller's time-scale factor S is its root's bound scene's time scale, 1 when unbound (0x5fcf30; the root holds the scene at +0x7c). [EXE 0x5fcf30]
- A controller's contribution is its own times its parent's (0x5fdb4e), 0 once stopped. [EXE 0x5fdb4e]
- Callback lists: end callbacks at +0x8c, activation and deactivation at +0x94, kill/finish (the removal, where AddAnimation hooks 0x95f5f0) at +0x90, fade completion at +0x98; children are listed at +0x84. [EXE]
- `ControllerPause` (0x74b630) leaves the controller active, paused and fresh (flags 0x24). [EXE 0x74b630]
- `FadeIn(t)` with t > 0 restarts the weight at 0 and fades it to 1 at 0x5fd0b0. [EXE 0x5fd0b0]
- Stopping a controller (0x5fd2d0) deactivates it, zeroes its contribution and stops its children; the exe runs the +0x94 deactivation list before the removal. [EXE 0x5fd2d0]
- `Update` (0x5fd790) runs only for an active, unpaused, self-timed controller; a paused controller that reaches its end takes flags 0x28 (0x5fd92f). [EXE 0x5fd790, 0x5fd92f]
- At the end UpdateAll fires the end callbacks, then deactivates and finishes unless paused, finished either way (0x5fdc74–0x5fdca0); the play-frame flag is cleared at 0x5fdc61. [EXE 0x5fdc74–0x5fdca0, 0x5fdc61]

### Scene time scale [EXE 0x494be0]

- `SceneSetTimeScale` and `SceneGetTimeScale` are Lua helpers over the scene agent's "Scene Time Scale"; its key callback (0x494be0) stores the scale on the scene at the next flush.
- A controller advances by `timeScale × dt × S`, with S from the scene its root is bound to (1 if unbound).
- `Chore::Play` binds an unbound root to the first found chore agent's scene; `ControllerSetScene` overwrites it.
- Threads, `Sleep`, `GetFrameTime`, the DlgManager and linear fades are not scaled; the dialog freezes because its Exchange controller does.
- Sound channels pause below S = 0.01.
- `AnimationManager::AddAnimation` binds an unbound root controller to its agent's scene, so an animation a base layer plays on the agent itself follows that scene's time scale. [EXE 0x95fae0, 0x95fb2b]

### QTE slow motion [LOCAL QuickTimeEvent.lua]

- When a QTE prompt starts, `PlayerSucks()` holds and the player's scene is at scale 1, `UpdateTimeScale` eases the scene toward 0.9 at 0.17 per second.
  `PlayerSucks()` holds when every QTE agent has "QTE - Player Can Suck" and no timed buttons, and either `GetFrameTime() > 0.034` or the failure count in project_qte.prop is ≥ 3.
- A success, the prompt's end or a death sets the target to 1, which ends the easing loop (`while target ~= -1 and target ~= 1`) without restoring the scale.
- The scene keeps the value reached for the rest of that scene: a later QTE does not ease it again (it requires scale 1), the pause restores the paused value, and only `bReset` or a fresh scene sets 1 again.
- The exe running at 47–94 ms frames plays NetherTransition at about 0.9 after the ghast fight.
  [ORACLE ep102 adv_theNetherTransition]
- The prompt starts in the frame a chore key sets "QTE - Showing Next Prompt" (ShowNextPrompt), often the first frame of the QTE's timer exchange.
  So `GetFrameTime()` there is the wall time of the frame that started that exchange (the previous dialog's end, the exchange's chore start, its agents' idles).
- Only the first prompt with the scene at 1 can slow it.
- ExecuteAction's PlayerSucks calls (button tolerance) never change the scale.

### SoundPlayEventByName [EXE 0x774540, 0x773d10, 0x773b20]

- `SoundPlayEventByName(name [, volume = 1 [, f = 0 [, agent]]])` (0x774540 → 0x773d10 → 0x773b20) makes a SoundEventName from the string and plays it once.
- The volume comes from argument 2 (default 1.0, the float at 0xc2c674). [EXE 0xc2c674]
- Argument 3 is a float (default 0, use untraced). [INF]
- The emitter is argument 4's agent, else the topmost scene that isn't hidden (0x4949e0). [EXE 0x4949e0]
- It returns the event's playback controller, or nil.
- The FMOD path is the name with `event:` in front; the exe holds the string `event:`.
- Ep107's BadlandsTownExcavated.lua plays `"/107/107 SFX/08_badlandsTownExcavated/VR_Migrate_UIOverlay"` and `VR_invalid_UIOverlay` this way; no earlier S1 script calls it. [LOCAL BadlandsTownExcavated.lua]

### Sound volume [EXE 0x5fc8e0, 0x5fc5c0, 0x5fe162]

- `ControllerSetSoundVolume(c, v)` stores the controller's own volume at +0x50; nil gives 0.
- The effective volume (+0x24) is the own volume × the parent's +0x24.
- A set pushes it down the child tree (0x5fc5c0 stops at a child that is unchanged), and parenting a controller recomputes it (0x5fe162), so it always equals that product.
- Chore sound and voice channels multiply it into their volume (see [sound-runtime](../sound-runtime.md) "Volume").
- It is not the contribution, so a muted controller still poses its agents.

### Dialog_TransitionToTime [LOCAL GameDialog.lua]

- `Dialog_TransitionToTime` (GameDialog.lua) is how a QTE's "On Success Jump To Next Marker" (QuickTimeEvent.lua's JumpToNextMarker) moves the dialog's exchange chore forward.
- It `ChorePlay`s the same chore again as a pose-holding clone: contribution 0, then 1 after a Yield; `ControllerSetSoundVolume(clone, 0)`; priority one below the original.
- The original jumps to the marker and fades in over `QTE - Marker Transition Time`.
- Each frame the clone follows the original's time at contribution 0.001, until the original ends and the clone is killed.
- So a two-prompt death blow such as `cs_zombieDeathBlow1` (Wilderness, prompts ↑ then →) starts `env_wilderness_cs_zombieDeathBlow1_2.chore` three times: once for the dialog and once per clone.
- Only the dialog's own controller is heard, because each clone's sound volume is 0.
- A clone's channels start at volume 0 (the start volume is never dropped; see [sound-runtime](../sound-runtime.md) "A channel starts with its volume"), also short one-shots the clone enters near their end.
  [ORACLE harness]
- The clone shows through while the original fades in, and its own keys keep playing: when it crosses a stepped blocking key (Ep103 `amb_fightCreepers2_1` resource 7 at 13.2225) the agent jumps under the fading original.
  [ORACLE ep103 Soren Grinder]
- When the clone is released after `Sleep(fadeTime)` (time set to the original's, contribution 0.001, priority 0), the pose changes in one frame (`amb_helpOlivia2_1`: Jesse rises into view).
  [ORACLE ep103 Soren Grinder]

### A marker close to the chore's end shows the prompt twice [ORACLE ep102 adv_theNetherTransition]

- The clone holds the original's earlier time at contribution 1 while the thread sleeps through the fade (`Sleep(fadeTime)`).
- When the original reaches its end inside that sleep, the clone is the only chore left driving the QTE agent.
  Its "QTE - Showing Next Prompt" is still true (before the marker), so the value goes back to true and ShowNextPrompt shows the prompt again.
- The kill after the sleep sets it false, and since the new prompt was not answered, ExecuteFailure plays the fail chore.
- Ep102 `env_theNetherTransition_timer_runJesseRun_1` (length 2.4 s, marker 2.279 s, jump to 2.029 s: 0.37 s left against a 0.5 s fade) does this.
  The `ChorePlay` log reads ui_action_arrowCurvedShow → ui_action_arrowCurvedSucceed with the clone's `ChorePlay` in the same tick → ui_action_arrowCurvedShow again 108 ticks later → ui_action_arrowCurvedFail 24 ticks after that.
  [ORACLE ep102 env_theNetherTransition_timer_runJesseRun_1]
- The other markers in Ep101/102 leave more than the fade after the jump (Magnus courtyard dashAxel: original and clone end in the same frame), so only runJesseRun shows it in those episodes. [LOCAL]

## Cameras [EXE 0x49b8c0, 0x49b9e0, 0x49be60, 0x49adb0]

- Each scene has a Lua camera layer, front = top.
- `CameraPush` pushes a camera that isn't already on top; `CameraPop` removes it anywhere; `CameraActivate` makes the layer exactly it.
- A change of the current camera fires the scene's `SceneAddOnCameraChangeCallback` names inside the call: resolved at fire time, run as main pcalls, given the new camera's name.
- With no camera left nothing fires.
- `CameraActivate` raises the render-skip counter to at least 1, so the frame it is called in is not drawn. [EXE 0x7724bb]
- Popping a scene's last camera leaves an empty layer, which fires no camera-change callbacks. [EXE 0x49ae5d]

### The Chore camera layer [EXE 0x7df780, 0x49b2e0, 0x7dd88c] [LOCAL]

- The "Chore" layer exists while a playing chore includes the scene agent (an agent instance bound to it); it is pushed through 0x7df780 → 0x49b2e0.
- A chore agent named another scene's `<name>.scene` binds to the bottom scene's agent when that scene isn't loaded (CreateAgents 0x7dd88c), and pushes the layer too.
  Ep102's netherAxel chores name `adv_magnusCourtyard.scene` and play in adv_theNetherTransition.
- The chore's "Active Camera" sets its camera, and an empty value clears it.
- When the layer goes, that frame's render is skipped (render-skip 1), so a handoff between chores never shows the Lua camera for a frame.
- Its add fires the camera-change callbacks: 0x49b2e0 calls the scene agent's "Active Camera" key callbacks (0x42d5d0) at 0x49b52c–0x49b583 whenever a layer named "Chore" is added or referenced again. [EXE 0x49b52c–0x49b583, 0x42d5d0]
  So on the frame a chore with the scene agent is played, the scene's `SceneAddOnCameraChangeCallback` names run with the current camera, changed or not.
- In Minecraft2.exe these callbacks do not run inside the play: entering CaveWonders' crafting, where Camera.lua's camera-change callback plays the scene's camera idle chore (`adv_caveWonders_camCraftingTable.chore`, with the scene agent's "Active Camera") through `SetCamIdle`, starts that chore twice in the frame and stops, as callbacks run after the play (the second play's callback finds its camera already the last one); called back from inside each play, the callback plays it again before it records the camera, down to Lua's C stack limit. [ORACLE2 Cave Wonders crafting]
  The port runs S2's at the next callback flush of the frame; where exactly the exe runs them is not traced. [INF]
- In Minecraft2.exe the layer's add runs them only when no other playing chore holds the layer, and the scene agent's "Active Camera" runs them as it changes: a chore's removal clears the value, which runs them with the camera then drawn, changed or not, before a chore played after it in the frame adds the layer again; the next chore's first value sets it, which runs them again though the drawn camera stays the same; one chore's value giving way to another's naming the same camera runs nothing. [ORACLE2 ep202 Wonderland Hub: "Active Camera" and the callbacks logged each frame, `data/evidence/ep202x/oracle/hubrd5`]
  - The cut from `cs_icyCavern_13` to `_19` runs them twice in its frame (the value cleared, the layer added) and once the next (`cam_jesse_OTS`); the cut to `cs_noOffense_12`, on `cam_cutsceneChore` before and after, twice in its frame and once more the next, so CameraCutDetector.lua's `RenderDelay(4)` holds the picture a frame longer.
  - `cs_noOffense_8`, played while `bg_radarRambles_1` holds the scene agent and names the same camera, runs none.
  - The port checks a scene's camera at the callback flush after a chore with its agent is removed, and at each frame's camera check compares the layer's own camera as well as the drawn one.
- In a free-walk use (Navigate.lua: path, `PathAgentFacePos`, `Game_UseAgent` → the use chore), `CameraLensInternal_OnCameraActivate(cam_nav_treeHouse)` runs in the use frame, and its `RenderDelay(1)` keeps that frame from being drawn.
  In that frame Jesse has turned to face the object, but the use chore's placement and camera apply only from the next frame.
  The exe's frames hold the last walking frame through the cut (treehouse chest: six identical frames).
  [ORACLE ep101 treehouse chest]
- Its removal skips the render of the frame it happens in, however late in the frame: removing the "Chore" layer sets the skip counter to max(1, …), whatever camera it held; only the camera-change callbacks wait on its having held the current one. [EXE 0x49b782–0x49b7d0] [EXE2 0x1400c9103–0x1400c919b]
  - Minecraft2.exe's fight frames show it: in Ep202 Ride B's snow golem fight Jesse's hit reaction (`skM1_jesseHoldSwordReady_hitReactionNoMover.chore`, whose third agent is `audio.scene`) is the last chore holding audio.scene's layer, and the frame it ends is never rendered (the chore agent's end 0x14052fd1c → 0x1400c918d, then the render path's skip at 0x1401278ee), nine times in the first try. [ORACLE2 ep202 Ride B: `data/evidence/s2old3/golem/w1`, gdb on the counter's writers]
  - GameApp.exe does the same: `sfx_TTGselect.chore`, whose `ui_accountLinking.scene` agent binds to the Mansion Lab's scene agent, played at 1/30 s holds no camera (the scene stays on `cam_nav_records`), and the frame it ends runs 0x49b7c3 with the camera test false and raises the counter to 1. [ORACLE ep103 Mansion Lab: gdb at 0x49b7c3, `data/evidence/corpusdbg/exe-layer-skip`]
  The layer goes with the chore's removal from the agent, wherever in the update that falls.
  So a chore that a dialog node ends during the dialog update (step 19, after the Movers and the camera checks) still keeps that frame from being drawn.
- The layer is refcounted: each playing chore with the scene agent references it, and the chore agent instance's end pops it. [EXE 0x7de9d0, 0x49b5c0]
- The layer's camera is the text after ':' in the scene agent's "Active Camera" (`<chore>:<camera>`); an empty value or an unknown camera clears it, and the Lua layer shows. [EXE 0x49fb20]
