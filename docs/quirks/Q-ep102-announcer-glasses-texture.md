---
id: Q-ep102-announcer-glasses-texture
title: The announcer's glasses use the grey DXT1 lens texture of the PC data
where: Ep102, the announcer's glasses
kind: enhancement
added: 2026-10-22
evidence: [LOCAL]
---

**Shipped behaviour.**
The Ep102 PC data has grey DXT1 lenses on the announcer's glasses.
Later episodes (the Minecraft104 sets) carry an ARGB8 copy of the texture with red and blue lenses, as Xbox footage shows.
The port keeps the PC DXT1 texture.

**Evidence.**
Both texture copies read from the archives.

**Patch idea.**
Not in Original Game Fixes. The texture `skM1_announcer` with the red and blue lenses is in the converted data of Ep104
alone, and Ep102 reads its own and the season's. The correction needs a layer under Ep102 that has this one texture of
Ep104, as the texture packs have layers for some files only (`SliceOverlays`), and it holds for a player who has both
episodes. 772 textures of S1 have two copies of one size in the converted data, a compressed one and one that is not, thus
such a layer could give each of them its better copy [LOCAL].
