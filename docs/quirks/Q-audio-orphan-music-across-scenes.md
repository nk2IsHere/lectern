---
id: Q-audio-orphan-music-across-scenes
title: A scene's music plays on after the scene closes until the next scene starts its own
where: Scene changes with music playing (e.g. Ep105 throne room night into adv_newWorld)
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 LoadScript NewWorld.lua]
---

**Shipped behaviour.**
A scene's music track without "Don't Drift Across Scene Loads" plays on as an orphan after its scene closes, until the next scene starts music of its own (docs/formats/telltale/sound-runtime.md "Music").
Ep105's throne-room fight music plays about 40 s into adv_newWorld.

**Evidence.**
Exe harness: no stop or volume change at `LoadScript("NewWorld.lua")`.

**Patch idea.**
Fade an orphaned track out when the new scene's mood differs (or set Don't Drift on fight tracks).
