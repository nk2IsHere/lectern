# SP3e2: shadows and specular (2026-10-11)

Plan: `docs/superpowers/plans/2026-10-11-sp3e2-shadows-specular.md`. Spec: `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md` (`mcsm_look`, "then shadows and outlines").

Research:
- `research/2026-10-10/sp3e2/REPORT-shadows-specular.md` (S2);
- `research/2026-10-10/sp3e2/REPORT-shadow-feasibility.md` and its spike;
- `research/2026-10-10/sp3e3/REPORT-caster-bounds.md` (sp3e3), which landed mid-plan and corrected the viewport and caster bounds.

D1 now has S1's per-caster shadows and banded specular. Glow, the creeper outline and the water normal maps are rulings or named open items.

## What was built

| Part | Where | What |
|---|---|---|
| Specular | `mcsm_look` `specular.dart`, `pack.dart`; `tt_mesh*.fmat` | the band fit (specfit.py port), specular lanes, SpecParams, the variant rule, the per-pixel term |
| Shadow rules | `mcsm_look` `shadows.dart` | the type-3 light, cast/receive groups, the §1a fit, palette-sphere and stored-box caster bounds, exe corner order |
| Shadow maps | `mcsm_look_scene` `shadows.dart` (`TtShadows`) | 1024² ortho maps in a 3×3 r32Float atlas via flutter_scene's `ShadowEncoder`, between `Scene.update` and `Scene.render`; every caster in every map; [1,1023) viewport with the 1-texel sampling shift; a per-frame sample-row texture |
| Receivers | `tt_mesh.fmat` | 4 rotated taps of bilinear PCF, N·L, × intensity, MAX over casters, before fog; receivers by the group rule |
| Converter | `tools/mcsm`, `mcsm_convert` (tag 3e2-r1) | `random_lookup.d3dtx` in every slice; mesh extras `boundingBox` + `bonePalettes` |

## Evidence

- **Unit tests** (`mcsm_look`, 32):
  - the band fit against `specfit.py` (P 20, 40, 8, 4);
  - specular lanes and constants (the water: 0.3671875 and 0.5);
  - the variant rule;
  - the fit's padding, snapping and depth;
  - the treehouse's 9 casters and receivers;
  - palette boxes and the corner order.
- **GPU pixel tests** in the app (9), all within ±1 byte:
  - specular (light and camera overhead → 0.5);
  - a shadowed receiver (0.5 → 0.2);
  - a cleared map stays lit;
  - two casters combine by MAX, not by product;
  - a non-receiver is untouched.
- **Integration on the treehouse:**
  - 9 casters with items;
  - Jesse's box from his 65 palette spheres (bind-pose top 2.431, the hidden Viking helmet included);
  - the montage blocks' stored box (−49, −1, −53)–(0, 2, 0);
  - receivers: Jesse and the floor yes, the skydome no;
  - the water carries its specular band.
- **D1 capture** (`/Volumes/external/mcsm-data/reports/3e2/run1` vs `reports/3e/run1`):
  - the exterior frames (1, 3, 6.5 s) are unchanged;
  - the interior frames darken where shadows fall (4,858–7,523 pixels at 9–20 s, 21,422 at 40 s, 64,156 at 47 s);
  - at 47 s, Reuben's head shadows his body and the wall behind;
  - floors darken lightly (N·L ≈ 0.26 under the low shadow light, at most ~15%).
- **Real time, 50 s:** the shadow pass costs 0.83 ms CPU per frame for 9 casters, and the look update about 3.2 ms. p95 is 16.7 ms. The 24 underruns are the pre-existing UI-isolate hitches (open for 3f).

## Open items

- **Glow:** the sun's 0.25 glow is visible per sp3e3 Q5, but the final composite is untraced. Not drawn; named warning.
- **Creeper outline:** zero width (COLOR1 absent; the D3D9 default of 0 is INFERRED); confirm with an oracle. Named warning.
- **Water normal maps:** maths untraced. Named warning.
- **No slope-scaled depth bias:** Flutter GPU has no depth-bias call. The constant 0.15 m bias dominates except near grazing.
- **Not modelled:**
  - the exe's cheap-mode caster bounds (off-screen casters);
  - the alpha-set occlusion pass (program 41429) for blended receivers;
  - whether hidden meshes and blended batches are drawn into the maps.
- **Oracle checks still worth doing:** bilinear PCF and the 1-texel shift.

## Ledger rulings (verbatim)

