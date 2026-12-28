---
id: Q-ep201-escape-hidden-soldier-sword
title: A prismarine soldier's sword hangs in the air beside the combat soldier during the escape's fight
where: Ep201 adv_seaTempleInteriorCenter, env_seaTempleInterior_escape_bg_gangFightsSoldiers_1 (the escape's prismarine fight)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Int. Escape debug start, a soldier hidden under its held weapon]
---

**Shipped behaviour.**
As the fight starts the game shows `Prismarine Soldiers03` and `obj_swordPrismarineSoldier03`, and on the next frame `bg_gangFightsSoldiers_1` hides soldiers 03–05 by their `Runtime: Visible` keys while it keys nothing on their weapons.
Hiding an agent leaves its attached props drawn ([Q-anim-hidden-agent-attachments-drawn](Q-anim-hidden-agent-attachments-drawn.md)), and a hidden agent's skeleton no longer mixes, so the sword stays where the soldier's hand last held it, upright in the air between Jesse and the combat soldier, for the whole fight.

**Evidence.**
In Minecraft2.exe, `AgentHide("Prismarine Soldiers05", true)` leaves `obj_axePrismarineSoldier05` shown (`AgentIsHidden` false) at (0.468, 8.862, −297.273) for the next 30 frames (`data/evidence/origin/oracle/g.log`).
On the reporter's route (run 20261118-135501, 1549.74 s on) the port draws the sword at (3.935, 19.796, −338.090), on the hidden soldier's hand: dump 13's frame 77231.
The centre's weapons now hang on the centre's own soldiers in the session as in the exe (they hung on the interior's soldiers of the same names, and fell to their local places when the interior closed, while the renderer followed the right soldier by name; [s2/bindings](../formats/s2/bindings.md) "Scene swaps"), which leaves this picture as it was.

**Patch idea.**
Key `Runtime: Visible` false on the three soldiers' weapons in `bg_gangFightsSoldiers_1` with the soldiers'.
The mod Original Game Fixes corrects it.
