---
id: Q-ep107-timelock-music-cut
title: The opening's timelock music is cut dead when the master cut ends
where: Ep107 adv_portalHallway, end of env_portalHallway_cs_Enter_1 (master cut 93.5 s)
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 env_portalHallway_cs_Enter_1]
---

**Shipped behaviour.**
The opening's `mus_107CreditsTimelock` (97.25 s, no AHDSR, no Stop Trigger) is a sound resource of the master cut and still has about 6 s to play when the cut ends.
The exe's StopChannel decides on no ring-out (position 90.99 s, tolerance 0.5) and sends `stop(ALLOWFADEOUT)`, which cuts it at once.
0.03 s later `amb_PortalHallway_lp` rises over 0.25 s, and at 0.28 s `cs_onFire_1`'s `mus_cave5section` starts at volume 0 and creeps up (0.01 at 0.6 s, 0.09 at 1.2 s).

**Evidence.**
Wine harness event stream against the port's bridge commands: the same commands at the same times.

**Patch idea.**
Let the timelock track play out, or fade it over about 1 s at the cut end.
The mod Original Game Fixes fades it over 1.5 s, by the rule for the music of every chore that ends.