- Ruling: execution inline (executing-plans) as for 3a–3e; final review by an opus reviewer
- Task 1: Ruling: specular lanes are final × fade × Light Intensity Specular even for unlit slots — LRE §2.5 zeroes only sLightColorRGB (diffuse) for lightmapped non-DoLM lights; the plan's "zero when the slot isn't lit" was not in the RE — cost if wrong: a lightmapped specular material picks up specular from non-dynamic lights
- Task 1: Ruling: the specular constants are a separate SpecParams (specularParams/specularOn) rather than lanes of materialParams — the binding (Task 2) packs `spec`/`spec_color` from it; specularOn tests the pre-remap colour for black (0x6a2882) — cost if wrong: none (shape only)
- Task 2: Ruling: V = normalize(TtFrame(v_viewvector)) per pixel — the exe interpolates the VS's normalized V without renormalising; per-pixel normalisation differs only at grazing interpolation — cost if wrong: a slightly different highlight shape on large triangles
- Task 2: Ruling: the VAR_SPECULAR_LIGHT switch (mode.y = 1, spec.w = 1) is re-tested per frame from the object's slots, and a draw's constants rebuild when it flips — the variant depends on which lights hold slots this frame — cost if wrong: none
- Task 3: Ruling: the light camera is a right-handed look-at toward C with up (0, 1, 0) (or (0, 0, 1) when the light is near-vertical) — the exe's 0x5f5460 up vector isn't traced; only the box's roll about the light (and so sub-texel snapping) depends on it — cost if wrong: sub-texel differences in shadow edges
- Task 4: Ruling: the caster box is the spike's rule (the caster's render items' world bounds ∪ every joint ±0.3) — INFERRED; the exe's animated +0x31c bounds await the sp3e3 RE (resumed after the API limit) — cost if wrong: the map's box (so resolution and texel snapping) differs from the exe's
- Task 4: Ruling: one type-3 light is drawn (the treehouse has one); a second is a named warning; more than 9 visible casters (the 3×3 atlas) is a named warning — cost if wrong: none in D1
- Task 4: Ruling: the fit runs in the Telltale frame and maps flutter_scene world → Telltale (F) → light NDC mirrored in x (det +1 keeps flutter_scene's winding and culling); raster adds the 1-texel gutter (texels [0,1022)² of the tile); sample rows = A·X·viewProj·F (FEAS §4.3b) — cost if wrong: none (raster and sample share the transform)
- Task 4: Ruling: the painter and capture tick the scene explicitly (scene.update(1/60 or 1/30)) before the shadow pass, so render skips its own tick (FEAS §1c) — cost if wrong: a flutter_scene time-based effect would step by a fixed dt (none used)
- Plan amendment (sp3e3 report landed during Task 5): Ruling: Task 5 also implements the proven PCF (bilinear hardware compare: 2×2 weighted per tap, program 41425 VAR_PCF_SAMPLE) and the viewport/shift (content drawn into texels [1,1023), sampled without the offset: the 1-texel shift); a new Task 5b replaces Task 4's box rule with the exe's (skinned: palette-entry spheres through agent-root skinning matrices, hidden meshes included; rigid: D3DMesh.mBoundingBox union; corners through the agent transform with Axis × Global scale; eye distance from the local XY diagonal), which needs the palette spheres and mesh boxes in the slice (converter), and submits every caster's items to every tile — cost if wrong: none (the RE is the authority; the plan predated it)
- Task 5: Ruling: PCF is the bilinear-weighted 2×2 compare per tap (sp3e3 Q3: D24X8 with a LINEAR sampler, program 41425), each tap's 2×2 clamped within its caster's tile (the exe's map is its own clamped texture) — cost if wrong: softer or harder shadow edges
- Task 5: Ruling: the specular term (when on) is added before the shadow lerp, so it is darkened in shadow — the order of the spec add and the receiver lerp isn't traced together (program 22 has no specular) — cost if wrong: highlights inside shadows a little too dark
- Task 5: Ruling: only opaque/alpha-test TtMesh materials receive (the stencil marks opaque receivers, S2 §1d); blend materials neither receive nor have the parameters — cost if wrong: blended receivers unshadowed
- Task 5: Ruling: random lookup UV = gl_FragCoord × 20/size per axis, the size from the capture size or the painter's physical size (FEAS §3 bug note: per axis, not 20/W twice) — cost if wrong: noise pattern scale
- Task 5b: Ruling: palette bones are matched to joints by name or by symbolOf(name) (the converter writes unresolved bone names as Symbol hex) — cost if wrong: a skinned caster falls back to its stored box
- Task 5b: Ruling: full-mode bounds always (the exe's cheap mode runs only for objects not submitted to a view this frame; casters visible in the main view use full mode, sp3e3 Q1) — cost if wrong: an off-screen caster's box follows its pose instead of a root-delta approximation
- Task 6: Ruling: glow is not drawn — sp3e3 Q5 finds the sun's 0.25 glow visible with bloom 0 (the G-buffer glow alpha passes), but the final composite (post passes 6 and 1) is untraced; named warning — cost if wrong: the sun disc lacks its halo
- Task 6: Ruling: the creeper outline is zero width (SceneToonOutline2: size·COLOR1.x·0.05; no treehouse mesh has COLOR1; the D3D9 default 0 is INFERRED, oracle check open); named warning — cost if wrong: a missing thin outline on the creepers
