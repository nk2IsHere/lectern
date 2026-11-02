---
id: Q-ep107-greeter-torch-faint
title: Placing the greeter torch lights only a faint pink line and a purple floor tint
where: Ep107 adv_labMesaInterior, use_frameGreeter3
kind: enhancement
added: 2026-11-01
evidence: [ORACLE ep107 use_frameGreeter3]
---

**Shipped behaviour.**
Placing the torch lights `obj_redstoneLineLabInterior`'s purple line (`Mesh …redstonePurpleOff/On - Visible`) and raises `tile_glassStainedPurpleB - Light Intensity` 1 → 3 on `adv_labMesaInterior_meshesB`.
From the reported camera that is a faint pink line inside the glass and a purple floor tint, nothing that glows.

**Evidence.**
Wine harness with the port's camera pose set on the exe's camera, at the same chore time: the exe looks the same.

**Patch idea.**
A stronger reaction (the lit line in the glow pass, a brighter frame) as an enhancement.
