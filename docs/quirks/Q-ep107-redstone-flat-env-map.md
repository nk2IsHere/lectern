---
id: Q-ep107-redstone-flat-env-map
title: The redstone pile's flat environment map slides over the blocks with the camera
where: Ep107 adv_badlandsTown, env_badlandsTown_cs_townspeople_1
kind: faithful
added: 2026-11-01
evidence: [ORACLE ep107 env_badlandsTown_cs_townspeople_1]
---

**Shipped behaviour.**
`obj_pileRedstoneBadlandsTownA` draws `tile_redstoneSorenCourtyard` with the flat 2D environment map `env_environmentMapRedstoneSorenCourtyard` (mfReflectivity 1) read at R.xy.
Its bright reflection slides over the blocks as the camera moves, like a scrolling texture, and the dark centres with bright edges look broken.

**Evidence.**
Wine harness: the exe's frames at the same chore times and camera look the same, over consecutive frames too.

**Patch idea.**
Real reflections or a softer environment term for redstone (as in [Q-ep105-gold-flat-env-map](Q-ep105-gold-flat-env-map.md)).
