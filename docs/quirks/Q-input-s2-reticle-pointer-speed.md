---
id: Q-input-s2-reticle-pointer-speed
title: S2's mouse reticle moves exactly as far as the system pointer does
where: S2 free walk and every reticle choice (Ep201 BeaconTown)
kind: faithful
added: 2026-11-11
evidence: [EXE2 0x1402039c0, 0x140322560] [LOCAL ReticleController.lua]
---

**Shipped behaviour.**
ReticleController.lua's UpdateMouse moves the reticle by the cursor's change since the last frame and re-centres the cursor (`CursorSetAtScreenCenter`), with no gain of its own and no sensitivity setting in S2's options.
The exe's cursor is the pointer's position in whole pixels less the render area's origin, divided by the render size, so the reticle crosses the screen when the system pointer would; a touchpad's slow strokes move it as little as they move the pointer.

**Evidence.**
`CursorGetPos` reads the cursor at 0x1402039c0 and normalises it at 0x140322560 (pixels over the render size); `CursorEnableRelativeMode` is a no-op (formats/s2/bindings.md).
The port, replayed to the owner's moment (Ep201 479.6 s) with one cursor step of 0.1, moves the reticle by 0.1000 (0.2745 → 0.3747), then lets it drift as the stick-to-world pan cam follows: `$MCSM_DATA/evidence/ui201/probe/r10_move.jsonl`, `ret.lua`.

**Patch idea.**
A reticle gain in the F1 panel's settings, multiplying the cursor's change in UpdateMouse.
