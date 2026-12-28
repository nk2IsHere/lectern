---
id: Q-ep201-who-runs-petra-slide
title: Petra slides back to her place while she turns to hide, in the sea temple's "who runs" talk
where: Ep201 adv_seaTempleInterior, env_seaTempleInterior_cs_whoRuns_2 at 2.13–2.61 s
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior debug start, cs_whoRuns_2 played from 1.9 s]
---

**Shipped behaviour.**
`cs_whoRuns_2` gives Petra no blocking; her turn-to-hide clip (under its targeted-blocking T) and her idle clip fade out together over 2.13–2.61 s, and nothing of the chore drives her Mover after them.
As their weight falls the Mover eases her from T ∘ clip back to the place she stood before the chore, a slide across the floor while her feet turn.

**Evidence.**
In Minecraft2.exe she moves from (3.248, −7.605, 0.287) at 2.167 s to (2.327, −0.239, 105.745) at 2.633 s, the port's same play ends on the same place to the millimetre (`data/evidence/origin/oracle/d7/d7/frames.jsonl`, `data/evidence/origin/routes/d7_petra.port.txt`).
The exe starts the slide from half way (a moverless clip of the same priority shares the weight), so its slide is about half the port's: [KD-ep201-mover-same-priority-clip-weight](../known-differences/KD-ep201-mover-same-priority-clip-weight.md).

**Patch idea.**
Key Petra's blocking at the turn's end place from 2.13 s.
The mod Original Game Fixes corrects it.
