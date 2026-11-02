# perf3: one G-buffer pass everywhere, instanced draws

Status: decided and built 2026-10-27.
The merged G-buffer pass runs on every backend with multiple colour targets; only the shadow maps' instancing is on by default (the G-buffer and colour-pass instancing are built but measured slower).

## Decision

The last structural performance round for the crowd and mesh-heavy scenes, with frames, events and audio byte-identical and every backend chosen by the engine's feature bits (docs/memory/decisions.md: instance where it measures faster).
- One G-buffer pass on every backend, as the exe draws it: on Metal the shadow occlusion pass already was the depth prepass; GLES and Vulkan still drew solid geometry three times (prepass, occlusion, colour).
- Instance what repeats: every shadow-map draw in the heavy scenes is a skinned character, and characters of one rig share geometry.
- Kept as the exe has them: no encoded-normal target (no pass reads one; the gobos encode the normal in the occlusion shader) and a separate Glow pass (LESSEQUAL over the G-buffer depth lets glow win depth ties, which a G-buffer target can't).

## Current design

- **Merged G-buffer pass:** `TtShadows` takes the exe layout and the merged pass wherever a pass binds several colour targets (`mcsmMultipleColorAttachments`: Metal, GLES with engine bit 128, Vulkan); caster rows come from a uniform block on Metal and Vulkan and from the info texture on GLES (`tt_shadow_occlusion8t*.frag`); the glow mask follows it.
  Without MRT (GLES on the stock engine) the passes run apart.
- **Joint pool** (flutter_scene P36): a second copy of the joint matrices of the skins an instanced pass draws, in one RGBA32F texture (a ring of 3, grown as needed), uploaded by direct write or blit before submission.
  Only instanced passes read it; every other draw keeps the skin's own texture (a shared base in the ordinary lookup changed vertex bits under Metal's fast math).
- **Shadow maps across tiles** (on by default where the backend has viewport arrays: Metal; Vulkan with multiViewport): items differing only by tile and skeleton draw as one instanced draw per chunk of up to 16 tiles, with per-instance joint base and viewport index (`tt_skinned_tiled.vert`).
  Unskinned or masked casters, and GLES, draw per tile.
- **G-buffer skinned sets and colour-pass TtMesh instancing** (P37, P38 `OpaqueInstancer`, generated stages with per-instance constant blocks from `tt_mesh.fmat`): built, byte-identical, off by default.
- Switches: `--instancing=on|all|off|<maps,gbuffer,colour>`, `--joint-pool=off`.
- Draw census: `MCSM_DRAW_CENSUS` (P35) logs every draw of one frame in n with its pass and keys.

Results (summary):
- Mac: the maps' instancing takes 0.2–0.35 ms off the crowd scenes' shadow pass (TownFairHall 473 → 117 shadow draws).
- Linux (real time): UI loop −2 to −4 ms in crowd scenes on Vulkan and GLES; frames over 16.7 ms −13 to −21 points.
- What remains over budget after perf3 is sim-bound (TownFairHall, the lab, the portal rooms, SorenCourtyard 104) or per-item Dart work on the UI isolate, since draws cost ~0.6 µs in the engine; [perf4](2026-10-27-perf4-dart-side-design.md) took that up.
- Found: Metal's fast math turns any changed expression in a shared shader body into other vertex bits; on mcsm8 Vulkan, replays of retained draws into the three-target merged pass are not used (wrong pixels).

## Links

- docs/areas/perf.md (measurements, the 60 fps rules)
- docs/areas/look.md (shadows, glow, outline)
- docs/areas/engine.md (feature bits, flutter_scene patches)
