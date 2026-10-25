---
name: decision-instance-everything
description: Rendering rule — whatever can be instanced is instanced (crowds, repeated scenery/props, shadow-map casters), as long as frames stay byte-identical
type: project
---

User, 2026-10-25, while discussing TownFairHall's ~473 shadow-map draws a frame: "can we combine these draws?", then "in general crowds if possible should be instanced too", then "in general, what is instanceable should be instanced".

**Why:** per-draw CPU cost on the UI thread (~5 µs a draw: binding and pipeline choice in our Dart code, plus engine encoding) is the main reason crowds and wide shots stay over the 60 fps target ([[goal-60fps]]); fewer, larger draws cut it directly.

**How to apply:**
- Every pass (occlusion, prepass, scene, shadow maps, glow) groups draws that share mesh + material/pipeline into instanced draws: per-instance transform, joint-texture offset for skinned meshes, per-agent look constants, and for shadow maps the atlas tile and light matrix.
- Fidelity first: frames must stay byte-identical (the same depth and colour per pixel). Translucent draws are instanced only where the exe's back-to-front order is kept.
- Goes with the mcsm7 engine work (recorded draws); measure both together.

Related: [[status-perf]], [[decision-native-rust]].

**Same discussion (2026-10-25):** the port draws solid geometry three times (depth prepass, occlusion pass, main pass) where the exe draws it twice (G-buffer: depth + normal; then the main passes). User: redrawing three times isn't a good idea. Plan: one MRT G-buffer pass in place of the prepass + occlusion pass, read by the occlusion filter, shadows, glow and gobos; frames byte-identical. No full deferred lighting (S1 shades per object/vertex with SH and light groups).
