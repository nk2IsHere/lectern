---
id: Q-ep203-speakerbox-lava-line
title: The warden's "or else they get the lava" plays at once when the speaker box is looked at; no timer holds it
where: Ep203 adv_prisonMaze, the free walk after cs_Enter (env_prisonMaze.dlog's speaker-box node, env_prisonMaze_cs_Enter_14)
kind: faithful
added: 2026-11-22
evidence: [ORACLE2 ep203 Prison Maze debug start, the free walk with no input] [LOCAL env_prisonMaze.flow.json]
---

**Shipped behaviour.**
The free walk's speaker box (`obj_logicalSpeakerbox`, its `use_speakerbox` node: a reticle choice "Look At" with no timer) plays `env_prisonMaze_cs_Enter_14` as soon as it is chosen: the warden's "The guest will kindly follow the orange line… Or else they get the lava." and Jesse's "Geez, got it! Point made!".
No other node plays that line, and nothing plays it on a timer: left alone for 12 s, the exe's free walk plays no warden line.

**Evidence.**
The owner's route moves the reticle onto the speaker box at 157.07 s (hull distance 0.01) and clicks at 157.41 s; the line starts on the next frame (route_lua with ReticleSelection.lua's fields, `$MCSM_DATA/evidence/audio2/oracle/maze` for the exe's free walk: the speaker box and the orange line valid, no line).
The node's start is `use_speakerbox` by its name's hash (`a461cea1fc5d6388`), the useable's name being `speakerbox`.

**Patch idea.**
None: the look-at is the player's.
