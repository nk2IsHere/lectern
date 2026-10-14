# Scene post effects (FX Color, FX_PostColor): census, exe trace and implementation

**Answer.** FX Color is not a post pass. It is the mesh shader variant VAR_COLOR_CORRECTION (feature 54). It runs after fog and before exposure: `c += (1 − w)·opacity·(lum(c)·tint − c)`, with lum = (0.3, 0.59, 0.11).
- So it is a lerp toward the tint scaled by the pixel's own luminance, and it is not clamped.
- `w` is the alpha of the light term: the lights' `Light Color Correction`, carried through the 4 slots and the RGBA SH fold, plus the agent's `Render Color Correction`. Lit pixels near the wilderness moon (1.25) or fire (1.0) are exempt from the night tint, or pushed away from it.
- The real post pass is FX_PostColor (effect 22). It runs after the glow combine and before AA, and only with `After Effects Enabled`. Its order is: RGB filmic tonemap → luminance tonemap (linear, or Reinhard-like with Intensity) → vignette toward tint × luminance → levels.
- Across Ep101 it is live in 14 of the 17 3D scenes; FX Color is on in 5. The treehouse selects nothing, so D1 is unchanged.

Everything is implemented on the scratch copy:
- **Tests:** 90 `dart test` in mcsm_look pass, plus the slice-data test. 5 `flutter test` in mcsm_look_scene pass; the build hook compiles the new `.frag` and the changed `.fmat` files.
- **GPU:** a new macOS integration test (6 tests) passes with worst byte error 0 against the Dart maths.
- **Regressions:** look_pixels, look_outline, look_glow and look_shadow_pass still pass when each is run on its own (run together, three failed with "Unable to start the app", a launch problem).
- **Patch:** `/Volumes/external/mcsm-data/research/2026-10-14/postfx/postfx.patch` (31 files); `git apply --check` passes at HEAD. It doesn't touch your locally modified `look_frame_test.dart` or `binding_test.dart`.

**A bug I fixed along the way:** `LookFrame.refresh()` re-read `SceneLook.read(slice, valueOf)` without `scene: sceneName`. In the episode slice every SceneHost therefore took `adv_forestStage.scene`'s fog and LightEnv after the first frame. For example, the treehouse got fog 40–215 and colour (0.51, 0.47, 0.57) instead of 50–290 and (0.69, 0.61, 1).

### 1. Census (Ep101 slice, scene agents; drive `postfx/census_full.txt`, `matrix.txt`)

**Same in all 17 3D scenes:**

| Key | Value |
|---|---|
| After Effects Enabled | true |
| FX Levels | enabled, at identity (so no POST_LEVELS) |
| FX Bloom | Threshold 1, Intensity 0 |
| FX Tonemap Type | 1 (never filmic) |
| FX DOF, Brush, AO, Sharp Shadows, anti-aliasing | off |
| Glow Clear Color, LightEnv Background Color, Shadow Color, Ambient Color | (0,0,0,1) |
| HDR lightmaps / Specular Multiplier / Frame Buffer Scale | defaults |

**Per scene:**

| Scene | FX Color (tint, opacity) | Tonemap (I, B, W) | RGB tonemap (pivot, shoulder, toe, signs) | Vignette (falloff, center, corners) |
|---|---|---|---|---|
| forestStage | off | on: 0.4, 0, 1 | .5, .3, .7, (+,+,−) | 2, 0, .75 |
| forestTreehouse | off | off | off | off |
| theNetherArrival | (0, 1, .251), .1 | 2, .02, 1 | .5, .4, .6, (+,+,−) | .65, −.3, 1 |
| theNetherStation | off | off | .5, .2, .8 | 1.8, −.15, .85 |
| theNetherTrainTile | off | off | off | 1.65, 0, .55 |
| nextTimeOnMC101 | (1,1,1), .15 | 0 (identity) | .5, .2, .8 | 2, 0, .75 |
| templeHub, templeHubInterior | off | off | off | off |
| templeHubNight | (.094, .2, .42), .55 | .3 | .5, .3, .7 | 2, 0, .75 |
| theEnd | off | .7 | .5, .4, .6 | 2, 0, .75 |
| townFair | off | off | .5, .2, .8 | 2, 0, .75 |
| townFairDestroyed | off | off | .5, .2, .8, (+,−,−) | 2, −.1, .75 |
| townFairHall | (0, .016, .275), 0 | 0 | .5, .3, .7 | 2, −.1, .75 |
| townFairHallBackstage | off | .4 | .5, .3, .7, (+,−,−) | 2, 0, .75 |
| wilderness | (.098, .2, .42), .8 | 1, .02, .806 | .5, .3, .7 | 2, 0, .75 |
| wildernessMine | off | 1 | .5, .4, .6 | 2, 0, .75 |
| wildernessTile | off | off | .5, .1, .9 | 2, −.15, .75 |

