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

**Built and measured (perf3, 2026-10-27; [[status-perf]] "perf3"):**
- The single G-buffer pass already existed on Metal (the occlusion pass is the depth prepass since flutter_scene P15, 2026-10-20). On Linux/Windows it was gated on macOS, so GLES/Vulkan drew solid geometry three times; it now follows the engine's feature bits (Metal, GLES bit 128, Vulkan). Linux RTX TownFairHall: UI loop 14.3 → 12.0 ms (Vulkan), 14.2 → 10.8 ms (GLES).
- Instanced draws exist for every pass: shadow maps across atlas tiles (viewport arrays), the G-buffer pass (skinned, joint-pool base per instance), the colour pass (TtMesh constants per instance, flutter_scene P38). Frames byte-identical with each on (11 capture sets).
- Only the shadow maps' instancing is on by default (`--instancing=on`): crowds' meshes are drawn into 20+ tiles. The G-buffer's and the colour pass's instanced draws measured 0.05–0.2 ms slower than the draws they replace on Metal, GLES and Vulkan, because draws cost ~0.6 µs in the engine since mcsm7 and the grouping work per item is about as large; they stay switchable (`--instancing=all`, or a list) for slower drivers (the UHD 620's per-draw cost is 3–9 µs).
- Metal compiles shaders with fast math: an expression change in a shared shader body (even adding a 0 read from a uniform) changed vertex bits. Instanced variants keep the body's arithmetic exactly and read only their inputs from elsewhere; captures prove the bits.
