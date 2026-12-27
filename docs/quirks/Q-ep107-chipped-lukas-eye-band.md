---
id: Q-ep107-chipped-lukas-eye-band
title: Chipped Lukas's red eyes show a darker band that moves with his eye darts
where: Ep107 adv_badlandsTown, cs_pamaDownloads_6 at 2.4 s
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 cs_pamaDownloads_6]
---

**Shipped behaviour.**
The PAMA intro's logic node sets `skM1_lukas - Texture` to `skM1_lukasChipped` (Lukas is chipped at `cs_pamaLearns_16`), a texture that paints the eyes red.
His eye darts (`lukas_eyes_default`) still slide the eye texture, so a darker red band moves inside each red eye.

**Evidence.**
Wine harness with the same texture, consecutive frames: the exe shows the same moving band.

**Patch idea.**
Not in Original Game Fixes, as it is the look of the chipped eyes. `skM1_lukasChipped` paints the iris bright red and the
white of the eye dark red. The dark bands beside the iris are the white, and they move with the glance as in every
character's eyes. [LOCAL textures]
