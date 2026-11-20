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

## Mirrored movers [ORACLE2 ep201 Cave Wonders Tunnels, cs_petraIntro_3] [LOCAL Ep201 chores]

- A resource with `mFlags & 0x10000` plays its clip mirrored, and in Minecraft2.exe that reaches its absolute mover too: the mover's value after its targeted blocking (T ∘ clip) is reflected in the x = 0 plane of the agent's parent space (T.x, Q.y and Q.z negated), as the skeletal values are ([animation](../telltale/visual/animation.md) "Mirroring"); S1's exe leaves movers unmirrored.
- The editor bakes T for the mirrored result: in `env_caveWondersTunnels_cs_petraIntro_3`, Petra's `skM1_minecraftGMStandA_oneStepForward.anm` (resource 40, mirrored) takes over from her agent resource's `absoluteNode` key (−2.3717, 0, 9.4573; q (0, −0.99993, 0, 0.01155)) at 9.7541 s, and T ∘ clip there is (2.3717, 0, 9.4577) with q (0, 0.99993, 0, 0.01155), its exact mirror.
- The exe keeps Petra at x −2.3717 through the handover and steps her on along −z (9.4547 at 9.7667 s, 9.3373 at 9.9334 s), where an unmirrored mover would put her at x +2.3717, out of the shot.
- Ep201 has 181 mirrored resources whose clips carry an absolute `absoluteNode` mover (43 of them drop it with `mFlags & 1`); none carries an additive or relative mover.

## Style idles [ORACLE2 ep201 Treasure Room Intro] [LOCAL]

- `project_auto_acting.prop` sets `Use New Style Idles` true, and S2 ships no `.style` guides.
- A guide is the property set `<guide>-IDLES.prop` (`LUKAS-IDLES.prop` for the Style Guide value `LUKAS`, `LUKAS-BODY-IDLES.prop` for `LUKAS-BODY`); the name is built so by `StyleGuideSetMoodGroupIdle`, and the agent map lists each actor's files under `mazStyleIdles`. [EXE2 0x1405b3770, 0x140497fd5] [LOCAL _agents.amap]
- Its keys are idle names (`ConfusedA`, `StandA`), each an embedded set: `Style Idle- Mood Idle` (the idle chore, an AnimOrChore), `Style Idle- Mood Name` (`Default`), `Style Idle- Transition Kind` (1), `Style Idle- Transition Time Override` (−1 for the default, else seconds: Jesse's and Lukas's 1.0), `Style Idle- Weight`, `Style Idle- Random populate min/max sec`, `Style Idle- Mumblemouth`, `Style Idle- Talking Idle`, `Style Idle- Transition In/Out` and `Style Idle- Transition Map`. [LOCAL] [EXE2 strings]
- The style system starts a mood's idle from its guide alone (a transition or `StyleGuideSetMoodGroupIdle`), so a mood can play that no chore names: Ep202's colossus plays `PRISMARINECOLOSSI-IDLES`' moods and the crowd `MINECRAFTGM-IDLES`' and `MINECRAFTGM-BODY-IDLES`' (`data/evidence/ep202/idles_reach.txt`); the slicer binds every idle of a guide to each agent it is set on. [LOCAL]
- Every style idle chore starts at priority −600, a change included (S1 starts a face change one over the playing idle). [ORACLE2 ep201 Treasure Room Intro]
- A guide's idle can be an animation: every `LLUNA-BODY` idle is an `.anm` (`skM5_idle_llunaStandA.anm`), as is one of `PETRA-BODY`'s. [LOCAL]
  In Rival Town the exe plays Lluna's StandA body idle as a looping −600 controller of the clip's length (2.667 s) beside her −1000 walk-animator idle, so a cutscene clip fading out on her shows that idle, not the rest pose. [ORACLE2 ep201 Rival Town debug start]
  The port plays it as an animation base layer does (the clip on the agent itself, looping); how the exe binds it is not traced. [INF]
- A chore's `Style Idle` keys change the idle at the key's frame, as in S1 (Olivia's AngryA at 8.996 s starts at 9.000).
- **Transitions.** A chore carries one `StyleIdleTransitionsRes` resource per acting agent (class Symbol `aa9e970095a20b0e`, an embedded object), with blocks of 0.5 or 1.0 s and three values: a float that rises 0 → 1 over each block (the incoming idle's contribution), one that falls 1 → 0 (the outgoing idle's) and a string keyed `<idle>:Start Transition` at each block's start and `<idle>:End Transition` at its end. [LOCAL]
  - Each block starts half the incoming idle's transition time before its `Style Idle` key (Lukas's SmugA key at 2.375 s, block 1.875–2.875 s; Olivia's SmugA key at 4.896 s, block 4.646–5.146 s, her default 0.5 s).
  - At a Start Transition the exe starts the agent's mood idle in that frame and keeps the old one under it; at the End Transition the old one is stopped. [ORACLE2 ep201 Treasure Room Intro]
  - The idle it starts is that of the agent's next `Style Idle` key when this transition or a later one of the resource names that idle, else the one this transition names; the string's own name can be stale. [ORACLE2 ep201 Treasure Room branches] [INF: the rule fits every transition of the four branches]
    - Olivia's `AngryA:Start Transition` at 10.83 s in cs_Enter_1 comes after her AngryA key (8.996 s) and before her SternA key (17.65 s), which the transition at 17.40 s names, and the exe starts SternA there.
    - Her `SternA:Start Transition` at 5.47 s in `cs_thanksGuys_1`, while SternA plays, starts nothing; her next key, HappyA at 8.72 s, which no transition names, starts at its key.
  - A nested chore's transitions act the same, on the nested chore's own time (its resource's `Time` curve): in the Ep202 recap, `env_previouslyOn_cs_beaconTown_4` plays `bg_beaconTown_cs_finishedFreebuild_4` from 2.371 s with nested time 0.37 → 1.37 s over 2.371 → 3.519 s, and the exe starts Nell's HappyDefault at its `HappyDefault:Start Transition` (nested 0.8685 s, parent 2.94 s: the frame at 3.00), not at its key (nested 1.3685 s, parent 3.52 s). [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/po`]
  - A nested chore's transition acts only while the resource playing the nested chore contributes: before its block the nested chore runs at its first time with contribution 0 and its transitions start nothing. The recap's `env_previouslyOn_cs_beaconTown_6` plays `bg_beaconTown_cs_stampyStacyIntro_1` twice, the second from 1.2229 s at nested 3.279 s, inside Stacy's `HappyDefault:Start Transition` (2.587–3.587 s); the exe starts her ConfusedA (the redirect to her next key) at that block's start, not at the chore's start, where the port started it. [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/po`; the recap's idle starts against the exe: exe-only 5 → 1, port-only 17 → 8, `port/po3.cmp2.txt`]
  - Not settled: when a `Style Idle` value that changes because another resource takes over starts an idle. `AgentGetProperty` reads the new value on the port's frame in every case, but the exe starts no idle for Stacy's HappyDefault at 11.8 s (the second instance of `bg_beaconTown_cs_stampyStacyIntro_1` taking over, its key before its start) nor for Jesse's SurpriseA, AngryA and WorryA at 34.8–37.8 s (`bg_seaTempleInterior_center_cs_hiPrismarines_1` and `escape_cs_Enter_1` taking over), while it starts Jesse's FearA at 21.4 s when `bg_caveWonders_amb_fallingSand_1` takes over the same way. Neither a key crossing nor the chore's transitions naming the idle tells them apart. [ORACLE2 ep202 Previously On debug start, `data/evidence/ep202x/oracle/posty`] The port starts all of them (the recap's 8 port-only starts).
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
