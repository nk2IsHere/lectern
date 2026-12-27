---
id: Q-ep102-reuben-idle-mover-pull
title: Reuben jumps 5 m toward the camera and back as two jump clips cross-fade over his courtyard idle
where: Ep102 adv_ellieCourtyard (Witherstorm), env_ellieCourtyard_witherstorm_cs_Enter_1 15.53–15.73 s
kind: faithful
added: 2026-12-13
evidence: [EXE 0x9ed610, 0x9ed2d0, 0x7daf10] [ORACLE ep102 Ellie Witherstorm cs_Enter_1]
---

**Shipped behaviour.**
From 15.531 s `skM5_action_reubenRunJumpToStandA` (priority 2) fades out while `skM5_reubenStandA_turnL90JumpDownOneBlock` (priority 5) fades in, so neither group of the chore's mover mixer is at weight 1 until 15.727 s.
The mixer's output weight is the largest group weight (0.83 at 15.61 s), and the agent's Mover mixer lets the rest of the weight through to the next chore down: his WalkAnimator idle `adv_ellieCourtyard_reuben.chore`, whose blocking `absoluteNode` holds him at (9.802, 0, −14.779), 31 m away.
For about six frames he leaves (−8.8, 2.0, −42.6) toward that spot, up to (−5.54, 1.64, −37.82) at 15.61 s, and comes back by 15.73 s.
In the shot of `cam_cutsceneChore` that spot is beside the camera, so the pig fills the right of the frame for those frames.

**Evidence.**
GameApp.exe's Transform mixer writes the largest group weight as its output weight (0x9ed610, stored at its end) and combines the groups bottom-up by each group's weight over it (0x9ed2d0); the Mover lerps its anchor by the +0x70 mixer's output weight (0x7daf10).
An idle chore's persistent `absoluteNode` reaches the Mover ([Q-ep107-townsperson-mover-glide](Q-ep107-townsperson-mover-glide.md)).
Wine oracle, "Ellie Witherstorm" with `adv_ellieCourtyard_reuben.chore` played on Reuben at −1000 and `cs_Enter_1` sought to 15.4 s at 1/30 s: x −8.807 at 15.533, −8.087 at 15.567, −6.319 at 15.600, −6.397 at 15.633, −7.503 at 15.667, −8.195 at 15.733; the port's −7.451 at 15.581 and −5.539 at 15.611 lie on the same curve.
Without that idle (the debug start's own `skM5_idle_reubenStandA`, which keys no `absoluteNode`) he follows the clips without the jump: x −8.811 at 15.533, −8.786 at 15.600, −8.480 at 15.667.
The reported run has the courtyard idle from the first visit of the courtyard.

**Patch idea.**
Normalise a chore's mover mix by its summed group weights when no group reaches 1, or key turnL90JumpDownOneBlock's contribution to 1 at 15.531 s.
The owner wants this patched once porting is done (2026-12-13).
The mod Original Game Fixes corrects it.
