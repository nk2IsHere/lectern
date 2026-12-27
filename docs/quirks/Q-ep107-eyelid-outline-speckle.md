---
id: Q-ep107-eyelid-outline-speckle
title: The outline hull on ZombieJesse's eyelids speckles through as dotted cyan lines
where: Ep107 adv_badlandsTownExcavated, env_badlandsTownExcavated_cs_gotSand_1 at 6.11 s
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep107 env_badlandsTownExcavated_cs_gotSand_1]
---

**Shipped behaviour.**
ZombieJesse's eyelids carry a toon-outline hull whose back faces lie almost on the face behind the lids.
The cyan selection colour speckles through in a dotted line along the lid edges (z-fighting).

**Evidence.**
Wine harness through the reveal flow, `cs_gotSand_1` at 6.1095 s with `cam_cutsceneChore` and `lightrig_rig` set to the port's: the exe shows the same dotted cyan lines.

**Patch idea.**
Original Game Fixes keeps the hull at least 0.04 metres behind its mesh, with the correction of
[Q-render-outline-one-sided](Q-render-outline-one-sided.md). A side that the camera sees edge-on has no push in the
game. Not seen in the running game yet: our preview of this moment has no cyan dots with or without the correction.
