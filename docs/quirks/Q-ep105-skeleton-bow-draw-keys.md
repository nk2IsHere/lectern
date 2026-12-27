---
id: Q-ep105-skeleton-bow-draw-keys
title: The skeleton never draws its bow; its clips key mesh names the bow lacks
where: Ep105 adv_jungleFortressNight, amb_killSkeletonPetra_1
kind: faithful
added: 2026-10-27
evidence: [ORACLE ep105 amb_killSkeletonPetra_1]
---

**Shipped behaviour.**
The skeleton's toHoldBow clips key `Mesh obj_bowA_Skeleton_pulled - Visible` and similar names, but the bow agent's meshes are named `obj_bowA_*`.
The exe never applies or creates those keys, so the bow stays in its default mesh and switches to pulled only when the pick-axe hit's correctly named keys fire.
The shipped game never shows the skeleton drawing its bow.

**Evidence.**
Exe harness: the bow's mesh visibility through the clip; the rule for keys naming missing meshes is in docs/formats/telltale/chore-values.md.

**Patch idea.**
Remap the clips' `obj_bowA_Skeleton_*` mesh names (or unknown `Mesh … - Visible` keys) to the bow's real meshes, so the draw shows.
The mod Original Game Fixes corrects it.
