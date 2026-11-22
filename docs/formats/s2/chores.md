# S2 chores: controller time, chore sounds and style idles

What Minecraft2.exe's chore playback does differently from GameApp.exe's on the treasure room's path.
The port keeps these behind `ChoreEngine.minecraft2` and the S2 session's style code ([s2](../../areas/s2.md)); S1's rules are in [chore](../telltale/chore.md) and [sound-runtime](../telltale/sound-runtime.md).

## The controller's time [EXE2 0x1401248a0]

- `PlaybackController::Update` steps the time in float: `time += dt · timeScale · sceneScale` as two `mulss` and an `addss` on the float at +0x30. [EXE2 0x1401249b2–0x1401249bc]
- A looping controller wraps by subtracting its length while the time is past it (adding it while below 0 for a negative time scale), in float, not by a remainder. [EXE2 0x1401249f0–0x140124a3f]
- The controller time read in the exe at the Style Idle changes equals float accumulation of the fixed dt from the chore's start to the last bit (0.0333333: 2.39999771 after 72 steps, 29.0330048 after 871). [ORACLE2 ep201 Treasure Room Intro, research/2026-11-03/s2c2/treasure-stylelog.txt]
- So a block or key that falls within the float error of a frame boundary lands on the exe's frame only with float time: Lukas's line 386232342 (block 24.43321 s) starts at step 734, not 733, because float time reaches 24.4333 there only on the later step. [ORACLE2 ep201 Treasure Room Intro]

## Chore sounds [ORACLE2 ep201 Treasure Room Intro]

- A chore's voice line starts its `Langs/Character 2D` channel in the frame its subtitle opens, when the LanguageRes's own contribution turns positive, not at its block's first frame.
  Every LanguageRes in the treasure room's intro keys its contribution from 0 to 1 over 1e-4 s at its block start, so the two differ only when a frame lands inside that step: line 386232342's block starts at 24.43321 s and its contribution reaches 1 at 24.43331 s; float time is 24.43330 on step 733, and voice and subtitle start on step 734.
- A line also waits until a millisecond of its block has passed: lines whose block starts 0.45 ms and 0.72 ms before a frame (386232546 in `cs_thanksGuys_20`, 386232556 in `cs_Enter_7`) sound a frame after their subtitle on every branch that plays them, one 1.08 ms before it (`cs_thanksGuys_12`) with it. [ORACLE2 ep201 Treasure Room branches] [INF: a start position in whole milliseconds]
- Chore sound events (`sfx_punch_touch_poke_light_cloth_5`, `imp_Body_Hits_02`) start in their block's first frame, as in S1, whatever their resource's contribution: `cs_thanksGuys_19`'s door slide (resource 174, block 5.059–6.625 s, contribution 0 until 6.073 s) starts in the frame its block begins. [ORACLE2 ep201 Treasure Room branches]
- The block counts as begun only once the time is past its start: a block at 0 s does not start at the chore's first update (time 0) but a frame later (`cs_thanksGuys_19`'s stepped stone door at its start). [ORACLE2 ep201 Treasure Room branches]

## The controller pass [EXE2 0x140123cf0, 0x1401248a0, 0x1404c7740, 0x1404871d0]

- `PlaybackController::UpdateAll` (0x140123cf0) walks the global controller list (0x1410b92f8, linked at +0x28) once: a fresh controller (flag 4) only has the flag cleared, one that reached its end (flag 8) fires its callbacks (+0xb8) and stops (unless paused at the end, 0x20), any other is updated (0x1401248a0); a second walk only follows when one was deleted.
- `Update` steps the time and, past the length, sets the end flag (8, or 0x28 with end-pause), so the callbacks fire on the next frame's pass, as in S1.
- `ControllerWait` (0x1404c7740) puts the thread's resume on those callbacks (0x1404871d0) when the controller is active, so a waiting thread resumes inside the pass, nested.
- The walk follows the list as it grows: a chore the resumed thread plays is appended and reached in the same walk, which clears its fresh flag, so it advances from the next frame on, a frame earlier than a walk over the list as it was.
  `DialogChoices.lua`'s timer (`ui_dialog_timer`, played after `ChorePlayAndWait(ui_dialog_mouseShow)` returns) reaches its length, and the timed-out choice its default, one frame before such a walk would. [ORACLE2 ep201 Treasure Room, the first choice's timeout]

