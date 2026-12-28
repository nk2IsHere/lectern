---
id: Q-ep202-rollercoaster-cart-light-snap
title: The light around the roller coaster's cart goes out in one frame in the wide duck shot
where: Ep202 adv_wonderlandRollercoaster, env_wonderlandRollerCoaster_amb_duck_2 at about 12.5 s (Lukas's path; the wide shot of the cart on the track)
kind: faithful
added: 2026-11-20
evidence: [ORACLE2 ep202 Wonderland Roller Coaster debug start with `2 - Chose Lukas`, amb_duck_2 at 12.43–12.60 s]
---

**Shipped behaviour.**
In the wide shot of the cart running down the track, the blue light patch on the rails around the cart is there at 12.47 s and gone at 12.50 s, a one-frame change of the scene's lighting rather than a fade.

**Evidence.**
Minecraft2.exe's frames every 1/30 s from 12.43 s show the patch through 12.47 s and none from 12.50 s; the port's replay of the playtest's route loses it between 12.55 and 12.56 s at the playtest's 60 frames a second (`$MCSM_DATA/evidence/ep202r/sbs/d14_exe_port.png`, exe `oracle/rcl`, port `cap/d14`).

**Patch idea.**
Fade the cart light's intensity over a few frames where its key drops it.
The mod Original Game Fixes leaves it. No light of the scene changes at that time in the chore. The cause is open.
