---
id: Q-ep107-last-cauldron-button-qte
title: The last cauldron beat is a button QTE where the beats around it point at objects
where: Ep107 adv_labMesaUnderground, amb_lastCauldron
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 amb_lastCauldron]
---

**Shipped behaviour.**
The node sets `QTE Prompt - 1` = `a`, a button QTE (E on the keyboard).
The bucket and rose beats around it (`amb_grabBucket`, `amb_grabRose`) point at an object instead (`obj_bucketWater`, `obj_flowerRose`).
A note in the dialog beside the beat asks for the same: "Action Reticle to dump the bucket into the last Cauldron".

**Evidence.**
Wine harness: the exe shows the same E prompt.

**Patch idea.**
Make it a point-to-action QTE on the last cauldron, like the beats around it.
The mod Original Game Fixes corrects it.
