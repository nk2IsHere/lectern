---
id: Q-ep108-jesse-variant-per-launch
title: Male Jesse's meshes and chores change from launch to launch, so the palace sleeve shows or hides
where: Ep108 adv_snowyVillagePalace cs_Enter_9 (male Jesse in every episode)
kind: faithful
added: 2026-11-23
evidence: [ORACLE ep108 adv_snowyVillagePalace cs_Enter_9 0.467 s] [EXE] resdesc "Visit order is random per launch"
---

**Shipped behaviour.**
`JesseMale` is a set name five resource descriptions share, and GameApp.exe walks its registry with `pairs`, whose order follows Lua's per-launch string hash seed, so the set's priority and mapping order (which of its members' Jesse meshes and chores win) change every launch ([resdesc](../formats/telltale/resdesc.md) "Visit order is random per launch").
In the Snowy Village Palace's `cs_Enter_9` at 0.467 s the right arm's sleeve shows below Ellie's pauldron in some launches and is covered by it in others; the characters' poses in the shot change with it.
The port resolves the set one way, every time.

**Evidence.**
Four fresh launches of the same debug start on one Wine prefix, male Jesse (choice 4) in all, drew two different frames (20,800 pixels apart; within one group 19 pixels): one with the sleeve under the pauldron, one without; the port's frame matches the second (mean difference 1.3 levels over the arm, against 8.5 for the other), and with the pauldron hidden in both games the sleeve is the exe's (1.6 levels) (`$MCSM_DATA/evidence/s1open2/palace/`, `sbs/e108_palace_launches.png`).
The exe's skinning palette for the arm and pauldron equals the port's joint matrices, the elbow helper joints included.

**Patch idea.**
A fixed resolution of the shared set is already the port's; a mod could pick the variant per launch for full fidelity.
