---
id: Q-ep202-item-frame-look-softlock
title: An item frame of Ride A used with neither a diamond nor a spider eye leaves the game in a cutscene for good; no player can reach it
where: Ep202 adv_wonderlandRideA, obj_logicalItemFrame1–5 used before the chest gives the spider eyes (only by a direct use, as a debug script does)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep202 Wonderland Ride A (Petra) debug start, the frame's verb used as Reticle.lua uses it; the frames' visibility from the debug start, after a Continue and after use_chest]
---

**Shipped behaviour.**
With no diamond and no spider eye, an item frame offers one reticle verb, Look At (the agent's verb preset, its target node `use_itemFrame1`), as `ReticleVerbs_BuildVerbData` builds it.
Its node leads to a reticle choices node whose two choices (diamond, Spider Eye) need those items, so none registers, and the indefinite wait after it never retires: the game stays in Cutscene mode with nothing to answer.

**When a player meets it: never.**
The frames' group `group_logicalItemFrames` is hidden (`Group - Visible` false) from the scene's start, and a hidden agent gets no reticle dot and is no reticle candidate (ReticleSelection.lua's candidate and dot checks), so neither the pointer nor the reticle can select a frame, wherever Jesse stands and however the camera pans.
`use_chest` shows the group in the same node chain that gives the five spider eyes (checkpoint, the chest's exchange, Spider Eye +5, then the group shown and the chest no longer selectable), so the frames become usable only with five eyes in hand.
Every frame starts as "diamond" (`logic_game_act2.prop`), and a swap gives one item for the other, so from then on the eyes held equal the frames showing a diamond and the diamonds held equal the frames showing an eye: whichever frame a player looks at, the choice it needs is there.
A checkpoint reload restores the inventory and the frames' states together (both are logic), so a death keeps the pair consistent.
Only a direct use of a frame's verb before the chest (a debug script, `Navigate_PathToAndUseAgent` with its target node) meets the lock.

**Evidence.**
In Minecraft2.exe, from the debug start, the frame's verbs are "Look At" with 0 diamonds and 0 spider eyes; the verb used as Reticle.lua uses it walks Jesse there and the mode is Cutscene from 300 frames on, still 3,000 frames later (`data/evidence/ep202/oracle/item_frame_reticle.txt`, `oracle/if3`); the port does the same on the same steps (`if3/log.txt`).
In Minecraft2.exe the group is hidden and the five frames hidden with no dot through the debug start's cutscenes and free walk and after a Continue past the statue; `use_chest` shows them in the frame that gives the five eyes (`research/2026-11-20/ep202k/cb.txt`, `data/evidence/ep202k/exe/cb1`).
The port, played with the mouse and keyboard's device events from Ride A's start for 700 s (`runs/if1`) and from the save after the statue through the chest (`runs/if2`, frames preferred first): the frames stay hidden with no dot until the chest's eyes, the driver's reticle never selects one before, and from the chest on eyes plus diamonds stay at five.

**Patch idea.**
None needed for play; for robustness, offer no verb on a frame while none of its choices is visible (ReticleVerb.lua's own "no visible children" case).