## Additive weights [ORACLE2 ep201 Treasure Room Intro, cam_cutsceneChore]

- An additive rotation at weight w is slerp(identity, q, w) by the slerp's own formula, q·sin(wθ)/sin θ plus the identity's share (θ the half-angle of q), not by axis and angle.
- The camera's drift (`adv_everywhere_camDriftMoCap.chore`, `cam_cutscene_driftMocap_add.anm` at contribution 0.1) shows it: the exe's camera rotation is the cutscene key's (the S1 Catmull-Rom rules of [chore-values](../telltale/chore-values.md)) times slerp(identity, drift, 0.1), with the drift sampled at the cutscene chore's time less a frame, within 1e-9 over cs_Enter_1 3.17–4.17 s.
- The nested chore's mix scales the drift by 0.1 and the camera's mix takes that at weight 1; through axis and angle that second step divides a tiny vector by √(1 − w²) of a float32 w and swung the drift's size by ±20 % in five-frame steps.

## Mirrored movers [ORACLE2 ep201 Cave Wonders Tunnels, cs_petraIntro_3] [ORACLE2 ep203 Prison Maze - Return, amb_bringItDownJesse_1] [LOCAL Ep201 chores]

- A resource with `mFlags & 0x10000` plays its clip mirrored, and in Minecraft2.exe that reaches its absolute mover too: the mover's value after its targeted blocking (T ∘ clip) is reflected in the x = 0 plane of the agent's parent space (T.x, Q.y and Q.z negated), as the skeletal values are ([animation](../telltale/visual/animation.md) "Mirroring"); S1's exe leaves movers unmirrored.
- The editor bakes T for the mirrored result: in `env_caveWondersTunnels_cs_petraIntro_3`, Petra's `skM1_minecraftGMStandA_oneStepForward.anm` (resource 40, mirrored) takes over from her agent resource's `absoluteNode` key (−2.3717, 0, 9.4573; q (0, −0.99993, 0, 0.01155)) at 9.7541 s, and T ∘ clip there is (2.3717, 0, 9.4577) with q (0, 0.99993, 0, 0.01155), its exact mirror.
- The exe keeps Petra at x −2.3717 through the handover and steps her on along −z (9.4547 at 9.7667 s, 9.3373 at 9.9334 s), where an unmirrored mover would put her at x +2.3717, out of the shot.
- Only a T-wrapped mover is reflected: a mirrored resource with no targeted blocking leaves its clip's absolute mover as the clip has it.
  In Ep203's `env_prisonMaze_return_amb_bringItDownJesse_1`, Jesse's `rec_…_polish_Jesse_9.anm` (resource 144, mirrored, no T, 18.239–24.75 s) carries his fall off the SuperGhast, and his Location Info lets go of the ghast at 19.767 s; the exe keeps him on the clip's +x side (8.707, 17.770, −26.788 at 19.72 s; 9.069, 16.988, −29.825 at 19.92 s), where the reflected mover put him at x −8.9, 17 m away.
- Ep201 has 181 mirrored resources whose clips carry an absolute `absoluteNode` mover (43 of them drop it with `mFlags & 1`); none carries an additive or relative mover.

## Style idles [ORACLE2 ep201 Treasure Room Intro] [LOCAL]

