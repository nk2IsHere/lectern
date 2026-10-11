# SP3e2: shadows and specular (`mcsm_look`, `mcsm_look_scene`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the rest of S1's mesh look to D1:
- **Shadows.** The per-caster shadows of the type-3 "Directional shadows" light: one 1024² orthographic depth map per Cast-Shadow agent, and the effect-48 occlusion on receivers (4 rotated taps, N·L, × intensity, MAX over casters, `lerp(ShadowColor, col, 1 − occ·ShadowIntensity)` before fog).
- **Specular.** The banded specular of VAR_SPECULAR_LIGHT.
- **Glow and the creeper outline.** Settle them as rulings from the RE.

**Architecture:**
- **`mcsm_look` (pure Dart):**
  - the specular band fit (port of `specfit.py`);
  - the per-light specular lanes;
  - the shadow-light/caster/receiver rules;
  - the §1a fit in the Telltale frame.
- **`mcsm_look_scene`:**
  - **Shadow maps.** `TtShadows` renders each caster's map into one r32Float atlas between `Scene.update` and `Scene.render`, using flutter_scene's internal `ShadowEncoder` (proven by `research/2026-10-10/sp3e2/shadowspike`).
  - **Matrices.** A per-frame RGBA32F data texture carries each caster's sample matrix to the receivers.
  - **Shaders.** `tt_mesh.fmat` gains the receiver term and the specular term.

