# SP3g: look-at, glow and outline (2026-10-11)

Plan: `docs/superpowers/plans/2026-10-11-sp3g-lookat-glow-outline.md`. Spec: `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md` (SP3 look and runtime rows). Branch `sp3g`.

The user's report: heads and eyes didn't track other characters, the glow and the creeper outline weren't drawn, and the pig's head cast its shadow onto a transparent surface parallel to the head's bottom.

## Research

Each item is in `research/2026-10-11/sp3g/`, traced in GameApp.exe and checked against public footage (kept on the drive only).

| Report | Finding |
|---|---|
| `REPORT-pig-shadow.txt` | The exe's shadow maps hold the **first** (nearest-to-light) depth: the light camera is a right-handed look-at with the same orientation as the main camera, so `lightNdc = fit.viewProj · F` with no x mirror. Ours had mirrored x, keeping the far side. |
| `REPORT-lookat.txt` | Each character's `Walk Animation - Eyes` chore (WalkAnimator priority **−598**) holds two `Procedural_LookAt` resources (head: stage 0, ±170/±80, full-body additive axis chores; eyes: stage 2, ±45/±20, pupil-slide clips) aimed at runtime targets `obj_lookAt<Name>(Eyes)` from GenerateLookAtTargets. Solver 0x826c50: d = host⁻¹·P, yaw/pitch, nearest constraint, normalisation, axis time (x + 1)/2. Stage 0 measures the absolute pose (no additives), stage 2 the final pose. `*_lookAtsOff` masks; Jesse's head is masked for most of D1, his eyes are live. |
| `REPORT-glow.txt` | The glow runs whenever the scene has After Effects Enabled (bloom 0 doesn't stop it): a max-blend alpha mask, CreateBufferRGBM E(√C·0.25), GlowPrepare E(c·m·0.5) at W/2, three separable 5-tap blurs on the raw RGBM channels at W/4..W/16, an additive display-space composite before PostColor and AA. Only the sun (0.25) glows in the treehouse. |
| `REPORT-outline.txt` | The outline **is** visible in the shipped game (≈3.3 px at 1080p): the engine binds a default COLOR1 stream of 1.0 (not 0), and the CPU uploads size × 0.5. An inverted hull per outlined set, pushed in NDC by k/(0.606693·dc). D1's creepers have `Render Toon Outline` false by prop: 0 draws. |

## What was built

| Task | Change |
|---|---|
| 1 Shadows | First-depth maps (`lightNdc = fit.viewProj · F`); the pig's chin shadow lies on the floor as in the footage. |
| 2 Converter 3g-r1 | Procedural_LookAt X/Y axis chores and anims bind to the resource's agent: the eye clips reach Jesse, Olivia and Reuben (unresolved 45 → 42). |
| 3 World model | `AgentWorld` in mcsm_runtime: Mover anchors (0x7daf10), attachments, joint chains (FK T·R), `worldOf`. The binding renders its anchors; frames pixel-identical before/after. |
| 4 Solver + engine | `solveLookAt` (0x826c50), `LookAtSpec`, the lookAt resource kind: axis chores on manual controllers, mixed as skeleton-only additive layers; `AgentState.absolutePose`; manifest-unresolved chores skipped without a problem. |
| 5 Targets + wiring | `Runtime.startLookAt`: runtime agents `obj_lookAt<Name>` (root · (0, 1.5, 1.5)) and `…Eyes`; `lookAtInput` from the previous frame's world (stage 0/1 absolute pose, stage 2 final pose); Eyes at −598. **Nested mixers now carry their additive mask outward** (`MixParts.additiveMix`, REPORT-transform-values' out.additiveMix): `jesse_lookAtsOff` nested in the blocker idle masks the head layer. |
| 6 Glow | `TtGlow` (a CustomRenderPass at afterToneMapping, own shaders `tt_glow_*.frag`, RGBA8/RGBA16F levels); `LookBinding` sets g = mGlowIntensity × vertex alpha and the After Effects gate per frame. Player options `--camera` (debug view) and `--glow=on\|off`. |
| 7 Converter 3g-r2 | Outline hull primitives: each set with bits 20+21 again on its own indices/positions/skin, NORMAL = the unit toon normal, material marked `outlineHull`. The creeper rig gains 5. |
| 8 Outline | `tt_outline{,_2s,_blend}.fmat`: VS 4002's NDC push in the vertex hook (from the render camera's basis and projection), PS 4000–4004 in the surface; live agent keys (`Render Toon Outline`, `Override Toon Outline Color`, `Toon Outline Color`, `Render Color Write`). |

## Acceptance

