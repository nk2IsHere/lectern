---
name: status-sp3g
description: SP3g done — look-at (Procedural_LookAt solver, runtime targets, nested additive masks), S1's glow pass (TtGlow) and toon outline (hull primitives, converter 3g-r2), first-depth shadows; D1 still registers at s = 1.000 ± 0.005
type: project
---

As of 2026-10-12 (branch `sp3g`):
- **Look-at:** `AgentWorld` (mcsm_runtime world model), `solveLookAt` + the lookAt resource kind (mcsm_chore), `Runtime.startLookAt` (runtime agents `obj_lookAt<Name>(Eyes)`), eyes chore at −598; nested mixers carry their additive mask (`MixParts.additiveMix`).
- **Glow:** `TtGlow` CustomRenderPass (mcsm_look_scene, `tt_glow` shader bundle); `--glow=on|off`, `--camera=<eye>:<target>:<fovY>` player options.
- **Outline:** converter `3g-r2` hull primitives; `tt_outline*.fmat`; live outline keys; D1 draws none (creepers off by prop).
- **Shadows:** first depth (`lightNdc = fit.viewProj · F`).
- **Report:** `docs/reports/2026-10-11-sp3g-lookat-glow-outline.md`; acceptance in `reports/3g/accept` on the drive.

**Why:** the user saw no head/eye tracking, no glow or creeper outline, and a broken pig-chin shadow; all four are now traced and drawn as the exe does.

**How to apply:**
- Open: a residual glow mismatch at ~0.05% of D1 pixels (deterministic, in T2), look-at stage 1 (0x825ed0), outline colour correction / keyed depth write. The shadow slope bias is done: TtMesh casters write z + max(|dFdx z|, |dFdy z|) (shaders/tt_shadow_caster.frag; visual.md "Caster pass").
- GPU work needs the display awake (`caffeinate -dimsu`); after shader-only edits, delete the mirror's compiled `tt_glow` bundle before debug test builds.

Related: [[status-sp3f]], [[status-sp3e]], [[decision-sp3-runtime]].
