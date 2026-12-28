---
id: Q-ep201-grab-llama-jump
title: Lluna, with Jesse holding her, jumps about 14 cm in one frame as the grab-the-llama shot settles
where: Ep201 adv_caveWonders, env_caveWonders_cs_amazingCave_1 at 1.176 s (its embedded bg_caveWonders_amb_grabLlama_embedded)
kind: faithful
added: 2026-11-17
evidence: [ORACLE2 ep201 Cave Wonders debug start, amazingCave_1 stepped at 1/120 s: data/evidence/playfix/oracle/grab1] [LOCAL bg_caveWonders_amb_grabLlama_embedded.chore]
---

**Shipped behaviour.**
The embedded grab chore ends Jesse's and Petra's walks at 1.176 s, and there the chaos-grab sub-chore's targeted `absoluteNode` takes Lluna from her agent resource's place (−12.541, 3.0, 97.103) to its own second key (−12.588, 3.0, 97.235).
Lluna's place steps by 0.14 m between two frames with no camera cut, and Jesse's held pose moves with her, so the pair visibly jumps left in the shot while Petra and the camera move on smoothly.

**Evidence.**
The exe stepped through the moment gives Jesse's, Petra's and Lluna's places frame for frame as the port's replay of the owner's route (Lluna's step between chore times 1.175 and 1.183), and the picture jumps on the same frame in both (mean frame difference 10.6 against about 2.5 around it) [ORACLE2 `$MCSM_DATA/evidence/playfix/oracle/grab1` frames 3787–3788, `research/2026-11-17/playfix/grab_llama.txt`; port `$MCSM_DATA/evidence/playfix/d3_port_positions.txt`].
Side by side: `$MCSM_DATA/evidence/playfix/sbs/grab_llama_jump_exe_vs_port.png` (exe above, port below, before and after).

**Patch idea.**
Key Lluna's agent resource at 1.176 s onto the sub-chore's place, or ease the sub-chore's first key into its second.
The mod Original Game Fixes corrects it.
