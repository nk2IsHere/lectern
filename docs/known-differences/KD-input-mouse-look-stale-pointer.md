---
id: KD-input-mouse-look-stale-pointer
title: Mouse-look counts a stretch of pointer travel twice when an event from before the pointer's re-centring arrives after the game's
where: S2's mouse reticle (every free walk and reticle choice), on macOS
size: up to one frame's pointer travel added again, on most moving frames
added: 2026-11-11
evidence: [EXE2 0x1402039c0] [LOCAL route analysis]
---

**Difference.**
The exe re-centres the pointer with SetCursorPos inside the frame and resamples it at the next dispatch, so every stretch of travel counts once.
The port re-centres the game's cursor at once but warps the host's pointer only when the frame's answer reaches the UI; pointer events the OS made before that warp still carry the old position, so the next frame reads the travel since the last re-centring again.
In the owner's Ep201 run (440–620 s and 1100–1200 s) 827 of 967 first pointer events after a moving frame continue from the previous frame's position instead of from the centre.

**Evidence.**
`$MCSM_DATA/runs/20261111-014924/route.jsonl` (the host cursor per frame); the player's warp path in `realtime_input.dart` (`_cursorSet`).
Not reproducible in an unattended run, which never moves the user's pointer.

**Status.**
Open: feed the game the pointer's travel since the warp (event timestamps against the warp's), checked in an attended run.