**Agents and cameras:**
- Lights with `Light Color Correction` set appear in templeHubNight, townFairHall, townFairHallBackstage, townFairDestroyed, wilderness, wildernessMine and wildernessTile, at 0.2 to 1.5.
- In wilderness: moon 1.25, fire 1.0, character rigs 0.5 to 1.0.
- The `ui_actionInWorld_*` icons have `Render Color Correction` 0.3.
- `obj_skydomeDayMagnusInterior` has `Render FX Color Enabled` false.
- No camera sets FX Color, FX Levels or Radial Blur.

**Chores that animate these keys** (`chore_keys_by_agent.txt`):
- **FX Color:**
  - `lightswitch_wilderness_duskToNight`: tint (.18, .35, .75) → (.098, .2, .42), opacity .4 → .8, Tonemap Intensity .4 → .7 over 33 s.
  - `lightswitch_wildernessMine_night`: FX Color (.10, .24, 1) at .33, Tonemap White .567, Intensity −0.4 (the setter clamps that to 0).
  - Also: the templeHubNight lightswitches, 5 townFairHall chores (opacity), nextTimeOn_1/2/4/5, templeHubInterior letsGo_8/9 (a 20-key opacity flicker), and an embedded resource in `env_forestTreehouse_timer_jesseStrugglesWithSquid_1` (blue tint, .63). That last one is the treehouse montage, which may matter for SP4f.
  - `ui_panicMeter_timer` keys the camera `cam_ui_panicMeter`'s FX Color.
- **Render FX Color Enabled:** Zombie01–03 in the wilderness combat chores.
- **Others:** `FX Levels Black Point` −5 flash in theEnd orderOfTheStone_2; FX DOF in townFair's own chore and some UI chores; camera FX Motion Blur in 3 cutscene chores and many UI diorama chores.

### 2. How the exe applies each enabled key

**FX Color**
- **Setters:** 0x4961c0 / 0x496210 / 0x4962b0 store scene +0x17d / +0x180 / +0x190 and dirty the render objects.
- **Camera override:** a camera becoming the scene's camera pushes its own FX Color into +0x194 / +0x198 / +0x1a8 (0x5f3990 → 0x496310 / 0x496360 / 0x496400).
  - "On" means scene or override (0x493be0).
  - An enabled override supplies tint (0x493c00) and opacity (0x493c20).
- **Render view** (0x65aa40, called from 0x482904): view +0x30 = (tint.rgb, opacity), else 0. It ORs variant bit 0x80 (VAR_COLOR_CORRECTION) into the view flags at 0x65abba.
- **Shader constant:** 0x97ece0 copies view +0x30 to BufferScene[0], `sColorPlaneColor`.
- **Per-agent opt-out:** `Render FX Color Enabled` (+0x430, setter 0x69b3e0) masks 0x80 off that agent's draws (0x6abf40, applied at 0x6ac01f).
- **Mesh shaders** (ps 22, 30, 918; the vs 23/1534/896 family): `k = (1 − v.w)·plane.a`, `c += k·(dot(c, lum)·plane.rgb − c)`, after fog, before ×sExposure.
- **Where v.w comes from:**
  - The slot lights: `dp4` of diff·att² with `sLightColorCorrection`. Each lane is final.a × fade × DiffI, zeroed together with the colour (0x98125f–0x9812ba → 0x981572).
  - The SH: the accumulator is 9 × RGBA, so folded lights carry their colour correction (0x9f3070). The nearest local ambient adds its own; the scene Ambient Color adds no alpha (zeroed at 0x69d4c2).
  - The material: `sMaterialAmbientColor.w` = `Render Color Correction` (+0x388; 0x6a2281, 0x6a25fd).
  - Vertex colour adds rgb only (vs 1534).
- **Outline:** PS 4007 applies the same pull with no (1 − w) factor.
- **Particles:** effect 1 has the variant too.

