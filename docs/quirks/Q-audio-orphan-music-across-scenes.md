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

The mod Original Game Fixes fades it over 2 s, half a second after a scene of another script shows without music of its own.
22 recorded playthroughs of both seasons have these tracks of S1 that play on for over a second [LOCAL].

| Place | Track | Seconds | With the mod |
|---|---|---|---|
| Ep107, the lab into the headset sequence | `mus_harper4section`, under the headset's own music | 729 | fades |
| Ep105, the throne room at night into the new world | `mus_ivorFight4section` | 34 | fades |
| Ep102, the recap into the Nether | `mus_PreviouslyOn` | 5 | fades |
| Ep105, the town into the throne room | `mus_fighting5section02` | 1 | fades |
| Ep106, the graveyard into "Next time on" | `mus_themeReprise5section` | 6 | plays on over the black frame |
| The recaps of Ep106, Ep107 and Ep108 | the track of the recap | 4 to 64 | plays on through the scenes of the recap |

A scene that asks for the same track takes it over, also while it fades. S2 pauses such a track and takes it over at once.
