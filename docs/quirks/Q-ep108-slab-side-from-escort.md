---
id: Q-ep108-slab-side-from-escort
title: Slab's side is decided by the escort detour, not by the persuasion in the arena
where: Ep108 adv_arenaWalls, env_arenaWalls_cs_gladsRushIn_4 (and env_snowyVillagePond's escort)
kind: story
added: 2026-11-02
evidence: [LOCAL]
---

**Shipped behaviour.**
On the escort, env_snowyVillagePond `cs_chatWithMiner` (the detour that makes Slab late) sets logic_game `ce5685c4ff1bf866`; env_arenaWalls conditional `1c5a21c658cf48f6` reads it.
Set: `cs_gladsRushIn_19` + `_42` ("I think I need some time to be my own boss") and Slab leaves.
Not set: `cs_gladsRushIn_20` ("That was real considerate"), and the branch sets `a70030963a356796` (Slab joined), read later in the battle, the podium, the portal-hallway return and the treasure room.
The persuasion rounds are flavour: choices node `06f7fef855136916` sets nothing; choices node `caa7bc226cd2954b` sets `069bfaab7d1eda51`, which only picks Slab's reply (conditional `888d3cb5a386e2f7`), and "Step aside" adds a reply line (`cs_gladsRushIn_43`).
The other gladiators' side depends on none of it.

**Evidence.**
The dialog flow read from the shipped dlogs (choices, logic keys and the conditionals that read them).

**Patch idea.**
Story mod: let rudeness here (`stepAside`, the insults) and a failed persuasion count against Slab joining, alongside the escort key, and let the gladiators who aren't persuaded fight Jesse in the walls battle.