**FX_PostColor**
- **Gate:** After Effects Enabled (0x4854ee). It is post pass 0, after glow pass 1, before AA (0x66e3fd).
- **Feature names:** the feature table at 0xdeda78 (29 POST_LEVELS … 36 POST_VIGNETTE_TINT).
- **Feature selection** (0x66e040):
  - POST_TONEMAP = Tonemap Enabled.
  - Type 2 → POST_TONEMAP_FILMIC; otherwise Intensity > 0.01 → POST_TONEMAP_INTENSITY.
  - RGB Enabled → POST_TONEMAP_RGB.
  - Levels Enabled and not at identity → POST_LEVELS.
  - Vignette Tint Enabled → POST_VIGNETTE_TINT.
- **Constants:** the post-param struct is built at 0x659390 from scene +0x1b0…; BufferPost is filled at 0x97dac0.
- **RGB filmic coefficients** (0x9f2880, called per channel from 0x9f2b00):
  - Inputs: b ≥ 0; p = max(pivot, b + .001); w = max(white, p + .001); t = min(max(1 − toe, 0), .99); s = min(max(shoulder, 0), .99).
  - Positive sign: k = (p−b)(1−t)/((w−p)(1−s) + (p−b)(1−t)); toe = ((1−t)k, −kb(1−t), −t, p − (1−t)b); shoulder = (ks + 1 − k, kw(1−s) − p, s, (1−s)w − p).
  - Negative sign: k = (p−b)(1−s)/((w−p)(1−t) + (p−b)(1−s)); toe = (k, −kb, t, (1−t)p − b); shoulder = ((1−k)(1−s) − ks, kw − p(1−s), −s, w − (1−s)p).
  - Sign is stored as `x < 0` (0x493ea0).
- **Exe quirk:** the RGB clamp `min(WhitePoint, x)` uses the *luminance* tonemap's White Point (0x97de03). Wilderness therefore caps at 0.806.
- **RGB shader** (ps 4088): `(x·c0 + c1)/max(x·c2 + c3, 1e-4)`, using the shoulder coefficients from the cutoff up.
- **Luminance tonemap** (0x97db3c):
  - With Intensity: `(c·x + y)/(lum + 1/I)`, where x = (1/I + W)/(W − B) and y = −B(1/I + W)/(W − B) (ps 4080).
  - Otherwise `(c − B)/(W − B)` (ps 4076).
  - Setter clamps: I ≥ 0 (0x493c70), W ≥ 1e-6 (0x493ca0), B ≥ 0 (0x493ce0).
- **Vignette** (ps 4124; constants at 0x97e41c–0x97e44c): `v = (Center + max(Corners − Center, 0)·sat((½|uv·2−1|²)^Falloff))·Tint.a`, then `c += v·(Tint.rgb·lum − c)`. Here lum is taken after the RGB curve and before the luminance tonemap (ps 4149). A negative Center brightens the middle.
- **Levels** (ps 4073): `sat(c/(W−B) − B/(W−B))^(1/max(I, .01))`.
- **Output:** the RGBA8 target saturates.

### 3. Implementation (in the patch)

**mcsm_look**
- `scene_look.dart`:
  - `SceneLook` gains `fxColorEnabled/Tint/Opacity` and `post` (a new `PostKeys` class that applies the setter clamps).
  - New `CameraFxColor`, `colorPlane(scene, camera:)` and `colorCorrect()`.
  - `AgentLook` gains `renderFxColorEnabled` and `renderColorCorrection`.
- `post_color.dart` (new):
  - `FilmicCurve.fromKeys` ports 0x9f2880.
  - `PostColor.of` gives the features and BufferPost constants; `apply()` is a CPU reference; `uniforms()` packs a 15-vec4 std140 block.
  - `postColorFor(scene)` returns null when After Effects is off or no feature is selected.
- `lighting.dart`: `ObjectLighting.shCc` / `shMinCc` carry the alpha channel through the folds; the local ambient keeps its alpha and the scene ambient's is 0.
- `pack.dart`:
  - `packLighting` adds `light_cc`, `sh<k>.w` and `cc_params.x`.
  - `materialParams(colorPlane:)` adds `color_plane` (zero when the agent opts out), and `ambient_color.w` now carries Render Color Correction.
- `look_frame.dart`: the refresh fix above.