### Tests
- Look-at data (D1 footage path): Jesse's eyes x = −1 at 26/29/37 s and −0.45 at 17.5 s; eye_L slides −0.0319 (Ep101's 2-sample CSPK); his head joint within 1e-4 of a run without targets through 2.5–40 s (masked); Olivia's stage-0 |x| < 0.02 at 15.25/16 s; targets at Jesse's root · (0, 1.5, 1.5).
- Glow: GL §6.1 stage vectors (pure); GL §6.2 on the GPU — case A (255, 255, 94) and (5, 5, 2), case B (188, 169, 255), ±1; a disabled pass leaves the frame unchanged.
- Outline: OL §5 T1–T5 (pure); on the GPU a band of 4 px at view depth 10 (3.56) and 6 px at 3 (5.93) at 1080p, none when off, and the creeper's hulls follow its skin with the head moved; the treehouse binding has 15 hulls and draws 0 in D1, > 0 once `Render Toon Outline` is keyed on.
- Suites at the end: mcsm_chore 171, mcsm_runtime 30, mcsm_audio 80, mcsm_look 54, mcsm_convert 88, tools/mcsm 52, mcsm_look_scene 3, app unit 29, GPU integration glow 3 / outline 4 / binding 1 / pixels 9 / shadow pass 4 / shadows 1.

