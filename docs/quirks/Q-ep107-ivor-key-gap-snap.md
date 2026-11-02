---
id: Q-ep107-ivor-key-gap-snap
title: Ivor snaps back for one frame in a sub-millisecond gap between two clips
where: Ep107 adv_badlandsTown, env_badlandsTown_pamaIntro_cs_Exit_1 at 23.3956 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 env_badlandsTown_pamaIntro_cs_Exit_1]
---

**Shipped behaviour.**
Between the turn clip's contribution falling 1 → 0 (23.395563–23.395662 s) and the run clip's rising 0 → 1 (23.395662–23.395805 s), neither is fully applied.
For those 0.24 ms Ivor's movers mix toward his anchor at the turn's start (105.09, 55.20), so a frame that lands there shows him snapped back.

**Evidence.**
Wine harness in 20 µs steps: the exe at 23.39567 s reads Ivor at (105.087, 55.195), the port (105.085, 55.200), and its frame shows the same pose.

**Patch idea.**
Close the key gap (move the run's rise onto the turn's fall).
