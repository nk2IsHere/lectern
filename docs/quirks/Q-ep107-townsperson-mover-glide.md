---
id: Q-ep107-townsperson-mover-glide
title: A townsperson glides 21 m in 0.2 s after a cut as a restarted idle fades in
where: Ep107 adv_badlandsTownExcavatedDawn, the cut from cs_Enter_4 to cs_Enter_10
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep107 adv_badlandsTownExcavatedDawn cs_Enter_10]
---

**Shipped behaviour.**
`cs_Enter_4` leaves Townsperson15's anchor at (2.0, −7.2).
The restarted `adv_badlandsTownExcavatedDawn_idle_townpeople_01` fades its persistent `absoluteNode` in from 0, lerping the anchor toward (9.30, −27.39) each frame (Mover step 3, docs/formats/telltale/chore-values.md "Transient movers").
He glides about 21 m in 0.2 s after the cut.

**Evidence.**
Wine harness in 1/41 s steps, with Townsperson15 put at (2.0085, −7.2276) and the idle restarted: (2.77, −9.34), (4.23, −13.36), (6.00, −18.25) … (9.30, −27.39) by 0.24 s, the same glide.

**Patch idea.**
Snap persistent movers to their first value when a chore restarts under a cut.
The mod Original Game Fixes corrects it, by a rule for every chore of this kind.