### Footage
The 22 frames of the 3f acceptance (pick path, `reports/3g/accept`, footage t = 253.59 + t) re-registered with `accept.py`:
- the 20 that registered in 3f stay at **s = 1.000 ± 0.005** (0.9980 … 1.0030); 7.0/8.5 s stay at 0.988 (the open crane offset);
- NCC rose in cs7: 33 s 0.721 → 0.831, 43 s 0.491 → 0.605, 48 s 0.325 → 0.435, 53 s 0.429 → 0.594.
- Eyes: at 26/29/37 s Jesse's pupils sit hard screen-left, as in the footage (crops `reports/3g/accept/eyes_*.png`; the footage's Jesse is another appearance choice).
- Glow: no D1 camera sees the sun (the cutscene camera's frustum holds it at 60.7–62.6 s and from 65.1 s, behind the treehouse wall; the footage likewise). On a debug view at the footage's sun geometry our chain matches the numpy reference within ~1 level of the halo profile; the footage halo (t = 376.5) is ~1.5–2× narrower and weaker than the chain at 1080p, as REPORT-glow §4.3 found (capture resolution, INFERRED).

### Real time
55 s with audio and the Telltale look: underruns 3 at start-up, none mid-run (3f: 1–2); frame gaps median 8.3 ms, p95 25.0 ms, 32 above 40 ms (as 3f); shadow pass 0.70 ms; look update 0.19 / 0.03 / 2.78 / 0.52 ms (refresh / lights / solve / apply).

## Open items

- **Glow, a residual mismatch (open):** in a D1 frame (26 s) the glow-on image differs from the reference RGBM round trip of the glow-off frame at ~0.05% of pixels by 4–17 levels (mean 0.01). It is deterministic and lies in T2 (a raw copy through T2 and a pass-through composite are exact); flat colours, sharp and partially covered edges, MSAA vs none, nearest vs linear sampling and frame-to-frame changes don't reproduce or change it.
- **Look-at:** stage 1's source pose (0x825ed0) and Rotate Host Node (0x822fc0) are untraced (stage 1 uses the absolute pose); the rate limit's dt source; Olivia's cs7 mover yaw (REPORT-lookat open 2).
- **Outline:** VAR_COLOR_CORRECTION isn't in the .fmat; `Render Depth Write` is static per variant; VAR_SHADOW samples our maps at the hull (no screen-space buffer); an undrawn hull still costs its vertex pass.
- **Shadows:** slope-scaled caster bias (+1.0) isn't in Flutter GPU.
- **Tooling:** with the display asleep the macOS test app can't foreground (App Nap: 40-minute runs) and GPU captures segfault — run GPU work under `caffeinate -dimsu`; debug (integration-test) builds reuse a stale compiled `tt_glow` bundle when only shader sources change — delete `packages/mcsm_look_scene/build/shaderbundles/tt_glow*` and the generated copies in the mirror.

## Final review

An opus reviewer read the whole branch: no Critical findings; "ready to merge with fixes". One fix pass, each fix test-first:
- **Nested mask weight (Important):** a nested mixer's main entry masked lower additives at coverage × mask; the group minimum uses the entry's own weight (`MixEntry.maskWeight` = the bone mask), so a faded non-additive mood masks by c, not c² — test "a nested non-additive mask at weight 0.5 halves a lower additive" RED (3.5) → GREEN.
- **A missing look-at target (Important, Review Focus 1):** a named target that doesn't resolve is reported once ("its axes hold"); an empty target stays silent by design — RED → GREEN.
- **Rotate Host Node (re-graded Important: never fail silently):** a look-at with Rotate Host Node and a target is named as unsupported; its axis chores still play — RED → GREEN. D1 reports 0 engine problems either way.
- **The glow mismatch:** the reviewer's explanation (alpha < 1 un-premultiplied by the PNG) is ruled out by measurement: alpha is 255 at every pixel of the glow-on and glow-off frames, the mismatched ones included. It stays open.

Deferred minors: the rate limit's first solve has no seeded previous (Reuben snaps); manifest-unresolved references aren't logged at run time; `renderDepthWrite` is read but unused; a blend set that is also double-sided culls front; the converter's hull warning stays in the GLB extras; the outline .fmat copy of the shadow GLSL isn't in the "shared GLSL" test; `fitCaster`'s doc comment sits on `lightNdc`; the glow gate is "visible", not "in view"; hull vertices nearer than near/2 collapse instead of clipping; no binding re-apply or world detach test; the world model runs movers before a same-frame attach; `mesh_test`'s "bit 21 alone" names 0x1001c0 (bit 20); per-frame `symbolOf` in the solver and `worldOf`.

## Ledger rulings (verbatim)

- Ruling: execution inline (executing-plans) as for 3a–3f; final review by an opus reviewer — the user delegated process gates (feedback-autonomy)
- Task 3: Ruling: clip_data_test's slice clip count 872 → 879 — the 3g-r1 re-slice (Task 2) converts 7 more look-at axis clips; Task 2's gate ran only mcsm_convert and missed this pin — cost if wrong: none (the count is a regression pin on the slice)
- Task 4: Ruling: chore_inst_data_test accepts problems that name a reference the manifest lists as unresolved (Axel's eye axis chores are 'named, but not in this boot'), per the spec's error rule (listed unresolved references are logged and skipped) — cost if wrong: none (unlisted ones still fail)
- Task 4: Ruling: a look-at layer is added only after its first solution — the exe mixes the axis chores even before (their controllers start at time 0 = x −1, a full turn), but a target-less look-at is reported to have no effect (REPORT-lookat §2.1 INFERRED); skipping until solved avoids a spurious full turn — cost if wrong: a look-at whose target appears late snaps in on its first frame
- Task 4: Ruling: the axis chores' movers and properties are dropped (Procedural_AnimatedLookAt_Value is a SkeletonPose value, 0x8247d0) — cost if wrong: none in D1 (axis chores key only joints)
- Task 4: Ruling: the engine skips chore references the manifest lists as unresolved without a problem (SliceIndex.isUnresolved → ChoreInst knownMissing), per the spec's error rule — Axel's eye axis chores are outside the Ep101 boot — cost if wrong: none (unlisted misses still named)
- Task 5: Ruling: nested mixers pass their additive mask outward (MixParts.additiveMix = Π group minima, times the nested resource's additiveMix; REPORT-transform-values out.additiveMix, PROVEN for float/transform mixers, the sp3b deferred minor) — the plan assumed masking needed nothing new, but jesse_lookAtsOff is nested in the blocker idle (−499), so its mask never reached the eyes chore (−598) and Jesse's head turned ~8–57° — cost if wrong: lower additive layers under nested masks vanish where the exe keeps them (idle gestures in masked spans); Task 9 acceptance re-checks frames
- Task 5: Ruling: the step (string/bool) mixer's out.additiveMix stays 1 — no nested prop masks in D1 — cost if wrong: an additive prop string under a nested mask still masks nothing below
- Task 5: Ruling: eye_L slide expectation −0.0319 (Ep101's 2-sample CSPK, lerp 0x843910) instead of the plan's −0.0450, which came from Ep105+'s eased SPV re-export via the research reader's global mount; REPORT-lookat §2.6 corrected — cost if wrong: none for the engine (it plays the boot-mounted file)
- Task 5: Ruling: runtime.debugLookAt = ChoreEngine.lookAtSolutions (LookAtSolution per agent and stage: x, y and the angles) instead of (x, y) records — cost if wrong: none (debug API)
- Task 5: Ruling: "startLookAt disabled" for the head-masked comparison is Runtime.generateLookAtTargets = false (the `Project Generates Procedural Look At Targets` pref: no targets, no solve) — cost if wrong: none
- Task 6: Ruling: the mask is renderObjectMask (implementation import) over every non-blended surface on its own depth, cut to coverage (fullVertex) with material culling; the nearest surface wins instead of S1's MAX over LESSEQUAL — they differ only on exact depth ties (a glow mesh coplanar with another); the treehouse's one glow mesh (the sun) stands alone — cost if wrong: a coplanar glow decal could lose its glow
- Task 6: Ruling: the pass is registered when any material glows and enabled per frame by glowEnabled (After Effects Enabled and a visible glow material), as the plan's gate says; S1 runs the chain whenever After Effects is on, so scenes without glow skip its ±1-byte RGBM round trip — cost if wrong: ±1 byte in glow-less scenes
- Task 6: Ruling: the GPU test builds GL §6.2's cases from their geometry and asserts the brief's pixels; the 64×32 fixture JSON isn't copied (the pass exposes no stage textures to read back) — cost if wrong: a stage regression shows only through the final pixels
- Task 6: Ruling: case B's HDR square C = (4, 2, .5) is drawn as its display value (255, 255, 128) (the display chain holds ≤ 1); the asserted out(22, 11) doesn't depend on it (§6.2) — cost if wrong: none for the asserted pixel
- Task 6: Ruling: TtGlow was drafted before its GPU test; RED was shown by stubbing execute (cases A and B failed on the missing halo); the look-binding glow checks were written before their code and their RED (missing API) was not run — cost if wrong: none (GREEN runs read)
- Task 6: Ruling: TtGlow.execute never returns early: a user pass that is the last display step renders into the frame itself, so an enabled pass that doesn't write leaves the frame unwritten (seen as magenta with the stub) — cost if wrong: tiny views run the full chain
- Task 6: Ruling: player options --camera=<eye>:<target>:<fovY> (a debug view, Telltale frame) and --glow=on|off (the glow render feature) for the sun check — cost if wrong: none (dev options, tested)
- Task 7: Ruling: the toon normals are normalised in the converter (zero ones take the vertex normal) — glTF NORMAL must be unit and the outline VS normalises World3x3·NORMAL1, so only the direction counts — cost if wrong: none
- Task 7: Ruling: the hull primitive follows its set's primitive; its material is named <mesh>#<set>#hull (TtMaterial.readGlb keys materials by name); the no-toon-normal warning goes into the mesh extras' `warnings` (the converter's channel; none in the slice) — cost if wrong: none
- Task 7: Ruling: tools/mcsm slice_command_test pinned the converter tag at '3e2-r1', stale since 3f-r1 (those gates didn't run tools/mcsm); set to '3g-r2' and tools/mcsm joins the gate — cost if wrong: none
- Task 7: Ruling: mcsm_look's material census 1225 → 1230 (+5 hull materials, skinned 136 → 141) — the 3g-r2 re-slice — cost if wrong: none
- Task 7: Ruling: until Task 8 the hull primitives get TtMesh materials like any primitive (a coincident second creeper draw) — Task 8 gives them the outline material — cost if wrong: none after Task 8
- Task 8: Ruling: the VS 4002 push runs in flutter_scene's frame from the render camera's basis and (P00, P11, near, far), set per frame as material parameters, instead of the exe's row-vector Telltale view — the NDC offset and depth push are the same quantities (OL §4.3) — cost if wrong: none (GPU band widths match T1)
- Task 8: Ruling: VAR_SHADOW samples our per-caster maps at the hull's own position (no screen-space shadow buffer in our forward path; the hull joins its mesh's receivers) — cost if wrong: outline shading in shadow differs slightly (no outline drawn in D1)
- Task 8: Ruling: VAR_COLOR_CORRECTION is in the pure maths but not the .fmat (tt_mesh has none, the slice has no ColorPlane source); `Render Depth Write` is static per variant (true opaque, false blend) — cost if wrong: outlines skip colour correction / ignore a keyed depth write
- Task 8: Ruling: an undrawn hull collapses its vertices behind the camera (flutter_scene can't hide one primitive of a mesh) — cost if wrong: an undrawn hull still costs its vertex pass
- Task 8: Ruling: the GPU band test uses a 1-deep box with its front face at the stated depth and its edges a quarter pixel off the pixel boundaries: a 0.1-thick slab's side faces leave a gap at the silhouette (the push exceeds their projected width) and 3.56 px sat 0.06 px from a pixel centre — cost if wrong: none
- Task 8: Ruling: the treehouse binding has 15 hulls (5 per creeper × 3), not the plan's 5 (that was the rig GLB) — cost if wrong: none
- Task 8: Ruling: tt_outline*.fmat were written before the GPU band test (the fmat parse/validate test and the pure T1–T5 tests were RED first); the off-switch case shows the band test fails without a drawn hull — cost if wrong: none
- Final: Ruling: the reviewer's glow explanation (alpha < 1 un-premultiplied by the PNG capture) is rejected by measurement — alpha is 255 at every pixel of the glow-on and glow-off D1 frames, mismatched pixels included; the ~0.05% mismatch stays open — cost if wrong: none (it is recorded open either way)
- Final: Ruling: declined-to-judge lines stand — the sp3b nested-weight model (outer controller applied once), stage 1's absolute source pose, the +0x90 constraint index (one constraint per D1 resource), the glow halo width (capture resolution), render-list order of translucent hulls, the look-at's one-frame lag, Task 1 beyond its doc slip, tooling and non-macOS backends, and attribute(8)'s in-place normalisation (slot 8 is marked used, nothing re-reads it) — each is research-open or outside this plan; cost if wrong: small, named in the report's open items
