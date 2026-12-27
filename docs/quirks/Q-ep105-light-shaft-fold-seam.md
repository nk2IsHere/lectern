---
id: Q-ep105-light-shaft-fold-seam
title: Light shafts show a bright seam where their folded ribbon turns toward the camera
where: Ep105 adv_jungleFortress, env_jungleFortress_cs_freewalkTimeOut_1 at 1 s
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 adv_jungleFortress light shafts]
---

**Shipped behaviour.**
The shafts (`obj_sunbeamJungleFortressA`, alpha mode 8 additive) are a folded ribbon of quads.
Where the ribbon folds toward the camera it shows a thin bright seam.

**Evidence.**
Exe harness camera shot from the reported camera: the exe draws the same seam.

**Patch idea.**
Done in Original Game Fixes: the seam is the place where two faces of the ribbon lie over each other and both add their
light. A shaft lights each pixel once there ([look](../areas/look.md) "Corrections of the original games").
