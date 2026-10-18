---
name: status-render-quality
description: Render Quality as a setting (fix-renderquality, 2026-10-18) — S1 keeps it only in its prefs (no menu control; S2 has one), two exe levels, every reader traced; the port applies the DOF switches, the level-1 frame/shaders/SMAA are open
type: project
---

Branch `fix-renderquality` (from sp4 4943416). Format facts: docs/formats/visual.md "Render Quality" and the Anti-aliasing correction.

- **What S1 has:** the prefs key `Render Quality` (1–9, default 7 from project_settings.prop), read once per process by Project.lua → `RenderSetCurQualityLevel` → exe level 0 (≥ 7) or 1. **S1's menus have no control for it** (Graphics: Texture Quality, FX anti-aliasing, Windowed, Resolution); S2 added one. The oracle VM runs at level 0 (no key in its prefs.prop).
- **Level 1 is a different frame**, not a DOF tweak: no G-buffer / deferred shadow occlusion / occlusion filter, shadows drawn as their own pass, 512² shadow maps, LDR back buffer (no RGBM), its own shader programs for most effects, FXAA instead of SMAA, quarter-wide DOF blur targets with the half step (so the DOF blur reaches as far as level 0's). Checked in the exe at Render Quality 6 and 7 (cdb dump of the level, masks, RT records, post source; treehouse shots in `data/reference/oracle/renderquality/`).
- **Port:** the level comes from S1's own Project.lua (bound `RenderSetCurQualityLevel`/`RenderGetCurQualityLevel`); `SavePrefs` now writes `props/prefs.prop.json` in the user store (it was a constant before, so the options menu's settings never persisted); the F1 panel's Render Quality control writes the pref, saves and applies at once; `--render-quality=<1-9>` pins it per run; captures without a store draw level 0 (D1 identical). The look applies only the DOF switches at level 1; `MCSM_DOF_QUALITY` is gone (`MCSM_DOF=off` stays).
- **Corrections found:** the DOF agent's "footage matches quality 1" used level-0 target sizes with the level-1 step (half the blur); with the exe's level-1 targets the blur is nearly the same as level 0 (treehouse 20 s: PSNR 59 dB), so the footage's weaker blur is not Render Quality. The shipped PC default draws **SMAA** (prefs `FX anti-aliasing` true, type 0, level 0); the port has no SMAA.
- **Open, for the user:** whether to add a Render Quality entry to the game's own Graphics menu (S2-style; S1 has none), whether to port the level-1 frame and shaders, and SMAA at level 0.

Related: [[status-playtest]], [[reference-exe-oracle]], [[status-save-load]].