**Tech Stack:** as plan 3e (flutter_scene 0.24.3 pinned), plus flutter_scene internals `ShadowEncoder`, `RenderItem`, `uniformTransients` and `rendererSubmissions` (`// ignore: implementation_imports`).

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md` (`mcsm_look`: "then shadows and outlines"; row 3e).

**Research (binding):**
- `research/2026-10-10/sp3e2/REPORT-shadows-specular.md` (cited as S2 §n);
- `research/2026-10-10/sp3e2/REPORT-shadow-feasibility.md` (FEAS §n) and its spike `research/2026-10-10/sp3e2/shadowspike/`;
- `research/2026-10-10/sp3e3/REPORT-*.md`, when it lands (caster bounds, map contents, PCF filter, glow);
- plan 3e's code and report `docs/reports/2026-10-11-sp3e-look.md`.

## Global Constraints

- Everything in plan 3e's Global Constraints holds:
  - pinned 0.24.3 with `implementation_imports` ignores;
  - pure-Dart `mcsm_look`;
  - Flutter tests and builds on the APFS image only;
  - GPU tests as integration tests in `apps/mcsm_player` (`-d macos`);
  - data only under `/Volumes/external/mcsm-data/`, nothing game-derived committed;
  - the Telltale frame for look maths, with F = diag(1, 1, −1);
  - exe-convention quaternions;
  - `set -o pipefail` gates;
  - the co-author line on every commit;
  - test commands through a workspace script file, never `bash -c '…'`.
- **Shadow constants (S2 §1a, PROVEN):**
  - map 1024², gutter 1 texel (N = 1022), gutter scale s = 1022/1024;
  - bias = `Light Shadow Bias` world units along the light (treehouse 0.15);
  - kernel kᵢ = (−sin(iπ/2)·r, cos(iπ/2)·r)/1024 with r = 0.375(i+1);
  - random lookup UV = screen pixel × 20 / screen size per axis;
  - occlusion intensity = the light's `Light Intensity` (0.6), with no dimmer or colour;
  - shadow colour used raw.
- **Specular constants (S2 §2, PROVEN):**
  - colour remap `sat(c·0.765625 − 0.015625)`;
  - intensity = `mfReflectivity × Render Specular Intensity`;
  - A/B from the minimax fit of `x^(mSpecularPower/4)`;
  - per-light specular colour = `final × fade × Light Intensity Specular`;
  - a specular material lights per pixel.
- **Converter tag:** `3e2` if the converter changes (it does: `random_lookup.d3dtx` joins every slice).

## Review Focus

1. **A caster whose box leaves the view** (Jesse walking out of shot) must still write its map and shadow receivers in view. A shadow cut at the screen edge means the fit used view-space bounds.
2. **Overlapping shadows** of two casters on one receiver must combine by MAX (no double darkening), and a receiver outside every map must stay lit (saturated taps read the cleared gutter).
3. **A lightmapped receiver** (the treehouse floor) darkens like a vertex-lit one. Shadows apply before fog and exposure, and only for receivers whose group light set contains the shadow light (S2 §1d). Foliage, grass and the skydome never darken.
4. **Animated casters** must use the same frame's joints: a fast arm swing must not trail its shadow by a frame.
5. **A specular material in a group without point lights** gets no specular (the variant needs a slot light with Specular Intensity > 1e-6). A material with a black specular colour or zero intensity never switches to per-pixel lighting.

---

### Task 1: Specular on the CPU: band fit, material and light terms

**Files:**
- Create: `packages/mcsm_look/lib/src/specular.dart`
- Modify: `packages/mcsm_look/lib/src/materials.dart` (mSpecularColor, mSpecularPower, mfReflectivity; drop `specular` from `unsupported`), `lib/src/scene_look.dart` (AgentLook `Render Specular Color`/`Intensity`), `lib/src/pack.dart` (specular lanes and constants)
- Test: `packages/mcsm_look/test/specular_test.dart`

**Interfaces:**
- Produces:
  - `({double a, double b, double toon}) specularBand(double power)`: a port of `specfit.py fit(P)`.
  - `TtMaterial.specularColor` (Vector4), `specularPower`, `reflectivity`.
  - `AgentLook.specularColor`, `specularIntensity`.
  - `packLighting(o)` adds `light_sr`/`light_sg`/`light_sb`, set to `final × fade × Light Intensity Specular` per slot lane (zero when the slot isn't lit).
  - `materialParams(…)` adds:
    - `spec` = (A, B, intensity, on);
    - `spec_color` = (`sat(agentSpec·matSpec·0.765625 − 0.015625)`, 0);
    - `mode.y` = 1 when `on`.
  - `specularOn(material, agent, lighting)` = any lit slot with specularIntensity > 1e-6 && intensity > 1e-6 && colour non-black.

- [ ] **Step 1: Write the failing tests.**
  - `specularBand(20)` → (1.136544, −0.136544, 0.870551) ± 1e-5, and `specularBand(8)` → (1, 0, 0.5^(1/2)).
  - Pack: a slot light with `specularIntensity` 0.5 and fade 0.5 gives `light_sr` lane 3 = `final.x × 0.25`.
  - Material constants: the water (mSpecularColor 0.5, P 20, mfReflectivity 0.5, agent defaults) gives `spec_color` = 0.5·0.765625 − 0.015625 = 0.3671875 and `spec.z` = 0.5.
  - RF5: with no lit slot light, `specularOn` is false and `mode.y` stays as the family sets it.
- [ ] **Step 2: Run them to make sure they fail.**

  Run: `cd packages/mcsm_look && dart test test/specular_test.dart`. Expected: FAIL to compile.
- [ ] **Step 3: Implement.**
  - Port `specfit.py` line by line: `powf`, `side_err` (100 iterations, 1e-4) and `fit` (100 iterations).
  - Read the new material fields from `extras.telltale`: `mSpecularColor`, `mSpecularPower`, `mfReflectivity`.
  - Read the agent keys `Render Specular Color` (default white) and `Render Specular Intensity` (default 1).
  - `specularOn` follows S2 §2's two conditions.
- [ ] **Step 4: Run.** `dart analyze && dart test`. Expected: all pass.
- [ ] **Step 5: Commit.**
  ```bash
  git add packages/mcsm_look
  git commit -m "3e2: specular on the CPU — the band fit (0x668ba0), specular lanes, material constants and the variant rule"
  ```

### Task 2: Specular in TtMesh, with pixel tests

**Files:**
- Modify: `packages/mcsm_look_scene/assets/materials/tt_mesh.fmat` and `tt_mesh_blend.fmat` (parameters `spec`, `spec_color`, `light_sr/sg/sb`; the term in the shared block)
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (`specularOn` → `mode.y` per object; constants)
- Test: `apps/mcsm_player/integration_test/look_pixels_test.dart` (a specular case)

- [ ] **Step 1: Write the failing pixel test.**
  - Plane with normal +Y, camera at (0, 4, 0), a point light straight above at (0, 10, 0), so R = N and `dot(toL, R)/|toL|` = 1 at the centre.
  - Set A = 1, B = 0, intensity 1, `spec_color` = (0.5, 0.5, 0.5), `light_sr/sg/sb` lane 3 = 1, no diffuse (light colour 0), white albedo.
  - Expect the centre byte = `byte(0.5)` (sat(1·1 + 0)² · att 1 · 1 · 0.5).
- [ ] **Step 2: Run it to make sure it fails** (the material has no `spec` parameter). Run (image): `flutter test integration_test/look_pixels_test.dart -d macos`.
- [ ] **Step 3: Implement the term** in the shared block (S2 §2):
  ```glsl
  vec3 TtSpec(vec3 p, vec3 n, vec3 v) {
    vec3 r = 2.0 * dot(n, v) * n - v;
    vec4 dx = material_params.light_px - p.x, dy = material_params.light_py - p.y,
         dz = material_params.light_pz - p.z;
    vec4 d = sqrt(dx * dx + dy * dy + dz * dz);
    vec4 rl = clamp((dx * r.x + dy * r.y + dz * r.z) / max(d, vec4(1e-12)), 0.0, 1.0);
    vec4 s = clamp(rl * material_params.spec.x + material_params.spec.y, 0.0, 1.0);
    vec4 att = clamp(material_params.light_inv * d + material_params.light_min, 0.0, 1.0);
    vec4 w = s * s * att * att;
    return vec3(dot(w, material_params.light_sr), dot(w, material_params.light_sg),
                dot(w, material_params.light_sb)) * material_params.spec_color.rgb *
           material_params.spec.z;
  }
  ```
  - In `Surface()`, when `spec.w > 0.5`, add it after the albedo multiply and before fog:
    - `v = normalize(TtFrame(v_viewvector))`: the camera minus the vertex, interpolated and not renormalised in the exe. Ruling: we normalise per pixel.
    - `col += TtSpec(TtFrame(GetWorldPosition()), n, v)`.
  - In the binding, a material whose object has `specularOn` gets `mode.y` = 1 (per-pixel lighting) and `spec.w` = 1.
- [ ] **Step 4: Run** the pixel tests and the binding test. Expected: all pass.
- [ ] **Step 5: Commit.**
  ```bash
  git add packages/mcsm_look_scene apps/mcsm_player/integration_test
  git commit -m "3e2: banded specular in TtMesh (VAR_SPECULAR_LIGHT, per-pixel)"
  ```

### Task 3: Shadows on the CPU: the light, casters, receivers and the fit

**Files:**
- Create: `packages/mcsm_look/lib/src/shadows.dart`
- Modify: `lib/src/scene_look.dart` (AgentLook: `Cast Shadow`, `Receive Shadows`, `Receive Shadows Decal`, `Render Shadow Cast Group`, `Render Shadow Receive Group`, `Receive Shadows Doublesided`; light: `Light Shadow Bias`)
- Test: `packages/mcsm_look/test/shadows_test.dart`, plus the treehouse cases in `test/scene_look_data_test.dart`

**Interfaces:**
- Produces:
  - `TtLight.shadowBias`.
  - `List<TtLight> shadowLights(lights)`: type 3 and on.
  - `bool castsFor(AgentLook a, TtLight l, Set<String> agentGroups)` (S2 §1a): if a cast group is set, `l.groups` contains it; otherwise `l.groups` intersects the agent's lighting groups.
  - `bool receivesFor(…)` (S2 §1d): (Receive Shadows || Decal) and the shadow light in the material's group light set, or in the receive group when set.
  - `ShadowFit fitCaster(List<Vector3> corners, Vector3 travel, double bias)`, where `ShadowFit` = `{Matrix4 raster, Matrix4 sample, double near, far}`, in the Telltale frame (S2 §1a, steps 2–5):
    - `eye = C − dir·0.7·|c0 − c7|`;
    - look-at with the exe's basis;
    - pad and texel snap with N = 1022;
    - ortho from min/max;
    - `A = Scale(0.5, −0.5, 1)·Translate(0.5, 0.5, −bias′)`, `B = Scale(s, s, 1)`.

- [ ] **Step 1: Write the failing tests.**
  - The fit on a unit cube with dir (0, −1, 0) and bias 0.15:
    - snapped min/max are multiples of the texel size;
    - the cube's top-centre maps to sample (0.5·s, 0.5·s, ≈ z_top − 0.15/(far − near));
    - a point outside the box maps outside [0, 1]².
  - Casters and receivers on the treehouse:
    - the 9 casters of S2 §1d;
    - receivers include Jesse and `adv_forestTreehouse_meshesA`;
    - non-receivers include `obj_skydomeDayForestStage` and a grass agent.
- [ ] **Step 2: Run them to make sure they fail.**
- [ ] **Step 3: Implement** `shadows.dart` from S2 §1a, cross-checked against the spike's `fit()` (which runs in flutter_scene's frame).
  - **Basis:** follow the exe's look-at (0x5f5460): right = up × dir with up = (0, 1, 0) unless |dir.y| > 0.99. Ruling: the same as the spike; the exe's up vector isn't traced.
- [ ] **Step 4: Run** `dart analyze && dart test`.
- [ ] **Step 5: Commit.**
  ```bash
  git add packages/mcsm_look
  git commit -m "3e2: shadow light, casters, receivers and the per-caster ortho fit (S2 §1a, §1d)"
  ```

### Task 4: `TtShadows`: the per-caster atlas, the data texture and random_lookup in the slice

**Files:**
- Create: `packages/mcsm_look_scene/lib/src/shadows.dart` (`TtShadows`)
- Modify: `tools/mcsm/lib/src/slice_job.dart` (always convert `random_lookup.d3dtx` into `textures/`; converter tag `3e2`), `tools/mcsm/test/slice_command_test.dart`
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (owns a `TtShadows`; feeds receivers)
- Modify: `packages/mcsm_slice_scene/lib/src/capture.dart` (`renderOffscreen(…, {void Function()? beforeRender})`)
- Test: `apps/mcsm_player/integration_test/look_shadows_test.dart`

**Interfaces:**
- Consumes: Task 3's fit and rules; flutter_scene internals (`Scene.renderScene.items`, `RenderItem.sourceNode`, `ShadowEncoder`, `uniformTransients`, `rendererSubmissions`, `Skin.flushJointsUpload`).
- Produces: `TtShadows.render()`, which must be called between `scene.update(dt)` and `scene.render`. It:
  1. flushes the casters' joints;
  2. fits each caster (Telltale frame → flutter_scene through F);
  3. encodes each caster into its atlas tile (3×3 of 1024², r32Float, cleared to 1);
  4. submits through `rendererSubmissions`;
  5. writes the sample rows into the next ring texture (RGBA32F, 4 × 16);
  6. calls `setTexture('tt_shadow_info', …)` on every receiver.

- [ ] **Step 1: Write the failing converter test.** The slice has `textures/random_lookup.png` (64×64) and the converter reads `3e2`. Run it, then implement (add the name to the slice's always-converted textures). Re-slice the treehouse.
- [ ] **Step 2: Write the failing integration test** on the real slice:
  - attach, `update`, `scene.update`, `TtShadows.render()`;
  - expect 9 casters with items, and the atlas tile of `Jesse` holding depth < 1 somewhere: read it back with a test-only `debugReadTile(i)` (copy to a host-visible texture).
- [ ] **Step 3: Implement `TtShadows`** from the spike's `shadows()` and `fit()` (`research/2026-10-10/sp3e2/shadowspike/lib/main.dart`). Changes from the spike:
  - casters come from Task 3's rules, and their `RenderItem`s are cached at attach by agent node (`sourceNode` under the agent);
  - the fit runs in the Telltale frame (`fitCaster`), then is converted:
    - raster = `G·F·M_tt·F`, with a u-mirror so the winding keeps flutter_scene's handedness (FEAS §4.3b);
    - sample = `F·M_tt·F`, mapped to the tile;
  - the atlas is a 3×3 grid, and the info texture rows carry the tile origin;
  - the caster box: the sp3e3 report's rule if it has landed, else the spike's (engine world bounds of the caster's items ∪ every joint ±0.3). Ledger the ruling.
- [ ] **Step 4: Hook the render.**
  - `renderOffscreen` gains `beforeRender`, called after its `scene.update` and before `scene.render`.
  - Real time: `_ScenePainter.paint` calls `scene.update(dt)`, then `session.look?.shadows.render()`, then `scene.render`, so `render` skips its own tick (FEAS §1c).
- [ ] **Step 5: Run** the integration test (image, `-d macos`). Expected: pass.
- [ ] **Step 6: Commit.**
  ```bash
  git add packages tools apps
  git commit -m "3e2: TtShadows — per-caster 1024² ortho maps in an r32Float atlas via ShadowEncoder, a per-frame sample-matrix texture, random_lookup in the slice (converter 3e2)"
  ```

### Task 5: The receiver term in TtMesh, with pixel tests

**Files:**
- Modify: `tt_mesh.fmat` (opaque only): samplers `tt_shadow_atlas`, `tt_shadow_info`, `random_lookup`; `shadow` = (caster count, receives, intensity, doublesided); `shadow_light` = toward-light (Telltale frame); `shadow_color`
- Modify: `look_binding.dart` (per-object `receives`; the shadow constants)
- Test: `apps/mcsm_player/integration_test/look_pixels_test.dart` (shadow cases)

- [ ] **Step 1: Write the failing pixel tests.**
  - **Fully shadowed:** a receiver plane, an occluder quad above it in its own 1024² map (depth 0.2 everywhere); intensity 0.6, N·L = 1, black shadow colour, base 0.5. Expect `byte(0.5·0.4)`.
  - **Outside the map:** the same receiver point outside the map gives `byte(0.5)`.
  - **Two casters at 0.6 and 0.3:** expect `byte(0.5·(1 − 0.6))` (MAX, RF2).
  - **Non-receiver:** with `shadow.y` = 0, there is no darkening.
- [ ] **Step 2: Run them to make sure they fail.**
- [ ] **Step 3: Implement the receiver** from the spike's `spike_receiver.fmat`, with these changes:
  - the data-texture path only;
  - nearest compare (or bilinear per the sp3e3 report; ledger the choice);
  - `rnd = texture(random_lookup, gl_FragCoord.xy·(20/W, 20/H))·2 − 1`, with the per-axis scale (FEAS §3 bug note);
  - N from `v_normal` through `TtFrame`, so back faces aren't flipped;
  - `occ` applied as `col = mix(shadow_color, col, 1 − occ)` after the albedo and specular and before fog;
  - lightmapped receivers too (RF3).
- [ ] **Step 4: Run** the pixel and binding tests.
- [ ] **Step 5: Commit.**
  ```bash
  git add packages/mcsm_look_scene apps/mcsm_player/integration_test
  git commit -m "3e2: shadow receivers in TtMesh (effect-48 maths forward: 4 rotated taps, N·L, ×intensity, MAX over casters, before fog)"
  ```

### Task 6: D1 with shadows and specular; glow and outline rulings; report

**Files:**
- Modify: `apps/mcsm_player` (wiring: Task 4's hooks; warnings)
- Modify: `docs/formats/visual.md`, `docs/reports/2026-10-11-sp3e2-shadows-specular.md` (new), `docs/memory/status-sp3e.md`, `CLAUDE.md` (index line)

- [ ] **Step 1: Capture D1** at plan 3e's 12 times into `/Volumes/external/mcsm-data/reports/3e2/run1`.
  - Expect the characters' and props' shadows on the treehouse floor and on each other, but none on foliage or grass, and the water's specular glint.
  - Look at every frame and note them. Also look at the frames just after camera cuts: Jesse walking out of shot must keep his shadow (RF1).
- [ ] **Step 2: Real-time 50 s run.** Report the look's update time, the shadow pass CPU time, frame gaps and underruns, against plan 3e's numbers.
- [ ] **Step 3: Glow and outline rulings.**
  - **Glow:** from the sp3e3 report's answer. If the sun's glow isn't visible with bloom 0, the `glow` warning becomes a ruling ("not drawn: bloom 0"). Otherwise, add the glow plan as an open item.
  - **Outline:** the creeper outline's width is `size·COLOR1.x·0.05` with COLOR1 absent (S2 §4). It is ruled zero-width, and the warning names it so.
- [ ] **Step 4: Update the docs.**
  - `visual.md`: the shadow, specular, glow and outline rules, tagged.
  - The report, with the ledger rulings verbatim.
  - The status memory.
- [ ] **Step 5: Commit.**
  ```bash
  git add apps docs CLAUDE.md
  git commit -m "3e2: D1 with shadows and specular; glow/outline rulings; report, visual.md, status"
  ```
