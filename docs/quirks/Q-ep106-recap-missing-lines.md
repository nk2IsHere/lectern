---
id: Q-ep106-recap-missing-lines
title: Two Ep106 recap lines have no subtitle or voice because their language files aren't mounted
where: Ep106 recap (PreviouslyOn copies of Ep105 scenes)
kind: faithful
added: 2026-10-27
evidence: [ORACLE ep106 recap]
---

**Shipped behaviour.**
Two recap lines live only in Ep105's language files, which Ep106's resource sets don't mount.
The exe shows no subtitle and plays no voice for them.

**Evidence.**
Exe harness through the Ep106 recap: neither line is shown or heard.

Ep107's recap has the same two.
Ivor's line (367415619) is a second copy of 367636481, which plays half a second later. Jesse's "That's... not what I was expecting." (367456773) has no other copy [LOCAL].

**Patch idea.**
Mount or copy Jesse's line (voice and text) for the two recaps.
The mod Original Game Fixes corrects it.
