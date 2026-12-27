---
id: Q-ep107-zombie-pop-behind-fence
title: A zombie pops into the shot behind the fence when its walk clip starts
where: Ep107 adv_badlandsTown, amb_rollAway_1 at 2.383 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 amb_rollAway_1]
---

**Shipped behaviour.**
`amb_rollAway_1` shows Zombie04 at 1.747 s where the dodge left it ((1.28, 0, −17.66), out of shot).
It starts the zombie's walk clip at 2.383 s with its targeted frame at (66.53, 0.51, 44.32), in the shot, so the zombie pops in.

**Evidence.**
Wine harness after the same dodge inputs, then `cs_failHelpIvor`: Zombie04 at (1.281, 0, −17.664), then at (66.537, 0.514, 44.317) from 2.4 s, the same pop.

**Patch idea.**
Place Zombie04 at its walk start before showing it, or fade it in.
The mod Original Game Fixes corrects it.
