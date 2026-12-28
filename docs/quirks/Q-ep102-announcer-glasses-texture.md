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
Take the uncompressed copy of a later episode.

The mod Original Game Fixes does so for 286 textures that Season One holds twice, among them `skM1_announcer` (`mods/fixes/s1/borrow.yml`).
Both copies of a pair were decoded and compared. A texture is in the list when at least 1 % of its texels differ by more than 16 of 255 while the mean colours of its blocks of 4 by 4 texels are nearly the same. DXT1 keeps those means, and another picture does not. Pairs that are other pictures are left out, such as Petra's face as she is sick and Jesse's armor of Ender [LOCAL].
Ep101 to Ep103 get 192 to 242 of them, Ep104 to Ep108 at most 22.
A player without the later episodes keeps the texture of the episode.