- `project_auto_acting.prop` sets `Use New Style Idles` true, and S2 ships no `.style` guides.
- A guide is the property set `<guide>-IDLES.prop` (`LUKAS-IDLES.prop` for the Style Guide value `LUKAS`, `LUKAS-BODY-IDLES.prop` for `LUKAS-BODY`); the name is built so by `StyleGuideSetMoodGroupIdle`, and the agent map lists each actor's files under `mazStyleIdles`. [EXE2 0x1405b3770, 0x140497fd5] [LOCAL _agents.amap]
- Its keys are idle names (`ConfusedA`, `StandA`), each an embedded set: `Style Idle- Mood Idle` (the idle chore, an AnimOrChore), `Style Idle- Mood Name` (`Default`), `Style Idle- Transition Kind` (1), `Style Idle- Transition Time Override` (−1 for the default, else seconds: Jesse's and Lukas's 1.0), `Style Idle- Weight`, `Style Idle- Random populate min/max sec`, `Style Idle- Mumblemouth`, `Style Idle- Talking Idle`, `Style Idle- Transition In/Out` and `Style Idle- Transition Map`. [LOCAL] [EXE2 strings]
- The style system starts a mood's idle from its guide alone (a transition or `StyleGuideSetMoodGroupIdle`), so a mood can play that no chore names: Ep202's colossus plays `PRISMARINECOLOSSI-IDLES`' moods and the crowd `MINECRAFTGM-IDLES`' and `MINECRAFTGM-BODY-IDLES`' (`data/evidence/ep202/idles_reach.txt`); the slicer binds every idle of a guide to each agent it is set on. [LOCAL]
- Every style idle chore starts at priority −600, a change included; a change over a live previous idle then raises the new one to the previous one's priority + 1 until its fade ends, in either slot (S1 demotes the body slot's previous to −601 instead), and drops it back to −600 as the previous one goes. [ORACLE2 ep201 Treasure Room Intro] [ORACLE2 ep202 Wonderland Ride C, `AgentGetControllers` each frame: `data/evidence/ep202x/oracle/rcctl2`]
  - Ride C's Golem's SternA at `cs_adminRising_9`'s start plays at −599 over his AngryA, its weight rising 1/30 a frame for 1 s, then at −600 with AngryA gone; Jack's ArmsOut at −599 over his StandAction through 0.2 s.
  - An instant change (a guide entry's `Transition Time Override` 0) plays the new idle at full weight one over the previous, which stays under it until a transition ends it: Jack's WorryA (0) at −599 over his SadA from `cs_tubeRiders_7`'s start until his AngryA's Start Transition there, at −598.
  - `Style Idle- Transition Kind` 2 (most body idles, `JESSE-BODY`'s StandA and StandTense) fades the new idle in on the eased curve of its own time from its start, 1.5u² − u³ + 0.5u of u = time / fade, so the fade starts before the idle takes the previous one's time: Radar's `radar` (kind 2, 1 s) takes StandAction's time 0.3 and weighs 0.296, 0.336 … 0.982, 1 at its times 0.333 … 0.967, 1.0, and Jesse's `jesse` at a cut takes StandTense's 1.033 and is at full weight on its first update. Kind 1 fades linearly.
- At a cut (the old chore's removal turning the idles off, the new one's add turning them on) the mood idle starts over at 0 and the other slots' idles stop and play on from their time: in Ride C and the recap every cut restarts the mood idles of Jack, Jesse, Petra, Lukas, Radar and the Golem and resumes their body idles, the exe's log showing the body idle's end and a start of the same controller. [ORACLE2 ep202 Wonderland Ride C, Previously On]
- A guide's idle can be an animation: every `LLUNA-BODY` idle is an `.anm` (`skM5_idle_llunaStandA.anm`), as is one of `PETRA-BODY`'s. [LOCAL]
  In Rival Town the exe plays Lluna's StandA body idle as a looping −600 controller of the clip's length (2.667 s) beside her −1000 walk-animator idle, so a cutscene clip fading out on her shows that idle, not the rest pose. [ORACLE2 ep201 Rival Town debug start]
  The port plays it as an animation base layer does (the clip on the agent itself, looping); how the exe binds it is not traced. [INF]
- A chore's `Style Idle` keys change the idle at the key's frame, as in S1 (Olivia's AngryA at 8.996 s starts at 9.000).
- A `Style Idle` value the agent's guide has no entry for changes nothing: the mood idle playing plays on, where S1's null class stops it at once. [ORACLE2 ep205 Terminal Control Center, `data/evidence/anim7/oracle/s16`]
  Ep205's `env_terminalControlCenter_use_Chest_3` keys Petra's `ConfusedA  ` (two trailing spaces, its transitions `ConfusedA  :Start Transition` too) at 11.574 s; the exe keeps her SarcasticCM through it and crossfades it to her next key, NervousA at 16.146 s, and starts no ConfusedA.
- **Transitions.** A chore carries one `StyleIdleTransitionsRes` resource per acting agent (class Symbol `aa9e970095a20b0e`, an embedded object), with blocks of 0.5 or 1.0 s and three values: a float that rises 0 → 1 over each block (the incoming idle's contribution), one that falls 1 → 0 (the outgoing idle's) and a string keyed `<idle>:Start Transition` at each block's start and `<idle>:End Transition` at its end. [LOCAL]
  - Each block starts half the incoming idle's transition time before its `Style Idle` key (Lukas's SmugA key at 2.375 s, block 1.875–2.875 s; Olivia's SmugA key at 4.896 s, block 4.646–5.146 s, her default 0.5 s).
  - At a Start Transition the exe starts the agent's mood idle in that frame, one over the playing one, which it keeps under it (the ones already under that one go); at the End Transition the old one is stopped and the new one is back at −600. [ORACLE2 ep201 Treasure Room Intro] [ORACLE2 ep202 Wonderland Ride C]
  - A value naming no idle (`:End Transition`, the first key of nearly every transitions resource, at 0) does nothing: Ride C's Golem's AngryA keeps fading out under his SternA through the one at `cs_adminRising_9`'s start. [ORACLE2 ep202 Wonderland Ride C]
  - The idle it starts is that of the agent's next `Style Idle` key when this transition or a later one of the resource names that idle, else the one this transition names; the string's own name can be stale. [ORACLE2 ep201 Treasure Room branches] [INF: the rule fits every transition of the four branches]
    - Olivia's `AngryA:Start Transition` at 10.83 s in cs_Enter_1 comes after her AngryA key (8.996 s) and before her SternA key (17.65 s), which the transition at 17.40 s names, and the exe starts SternA there.
    - Her `SternA:Start Transition` at 5.47 s in `cs_thanksGuys_1`, while SternA plays, starts nothing; her next key, HappyA at 8.72 s, which no transition names, starts at its key.
  - A nested chore's transitions act the same, on the nested chore's own time (its resource's `Time` curve): in the Ep202 recap, `env_previouslyOn_cs_beaconTown_4` plays `bg_beaconTown_cs_finishedFreebuild_4` from 2.371 s with nested time 0.37 → 1.37 s over 2.371 → 3.519 s, and the exe starts Nell's HappyDefault at its `HappyDefault:Start Transition` (nested 0.8685 s, parent 2.94 s: the frame at 3.00), not at its key (nested 1.3685 s, parent 3.52 s). [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/po`]
  - A nested chore's transition acts only while the resource playing the nested chore contributes: before its block the nested chore runs at its first time with contribution 0 and its transitions start nothing. The recap's `env_previouslyOn_cs_beaconTown_6` plays `bg_beaconTown_cs_stampyStacyIntro_1` twice, the second from 1.2229 s at nested 3.279 s, inside Stacy's `HappyDefault:Start Transition` (2.587–3.587 s); the exe starts her ConfusedA (the redirect to her next key) at that block's start, not at the chore's start, where the port started it. [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/po`; the recap's idle starts against the exe: exe-only 5 → 1, port-only 17 → 8, `port/po3.cmp2.txt`]
  - Not settled: when a `Style Idle` value that changes because another resource takes over starts an idle. `AgentGetProperty` reads the new value on the port's frame in every case, but the exe starts no idle for Stacy's HappyDefault at 11.8 s (the second instance of `bg_beaconTown_cs_stampyStacyIntro_1` taking over, its key before its start) nor for Jesse's SurpriseA, AngryA and WorryA at 34.8–37.8 s (`bg_seaTempleInterior_center_cs_hiPrismarines_1` and `escape_cs_Enter_1` taking over), and Jesse's FearA at 21.4 s starts at a transition (one over WorryA at contribution 0, taking its time), not at the value. A Lua key callback on the agent's "Style Idle" fires at each of these changes in the exe as in the port, so the value reaches the agent; through 34.8–37.8 s every mood idle the exe starts comes from a transition (HappyA, FearX, SadA). [ORACLE2 ep202 Previously On debug start, `PropertyAddKeyCallback` per frame and `AgentGetControllers`, `data/evidence/ep202x/oracle/pokc`, `oracle/poctl`] [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/posty`] The port starts all of them (the recap's 8 port-only starts).
    In a single chore too: Lukas's WorryA key in Ride C's `cs_adminRising_1` at 0.974 s, the frame of his `NormalA:End Transition`, starts nothing, and NormalA plays until his AngryA's transition at 6.892 s; Jesse's WorryA key in the recap's `escape_cs_Enter_1` at 19.563 s, on his `FearX:End Transition`, is the same. Ignoring a key while one of the agent's transitions is under way is not the rule: it drops Jesse's FearA and FearX in the recap and leaves Petra and Jesse in Ride C on the wrong idles (`port/po7.cmp.txt`, `fight/ctlcmp.py` on `port/rcctl7`). [ORACLE2 ep202 Wonderland Ride C, `data/evidence/ep202x/oracle/rcctl2`]
  - A transition in a chore with no `Style Idle` track for the agent starts nothing. [ORACLE2 s2g1 cw6] [INF: no other case tells this guard from others that fit]
    - In Ep201's caves the background miners' idles stop as the first fight starts; on its next loop BeaconMiner1's looping `adv_caveWondersTunnels_beaconMiner1_idleMining.chore` (transitions only, no `Style Idle` key) keys `SternA:Start Transition` at 16.3 s and the exe starts no idle there; his SternA comes back with his base idle at the scene's next idle change.
    - It is not "Style Idles On": Jesse's stays false through Beacon Town while his cutscenes' transitions, in chores with his `Style Idle` keys, start his mood idles on the exe's frames.
  - Every mood change of the five characters on the four branches, from the intro's start to the scene's end, starts on the exe's frame with these rules and the controller times above.
- Not traced: the exe code that reads the resource (`StyleIdleTransitionsResInst`'s float and string methods) and how the two curves weight the idles. [INF]

## Idles move nothing [ORACLE2 ep201 Map Shop, cs_hiJack_10] [LOCAL Ep201 clips]

- A style idle (a guide's chore or animation) and an animation base layer (`Walk Animation - Idle` as an `.anm`) never place their agent: their clips' `absoluteNode` doesn't reach the Mover, unlike GameApp.exe's base layers ([chore](../telltale/chore.md) "Animations owned by props").
- Jack's `skM1_idle_jackArmsOut` and Nurm's `skM1_idle_nurmArmsTogether` (his style idle chores and the `.anm` walk-animator idles of `skM1_jack.prop` and `skM1_nurm.prop`) key a single `absoluteNode` at the origin; so do 11 of the 116 clips Ep201's style guides name and 8 of its 20 animation base layers (all constant but `obj_objectGM_idle`, the floating trophies' bob and turn). [LOCAL]
- In `cs_hiJack_10` nothing of the cutscene drives Jack's Mover from his turn's end (`skM1_minecraftGM_turnL180`, contribution 0 from 20.2202 s) to his blocking's return (20.5044 s; `pointsToSelf` between has `mFlags` 1).
  Played alone after the Map Shop debug start and sought to 19.9 s, the exe keeps him at (8.979, 0.029, −9.136) through 20.23–20.50 at 1/30 s with his style idles (ArmsOut at −600, NormalA, AngryA) playing, shown or hidden, the walk animator's ArmsOut `.anm` at −1000 included (`data/evidence/jacknurm/oracle/b`, `b2`).
  The same chore played with `ChorePlay` at −600 instead takes him to (0, 0, 0) in that window (`oracle/a`), so the difference is how the Style and the walk animator play idles; which flag keeps their movers out is not traced. [INF]
- The port drops the movers of a chore the Style plays (`ChoreInst.dropsMovers`, as resource `mFlags & 1` drops kind-4 values) and plays animation idles without movers (`EngineRules.idlesMoveNothing`); a mover that moved would come in as a velocity under the other reading, and no Ep201 idle but the trophies' has one. [INF]

## A line ends with its chore [EXE2 0x14040b900, 0x14040bab0, 0x14040bcb0, 0x140124de0, 0x140124cb0, 0x140124570]

- The Subtitle periodic (0x14040b900) opens and closes a line on its controller's contribution edges, as S1's does.
- A Subtitle also puts its teardown (0x14040bc90 → 0x14040bcb0) on its controller's end callbacks (+0xc0, set in 0x14040bab0); the teardown calls the destroy callback when the line is showing.
- `PlaybackController::Kill` (0x140124de0) fires the kill callbacks (+0xb8), then 0x140124cb0 fires the stop callbacks (+0xc8, when it was playing) and the end callbacks (+0xc0); `Stop` (0x140124570) fires only the stop callbacks.
- So a line whose chore is killed ends in that frame, before the next frame's resource update: at the first choice's jump the DlgManager kills `env_orderHallTreasureRoom_intro_cs_Enter_6` and Axel's and Olivia's lines (386232355, 386232356) end in the same frame. [ORACLE2 ep201 Treasure Room Intro]

## Nested chores play their master cut [ORACLE2 ep202 Ride C, cs_tubeRiders_6 on Lukas's path; the recap, cs_seaTemple_1] [LOCAL Ep201, Ep202 chores]

- A chore resource that names another chore file plays that file's master cut, the cut `Chore::Play` takes ([chore](../telltale/chore.md) "Master cuts"), not the file's top level; GameApp.exe keeps the top level.
- Ride C's `env_wonderlandRideC_cs_tubeRiders_6` (Lukas's path) plays its master cut `(edits)`, which nests `bg_wonderlandRideC_tubeRideEntry` from 10.01 s.
  That chore's own master cut `(trim)` (11.32 s) starts its original at about 19 s, past three lines Petra's path speaks there ("Lukas!", "Radar...? Lukas, where's Radar?", "The room... it was too much for us"); the edit's `Time` curve ends at 0.391 × 28.945 s = 11.32 s, the trim's length.
- On Lukas's path the exe shows the trim's shots after 10.01 s (the tubes from above, Stella in the water) and starts none of those three lines, neither subtitle nor voice: the voice channel starts at +2.30 s (Petra!), +3.43 (Jack), +7.73 (Vos), +13.30 (Stella), and the next exchange at +19.77, as the port does.
  Played as the top level, the bg chore's original from 0 s put Jack, Jesse and Petra in a different place at 10.01 s and had Jesse ask Lukas, who stood beside him, where Radar was.
- The recap's `env_previouslyOn_cs_seaTemple_1` plays `bg_seaTempleInterior_center_use_arrowTower_2`'s master cut `(ots_structure)` for 0.85 s; the exe's frames there match the port's with this rule.
  These two are Ep202's only resources that name a file with a master cut; Ep201 has none.
- A cut's own original (resource mFlags & 0x2000, which every time names the cut's owner) plays the top level, or the cut would hold itself. [INF]

## Master cuts test their owner's rules [ORACLE2 ep203 Prison Hallway, cs_oxbloodReturns_20]

- When a chore plays its master cut, a cut agent whose `mAgentEnabledRule` is empty takes the enabled rule of the owner chore's agent of that name.
- Ep203's hallway `env_prisonHallway_return_cs_oxbloodReturns_20` gives Geoff (the mooshroom) and the Cow the same walk; its top level enables Geoff when "1 - Sheared Mooshroom" is false and the Cow when it is true, and its `(Timing Edit)` cut, the one that plays, carries no rules.
- With the key false the exe leaves the Cow hidden at its own place (−17.525, −39.838) through the cut, keyed visible at 3.349 s and walked from 3.937 s on both agents' resources, while Geoff walks (−16.613, −38.237 at 3.967 s); the port played both and drew the Cow inside Geoff (`EngineRules.cutsTakeOwnerRules`).

## Additive masks reach the Mover [ORACLE2 ep202 Ride C, cs_pressurePlate_1 on Petra's path] [LOCAL Ep202 chores]

- A clip's absolute `absoluteNode` entry masks the additive movers of lower priorities as its resource's `additive` curve says, as a pose entry masks additive layers ([chore-mixing](../telltale/chore-mixing.md) "Additive masks").
- In Ride C's `env_wonderlandRideC_action_cs_pressurePlate_1`, Jesse's chorecorded fall (`rec_…_polish_Jesse_3.anm`, resource 67, priority 9999, additive 1 over 2.25–8.0 s) plays while `skM1_minecraftGM_runFlail_add` (resource 80, priority 160, additive 0, contribution up and down over 7.07–7.81 s) carries an additive `absoluteNode` from 0 to 3.065 m along his Z.
- Read every 1/6 s in the exe, Jesse's place follows the fall alone (x 10.399 at 7.00 s, 10.299 at 7.47, 10.190 at 8.03; then 9.699 at 8.20, the fall's own jump); added, the run's mover took him 1.8 m towards the camera and back.
- The port takes the resource's `additive` curve into its clip absolute mover entries (`EngineRules.moverAdditiveMasks`); with it Jesse's place matches the exe's readings to the millimetre; GameApp.exe's is not traced.

## Blocking masks transient movers [ORACLE2 ep203 the recap's debug start, cs_welcomeToPrison_1]

- In Minecraft2.exe a persistent mover entry masks the transient (0x100000) entries of lower priorities, as one priority walk would; GameApp.exe lays the transient mix over the anchor whatever the priorities ([chore-values](../telltale/chore-values.md) "Transient movers").
- In Ep203's `env_prisonMaze_cs_welcomeToPrison_1`, Jesse's `skM1_action_jesseStumblesTripsThroughPortrait` (resource 36, priority 140, contribution 1 over 17.744–26.588 s) carries a transient `absoluteNode` (flags 0x4100000) under its targeted-blocking T (y −3), which ends 3 m below the floor; his blocking (resource 2, priority 100000) steps its contribution from 0 to 1 at 18.844 s.
- Read every frame in the exe, Jesse follows T ∘ clip up to 18.844 s (z −7.290 at 17.80, −0.035 at 18.80, y 0) and the blocking from there (z 1.930 at 19.00, 3.730 from 19.40 to 27.0, y 0 throughout), so he lies on the floor; laid over, the clip took him to (55.385, −3.0, 3.322) until his stand-up clip's key at 27.167 s.
- How the masked mix meets the anchor when the persistent entry is partial is not traced; the port walks the transient entries together with the persistent ones above them (`EngineRules.transientUnderPersistent`).

## Footsteps and visibility [ORACLE2 ep201 Treasure Room branches]

- Footsteps2 reads foot nodes that only a drawn skeleton updates ([animation](../telltale/visual/animation.md) "Checked against the exe"), so an agent off screen steps late or not at all.
- On branch 1, of the 254 footsteps a session plays with every skeleton posed, the exe plays 193 of the 206 that fall while the agent is on screen (`AgentIsOnScreen`) on the same frame and 7 of the 48 while it is off; the rest are the late or missing steps (research/2026-11-03/s2c4/footsteps.py, the probe run of `treasure-branch-probes.txt`).
- The renderer's rule for which skeletons mix ([frame](frame.md) "Skeletons mix only for drawn agents") brings the port to 200 of the exe's 212 steps on its frames, with 13 steps landing early. The comparisons still report footsteps apart.

## The walk animator's forward [EXE2 0x14039c8e2, 0x14039e700, 0x14039e7bb] [ORACLE2 ep201 new game]

- S2's WalkAnimator registers a key callback for "Walk Animation - Forward" in SetAgent; the callback returns for an equal value with a live forward, else kills the old forward, and for a hidden agent (+0x170) stops there with the value unset, so the forward chore is made when the show fires the callbacks again.
- In the recap Axel, Lukas, Olivia and Petra are hidden until `cs_Enter_16` shows them 11.1 s in; the exe plays their `skM1_minecraftGM_walk.chore` forwards then, not at their setup.
- S1's WalkAnimator likely does the same; the port keeps S1 as it was. [INF]
- The forward's velocity source (WalkAnimator+0xf0) is the forward's own `relativeNode` value (else its `absoluteNode`, flagged): an animation forward's, or for a chore forward that of the chore's agent instance whose own (unremapped) chore agent name is the owner's, as in S1. [EXE2 0x14039ead0–0x14039eb3f, 0x1401a8ce0, 0x140439020]
- `AgentGetForwardAnimVelocity` is the length of that value at the forward's time (+0x30) times the walker's scale (+0x178); with no source it is the length of (0, 0, +0x1ec), a constant 1.0805025 the constructor sets, unscaled, where S1 answers 0. [EXE2 0x1404c4c50, 0x1403a2e20, 0x14039c12e]
  The caves' zombies walk on `skM1_move_zombieWalk.chore`, whose only agent is `default`, so their combat movement (CombatCharacter.lua) runs at that speed.
