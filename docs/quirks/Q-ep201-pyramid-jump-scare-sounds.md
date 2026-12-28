---
id: Q-ep201-pyramid-jump-scare-sounds
title: Jumping off the pyramid, the falling-sand sounds stop at once and the riser stinger comes in full mid-build
where: Ep201 adv_caveWonders, env_caveWonders_amb_fallingSand_1 into env_caveWonders_amb_grabLip_1 (the E prompt as Jesse jumps)
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Cave Wonders debug start, grabLip: data/evidence/glovesnd/d2/exe_vs_main_grablip.txt] [LOCAL env_caveWonders_amb_grabLip_1.chore]
---

**Shipped behaviour.**
The falling-sand chore fades its rumble loop out by itself, and its explosions and stone hits still sounding are stopped at once (FMOD's immediate stop) in the frame `env_caveWonders_amb_grabLip_1` starts.
The next frame the jump's `mus_riserStinger_Big01` starts 1.516 s into its waveform at volume 0, and at the E prompt's success the chore jumps to its QTE marker (1.478 s), so the riser goes from silence to 1.38 in one step; the slow-motion whoosh and the Heckmouth thunder follow as their emitters' turns come.
So the scene's scare sounds end with a cut and the riser enters already well into its rise.

**Evidence.**
The port sends the same starts, stops and volumes in the same frame order, the riser's start offset included (the exe's `setTimelinePosition(1516)`); the owner's route and the exe's run differ only in when the prompts were pressed (`exe_vs_main_grablip.txt`).

**Patch idea.**
Start the riser from its beginning a beat earlier, and let the falling-sand explosions ring out.
The mod Original Game Fixes lets the explosions and stones ring out or fade, by the rule for the sounds of a chore that ends. The riser still comes in mid-build.
