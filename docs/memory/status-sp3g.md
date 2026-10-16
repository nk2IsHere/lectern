---
name: status-sp3g
description: SP3g done — look-at (Procedural_LookAt solver, runtime targets, nested additive masks), S1's glow pass (TtGlow) and toon outline (hull primitives, converter 3g-r2), first-depth shadows; D1 still registers at s = 1.000 ± 0.005
type: project
---

As of 2026-10-12 (branch `sp3g`):
- **Look-at:** `AgentWorld` (mcsm_runtime world model), `solveLookAt` + the lookAt resource kind (mcsm_chore), `Runtime.startLookAt` (runtime agents `obj_lookAt<Name>(Eyes)`), eyes chore at −598; nested mixers carry their additive mask (`MixParts.additiveMix`).
- **Look-at in the game (2026-10-16, fix-lookat):** until then only the D1 driver created targets and set `lookAtInput`, so no look-at ran in the player (it plays GameSession since 4d2) or in episodes. Now the WalkAnimator's `Eye Look-At Properties` callback (0x6df620) runs S1's own `GenerateLookAtTargets` and the session sets the solver input (`Runtime.solveLookAtsFromWorld`, "cam" = the bottom scene's camera). The D1 capture registers as 3g again (20/22 at s = 1.000 ± 0.005; NCC 33 s 0.72 → 0.83, 43 s 0.49 → 0.61, 53 s 0.44 → 0.67). Look.lua (player focus) now finds its targets too. Cost: ~0.4 ms of input + ~0.3–1 ms of axis-chore mixing per sim tick in TownFair (~50 look-ats).
- **Glow:** `TtGlow` CustomRenderPass (mcsm_look_scene, `tt_glow` shader bundle); `--glow=on|off`, `--camera=<eye>:<target>:<fovY>` player options.
- **Outline:** converter `3g-r2` hull primitives; `tt_outline*.fmat`; live outline keys; D1 draws none (creepers off by prop).
- **Shadows:** first depth (`lightNdc = fit.viewProj · F`). Receivers read a screen-space occlusion buffer blurred by S1's FX_OcclusionFilter (effect 33, post pass 22: depth/normal-aware ±3/±6-step blur, H then V): `TtShadows` draws the opaque TtMesh items' occlusion from the camera (`tt_shadow_occlusion.frag`), filters it (`tt_shadow_filter.frag`), and `tt_mesh.fmat`/outlines read `tt_occlusion` at their pixel. This removed the Wilderness combat grain (the random-lookup PCF noise); the footage shows smooth self-shadows, and the earlier "speckle is in the shipped game" note was wrong.
- **Report:** `docs/reports/2026-10-11-sp3g-lookat-glow-outline.md`; acceptance in `reports/3g/accept` on the drive.

**Why:** the user saw no head/eye tracking, no glow or creeper outline, and a broken pig-chin shadow; all four are now traced and drawn as the exe does.

**How to apply:**
- Open: the user's real-time flicker (the "I've got you" closeup: the zombie's whole back toggling lit/dark between frames) is not reproduced. Real-time dumps (2026-10-15) ruled out GPU races, tick/paint order, caster order, light changes and the per-frame refit's texel grid (visual.md, shadows). Replays diverge in real time; `--start-at` is exact, but that shot sits in a RenderDelay hold in every replay. The TownFair night-sky flicker was not shadows: the skydome's alpha-mode-5 star set was drawn as an opaque TtMesh; fixed 2026-10-15 (modes 5/8 draw additive, `tt_mesh_add.fmat`), together with per-camera clip planes (TownFair far 750, WildernessMine 1000, which reach the 750-radius skydomes; visual.md).
- Open: the occlusion pass skips outline hulls and non-TtMesh opaque materials (the exe's G-buffer draws them); it costs ~1.6 ms CPU per frame in the combat.
- Open: a residual glow mismatch at ~0.05% of D1 pixels (deterministic, in T2), look-at stage 1 (0x825ed0), outline colour correction / keyed depth write. The shadow slope bias is done: TtMesh casters write z + max(|dFdx z|, |dFdy z|) (shaders/tt_shadow_caster.frag; visual.md "Caster pass").
- GPU work needs the display awake (`caffeinate -dimsu`); after shader-only edits, delete the mirror's compiled `tt_glow` bundle before debug test builds.

Related: [[status-sp3f]], [[status-sp3e]], [[decision-sp3-runtime]].