**mcsm_look_scene**
- `tt_mesh.fmat` / `tt_mesh_blend.fmat`: the light term is now vec4 (new params `light_cc`, `cc_params`, `color_plane`), and `TtColorCorrect` runs after fog. The shared GLSL blocks stay identical.
- The three `tt_outline*.fmat` get `color_plane`, applied after fog.
- New `shaders/tt_post_color.frag`, `tt_post.shaderbundle.json` and a hook entry.
- New `TtPostColor` PostEffect (afterTonemap, disabled by default). `applyTtLook` adds it; `ttPostColorOf(scene)` finds it.
- `LookBinding`:
  - New `attach(postScene:)` parameter; the pass is looked up lazily.
  - Each update reads the camera's FX Color, computes the plane, rebuilds the material constants when the plane or the agent's keys change, writes `color_plane` to the outlines, and calls `postColor.set(postColorFor(scene))`.

**Elsewhere in the patch**
- `apps/mcsm_player/.../scene_host.dart`: passes `postScene: scene`. This is needed because `installTtLook` runs after `attach`, and so the pass also runs with `--glow=off`.
- `docs/formats/visual.md`: a new subsection, "Scene post effects: FX Color and FX_PostColor".
- `research/2026-10-14/postfx/*.py`: the census scripts and the Python reference.

### 4. Tests
- **`mcsm_look/test/post_fx_test.dart`** (16 tests):
  - Features, BufferPost constants and 5 samples for wilderness, forestStage, theNetherArrival, townFairHall, theEnd's levels flash and the treehouse, all against the independent Python reference `postfx_ref.py`. The vectors are generated by `gen_dart_vectors.py` and the generated file is checked to match.
  - The filmic curve's continuity and its endpoints at 0 and 1, for both signs.
  - The setter clamps, the uniform block layout, `colorCorrect` and the outline variant.
  - The plane with and without a camera override.
  - The SH and slot alpha packing, `materialParams` opt-out, and `LookFrame.refresh` keeping its scene.
- **`post_fx_data_test.dart`:** reads the real ep101 slice and checks the wilderness plane and features, the treehouse being a no-op, the per-scene feature sets and the skydome opt-out.
- **`mcsm_look_scene/test/post_color_layout_test.dart`:** the shader's uniform block matches `uniforms()`.
- **`apps/mcsm_player/integration_test/look_post_fx_test.dart`** (macOS GPU):
  - TtMesh FX Color with sh0.w and ambient.w exemptions and the zero-plane case.
  - Fog then FX Color then exposure.
  - The post pass on a 64×32 grid for wilderness, theNetherArrival and theEnd levels: every pixel within ±1 byte, actual worst error 0.
  - The pass switched off leaves the image unchanged.

### 5. Open items
1. **Glow ordering and HDR loss.**
   - `TtPostColor` runs after the glow composite's 8-bit clamped output, but S1 feeds PostColor the unclamped RGBM value (up to 16).
   - Scene colour above 1 is already clamped by `TtDisplayDecode`, so the Reinhard intensity curve never sees overbright input.
   - With FXAA or SMAA on, our pass lands after AA.
   - The exact fix is to fold PostColor into the glow composite and carry HDR.
2. **Not modelled:**
   - POST_TONEMAP_FILMIC (type 2, unused in Ep101; 0x9f2880 via 0x97dca3).
   - DOF: townFair's own chore turns `FX DOF Enabled` on, and the PC "dof" render feature is on, so this is a real gap for townFair.
   - Camera motion blur (3 cutscene chores) and radial blur.
   - FX Color on particles (effect 1; the alpha comes from SHParam0.w + v0.w, likely emitter "Global Color Correction", untraced) and on world text.
3. **INFERRED:**
   - The LightEnv probe SH contributes no alpha; the code adds the sampled coefficient's w.
   - No reader of `LightEnv Background Color` was found. `Glow Clear Color` was already ruled unused at level 0 by the glow report.
4. **Behaviour change to check:** the refresh fix changes the episode look for every scene other than forestStage. That is the correct fog and LightEnv, but it is a visible change, so re-check the episode footage comparisons.

Drive artefacts are in `/Volumes/external/mcsm-data/research/2026-10-14/postfx/`: census, matrix, chore keys, asm excerpts, vectors, test logs and the patch. The scratch copy is `/Volumes/mcsm-toolchain/work/scratch-postfx/` (a git repo; baseline commits plus the diff).
