---
id: Q-ep201-prismarine-soldier-noisy-skin
title: The sea temple's prismarine soldiers have a speckled, noisy-looking skin up close
where: Ep201 adv_seaTempleInterior, the `Prismarine Soldiers` statues (e.g. the zoomed shot of env_seaTempleInterior_cs_EXIT_1 after the door puzzle)
kind: faithful
added: 2026-11-18
evidence: [ORACLE2 ep201 Sea Temple Interior debug start, the soldier moved into the opening dialog's shot: data/evidence/look5/oracle/soldier3] [LOCAL skM1_prismarineSoldier_skin.d3dtx]
---

**Shipped behaviour.**
`skM1_prismarineSoldier_skin` is a 128 × 128 RGBA8 texture whose head and arm texels each take a different shade of cyan (values 6 to 156 in red), and its `.d3dtx` sampler state (0x11: wrap, unfiltered) asks for point sampling, so a close or zoomed shot shows every texel as a hard square of its own shade.
The soldiers' head mesh samples only that texture (with its glow mask for the eyes); no chore or script swaps it.

**Evidence.**
Minecraft2.exe draws the soldier's head as the same mosaic of hard-edged light and dark texels (`soldier3/f000241.png`), as the port does in the owner's frame (run 20261118-135501, dump 6, 873.0 s); side by side in `data/evidence/look5/sbs/statue_exe_port.png`.

**Patch idea.**
Done in Original Game Fixes ([look](../areas/look.md) "Corrections of the original games"). The skin starts at its second
mip level, which has one shade for each square of two texels. The eyes of a statue are a little lighter, as the game's
second level has them. Not seen in the running game: a soldier that is awake.
