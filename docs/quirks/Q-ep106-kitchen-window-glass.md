---
id: Q-ep106-kitchen-window-glass
title: Window glass shows bright pane edges, an edge-on dark strip and uneven panes
where: Ep106 adv_creepyMansionExterior, the kitchen window in cs_toTheWindow_2
kind: faithful
added: 2026-10-30
evidence: [ORACLE ep106 cs_toTheWindow_2]
---

**Shipped behaviour.**
The window glass (`obj_glassWindowSingle*`) is a flat translucent pane per block, with a pale diagonal streak texture and an environment-map sheen.
The kitchen shows through with the panes' top edges as bright horizontal lines, a side pane seen edge-on as a darker vertical strip, and the lower pane darker than the upper one.

**Evidence.**
Wine oracle, cs_toTheWindow_2 at 6.60 s with the camera 6 cm from the reported one: the exe shows the same lines, strip, streaks and shading.
The Ep105 lava-room glass has the same verdict.

**Patch idea.**
The bright lines are done in Original Game Fixes ([look](../areas/look.md) "Corrections of the original games"). Each
pane is a box of 1 by 1 by 0.0625 metres, and the lines are the rims between two boxes. The panes draw without them.
The streaks, the sheen and the shading of the panes stay.
