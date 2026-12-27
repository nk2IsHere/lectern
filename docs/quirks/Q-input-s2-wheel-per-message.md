---
id: Q-input-s2-wheel-per-message
title: One wheel event per scroll message, which a touchpad's stream turns into many
where: S2 free build's inventory (Ep201 BeaconTown statue), and every S2 list the wheel steps
kind: faithful
added: 2026-11-11
evidence: [EXE2 0x14093fcbc, 0x14093fd01] [LOCAL Inventory.lua, Button.lua]
---

**Shipped behaviour.**
The exe's WM_MOUSEWHEEL handler posts one 0x321 (delta below 0x8000, zero included) or 0x322 per message, whatever the delta's size.
In free build each one steps the inventory's selection by one item, wrapping (Inventory_OnWheelUp → Buttons_OnUp → MoveSelection), so a touchpad, which sends a stream of small-delta messages, runs through the list.

**Evidence.**
The handler takes `wParam >> 16` and picks the code at 0x14093fcdb; nothing accumulates the delta.
The port posts one code per mouse-wheel notch, and for a trackpad one per 40 points of travel (one wheel line as Flutter's macOS embedder sizes it; momentum dropped), so the owner's two-finger strokes at 623.8–627.9 s posted 6–17 codes each and the selection wrapped around the eight items (`$MCSM_DATA/evidence/ui201/probe/wheel_selection.txt`: icon 3 → 5 → 6 → 7 → 5).

**Patch idea.**
A coarser trackpad step (or one code per stroke) for lists that step one item per code.
The mod Original Game Fixes corrects it for a trackpad: the first item of a stroke comes after 40 points as before, each further one after 160.
A mouse wheel keeps one item for each notch.
