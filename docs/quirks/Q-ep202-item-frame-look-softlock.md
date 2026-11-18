---
id: Q-ep202-item-frame-look-softlock
title: Looking at a Ride A item frame before holding a diamond or a spider eye leaves the game in a cutscene for good
where: Ep202 adv_wonderlandRideA, obj_logicalItemFrame1–5 used in the free walk with neither item in the inventory
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, the frame's verb used as Reticle.lua uses it]
---

**Shipped behaviour.**
With no diamond and no spider eye, an item frame offers one reticle verb, Look At (the agent's verb preset, its target node `use_itemFrame1`), as `ReticleVerbs_BuildVerbData` builds it.
Its node leads to a reticle choices node whose two choices (diamond, Spider Eye) need those items, so none registers, and the indefinite wait after it never retires: the game stays in Cutscene mode with nothing to answer.
The spider eyes come from a chest (`use_chest` gives five), the diamonds later.

**Evidence.**
In Minecraft2.exe, from the debug start, the frame's verbs are "Look At" with 0 diamonds and 0 spider eyes; the verb used as Reticle.lua uses it (`ReticleVerbs_SetActiveVerb`, `Navigate_PathToAndUseAgent` with its target node) walks Jesse there and the mode is Cutscene from 300 frames on, still 3,000 frames later (`data/evidence/ep202/oracle/item_frame_reticle.txt`, `oracle/if3`); the port does the same on the same steps (`if3/log.txt`).
Whether a player's reticle can select a frame then (its reach, its place on screen) was not checked.

**Patch idea.**
Offer no verb on a frame while none of its choices is visible (ReticleVerb.lua's own "no visible children" case).
