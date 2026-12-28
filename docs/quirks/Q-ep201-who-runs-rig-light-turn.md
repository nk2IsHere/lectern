---
id: Q-ep201-who-runs-rig-light-turn
title: Jesse's light jumps as his answer starts after the "who runs" choice in the sea temple
where: Ep201 adv_seaTempleInterior, env_seaTempleInterior.dlog cs_whoRuns, the frame env_seaTempleInterior_cs_whoRuns_6 starts (the answer "Petra, I know you can do this")
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior, the cs_whoRuns node run]
---

**Shipped behaviour.**
The shot does not change (cam_petra_OTS), but as the answer's chore starts Jesse's body goes darker in one frame.
LightComposerCharacter.lua turns each character's light rig by zones of the angle between the character's head and the camera; Jesse's head turns with the answer, the zone changes and the rig's lights jump to the new zone's places.

**Evidence.**
Minecraft2.exe from the debug start, the node run with `Dialog_Run("env_seaTempleInterior.dlog", "cs_whoRuns")` at 1/30 s and the second answer clicked five seconds into the choice (`research/2026-11-18/lightcomposer/who_runs.txt`): `lightrig_CC_jesse`'s world rotation reads (0, −2.1, 0) through the choice and (0, 116.1, 0) from the frame after the answer's chore starts; `lightrig_CC_petra`'s goes from −10.2 to 6.8.
Its frames show Jesse's torso darker after that frame (mean luminance 37 → 27; `data/evidence/coordinator-1118/d1_exe_jesse_before_after.png`).
The port's frames of the owner's route (dump 1 of run 20261118-135501) turn the rig's key light by the same 118° between 120.58 and 121.26 s.
The amount of darkening was not compared like for like: the debug start dresses Jesse in the armour and helmet, the owner's save in the tunic.

**Patch idea.**
Ease a rig's lights to a new zone over a few frames, or hold the zone while a shot lasts.
The mod Original Game Fixes leaves it. The light composer turns the rigs of every character of the game in such steps.
