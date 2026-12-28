---
id: Q-anim-hidden-agent-attachments-drawn
title: Hiding an agent leaves its attached props drawn (a floating sword)
where: Ep107 adv_badlandsTownConstruct, env_badlandsTownConstruct_amb_baitChippedFriend_1 at 20.5 s (any hidden agent with attachments)
kind: faithful
added: 2026-11-02
evidence: [EXE 0x4edb90]
---

**Shipped behaviour.**
The chore hides Jesse (transient `Runtime: Visible` false) but not `obj_swordDiamondJesse`, which `cs_friendlyFire_1` made visible and which stays attached to his hand.
Hiding an agent doesn't hide its attached children: `Agent::SetVisible` sets only the agent's +0xb0 [EXE 0x4edb90].
The sword is drawn in mid-air.

**Evidence.**
[ORACLE ep107 amb_baitChippedFriend_1]: in the exe, `AgentHide("Jesse", true)` leaves the attached sword drawn in mid-air.

**Patch idea.**
Hide attached props with their parent's chore-driven hide.
The mod Original Game Fixes hides the sword with Jesse in this scene and in the one after it. A rule for all of them would be wrong: most things that hang on a hidden agent have to stay, such as the smoke of a dying mob, its flames, cameras and prompts.
