---
id: Q-ep107-spider-authored-jump
title: A spider jumps 2.2 m on an authored key pair 0.1 ms apart
where: Ep107 adv_badlandsTownConstruct, env_badlandsTownConstruct_amb_douseTowerSpiders_1
kind: faithful
added: 2026-11-02
evidence: [ORACLE ep107 env_badlandsTownConstruct_amb_douseTowerSpiders_1]
---

**Shipped behaviour.**
Spider01's agent resource keys `absoluteNode` (−0.146, 0.589, −6.743) at 14.2551 and (0.271, 0.537, −8.857) at 14.2552, an authored jump of 2.2 m reached at controller time about 13.965.

**Evidence.**
Wine harness, the chore forced and set frame by frame: the exe snaps Spider01 between controller times 13.962 and 13.966, the port between 13.958 and 13.966.
The exe's jump there was half as long because another chore of the debug start mixed into Spider01.

**Patch idea.**
Smooth the key pair (a 0.25 s blend).
The mod Original Game Fixes leaves it. The camera cuts at the same key. No player sees the jump.
