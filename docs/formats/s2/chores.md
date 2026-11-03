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
- Chore sound events (`sfx_punch_touch_poke_light_cloth_5`, `imp_Body_Hits_02`) start in their block's first frame, as in S1.

## Style idles [ORACLE2 ep201 Treasure Room Intro] [LOCAL]

- `project_auto_acting.prop` sets `Use New Style Idles` true, and S2 ships no `.style` guides.
- A guide is the property set `<guide>-IDLES.prop` (`LUKAS-IDLES.prop` for the Style Guide value `LUKAS`, `LUKAS-BODY-IDLES.prop` for `LUKAS-BODY`); the name is built so by `StyleGuideSetMoodGroupIdle`, and the agent map lists each actor's files under `mazStyleIdles`. [EXE2 0x1405b3770, 0x140497fd5] [LOCAL _agents.amap]
- Its keys are idle names (`ConfusedA`, `StandA`), each an embedded set: `Style Idle- Mood Idle` (the idle chore, an AnimOrChore), `Style Idle- Mood Name` (`Default`), `Style Idle- Transition Kind` (1), `Style Idle- Transition Time Override` (−1 for the default, else seconds: Jesse's and Lukas's 1.0), `Style Idle- Weight`, `Style Idle- Random populate min/max sec`, `Style Idle- Mumblemouth`, `Style Idle- Talking Idle`, `Style Idle- Transition In/Out` and `Style Idle- Transition Map`. [LOCAL] [EXE2 strings]
- Every style idle chore starts at priority −600, a change included (S1 starts a face change one over the playing idle). [ORACLE2 ep201 Treasure Room Intro]
- A chore's `Style Idle` keys change the idle at the key's frame, as in S1 (Olivia's AngryA at 8.996 s starts at 9.000).
- **Transitions.** A chore carries one `StyleIdleTransitionsRes` resource per acting agent (class Symbol `aa9e970095a20b0e`, an embedded object), with blocks of 0.5 or 1.0 s and three values: a float that rises 0 → 1 over each block (the incoming idle's contribution), one that falls 1 → 0 (the outgoing idle's) and a string keyed `<idle>:Start Transition` at each block's start and `<idle>:End Transition` at its end. [LOCAL]
  - Each block starts half the incoming idle's transition time before its `Style Idle` key (Lukas's SmugA key at 2.375 s, block 1.875–2.875 s; Olivia's SmugA key at 4.896 s, block 4.646–5.146 s, her default 0.5 s).
  - At a Start Transition the exe starts the agent's mood idle in that frame, the idle of the agent's next `Style Idle` key, and keeps the old one under it; at the End Transition the old one is stopped. [ORACLE2 ep201 Treasure Room Intro]
  - The string's own name can be stale: Olivia's `AngryA:Start Transition` at 10.83 s comes after her AngryA key (8.996 s) and before her SternA key (17.65 s), and the exe starts SternA there.
  - All 22 mood changes of the four characters from the intro's start to the first choice start on these frames, with the controller times above.
- Not traced: the exe code that reads the resource (`StyleIdleTransitionsResInst`'s float and string methods) and how the two curves weight the idles. [INF]
