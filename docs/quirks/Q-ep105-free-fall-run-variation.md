---
id: Q-ep105-free-fall-run-variation
title: Free-fall framing, dust specks and look vary by chance from run to run
where: Ep105 adv_newWorld free fall, cs_freeFalling_8 at 2.267 s and amb_freeFall_1
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 adv_newWorld cs_freeFalling_8]
---

**Shipped behaviour.**
Three things differ from a given exe run by chance, not by rule.
Framing: `cam_cutsceneChore` plays its "Walk Animation - Idle" `adv_newWorld_dialogCams_drift` (13 s camera drift) from a random start and time scale (WalkAnimator 0x6dd513) drawn from the engine's never-seeded generator 0xda3f94, so its phase depends on everything drawn since launch (a 2–10 px shift).
The grey checker specks near Jesse and Isa are `fx_dustFallingDustEmitter`'s particles, spawned from the same generator.
The steered free fall's look (amb_freeFall_1) follows the panic meter (`cam_nav_freefall_newWorld_panicMeter`/`_depth`, NavCam-scrubbed from Jesse's position) and S1's AutoFocuser.

**Evidence.**
Wine oracle: with the exe's drift set to the port's time the camera rotations agree to 1e-4.
The exe draws the same dust sprite, brightness and rise speed (~38 px a frame) at other places (30-frame census, cs_freeFalling_6 8.33–9.33 s).
With the exe's Jesse, panic (0.743), depth (0.723) and the port's DOF keys set, the frames match at 1024×576 (within 0.9–3 levels).

**Patch idea.**
A deterministic seed for idle phases and particles per scene start, if run-to-run variation is unwanted.
