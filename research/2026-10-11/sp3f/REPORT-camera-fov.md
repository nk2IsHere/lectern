# SP3f research: camera FOV axis and lens changes (S1, treehouse D1)

Research subagent report, saved by the executor (subagents can't write report files). The scripts are in this folder (`fov_*.py`). Game-derived outputs (footage frames, registration logs, lens table, chore summaries) are off-repo in `/Volumes/external/mcsm-data/research/2026-10-11/sp3f/camera-fov/`.

**Tags:**
- [exe 0x…] is `s1/GameApp.exe` (32-bit x86), read with `research/2026-10-10/sp3e2/dis.py` over `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm`.
- [LOCAL: …] is a slice file or a decrypted Lua script (`/Volumes/external/mcsm-data/research/2026-10-10/sp3/scenario/pseudo/*.pseudo.lua`).
- [footage t=…] is `/Volumes/external/mcsm-data/reference/footage/ep101-gamezard-0-10m.mp4`.
- [SRC] is prior art, used only as a cross-check.

## Summary

- **The axis (PROVEN, exe and footage).** GameApp.exe builds the projection with a **vertical** angle of `Field of View × Field of View Scale × π/240` radians, which is **vFOV° = 0.75 × FoV × scale**.
  - The aspect is the camera's `Aspect Ratio` when it is above 0. Every scene camera has 0 (from `module_camera.prop`), so the viewport's aspect is used. S1 forces the viewport to 16:9.
  - The engine calls the member `mHFOV`, a legacy 4:3 "horizontal" angle. It turns it into a vertical angle by multiplying by 3/4, which is linear in the angle, not exact in tan.
  - CameraLens.lua writes the 35 mm full-frame **diagonal** angle into `Field of View` with no conversion. So a lens's vertical FOV is 0.75 × its diagonal angle.
- **The footage agrees.** The OTS shot in the footage measures **vFOV 25.75° (±0.02°)** in three frame pairs; the rule predicts **25.760°** for 70 mm.
  - Rejected: vertical as rendered now (34.35°), horizontal at 16:9 (19.72°), the diagonal of the 16:9 frame (17.23°), and every 85 mm reading (21.6° or less).
  - The zoom between the footage and our frame is **1.352×**, not about 2×.
- **The lens (PROVEN, data).** The 85 mm key at 8.266 is on **`cam_cutsceneChore`**, not on `cam_olivia_OTS`. At the same instant the active camera becomes `cam_olivia_OTS`, whose lens is `lens_70mm` (set by the blocker at 0.538).
  - So 34.347° is the right `Field of View` for that shot, and our director's lens logic is correct; only the player's axis is wrong.
  - REPORT-scenario's line "8.27 cut to cam_olivia_OTS, lens to 85 mm" mixes up two agents.
- **What to change:**
  - The player renders `fovRadiansY = FoV × scale × π/240` and letterboxes to 16:9.
  - The director keeps reporting the `Field of View` number (CameraGetFOV semantics), because the composer's cut detector uses it.
  - The other divergences are in §3.4; none of them affects D1's OTS shot.
- **Out of scope, but seen.** The exterior shot (footage 253.6–263.5) does not match in camera **path**.
  - A sibling dump shows a "(Post Ratings)" `cs_treeHouse_1`, 17.95 s long, that nests the original chore at 4.5 s. Its `cam_cutsceneChore` starts at y = 2.28.
  - That matches the footage, which cranes up from the forest floor through the canopy. Ours stays level at y ≈ 18.5.
  - Details are in §4.5.

## 1. Projection axis in GameApp.exe

### 1.1 Property to Camera member [exe, PROVEN]

The camera agent setup registers three key callbacks. Each sets a member and marks the frustum and projection dirty (`+0x161`, `+0x163`).

| Property | Callback registered at | Member | Callback |
|---|---|---|---|
| `Field of View` (string 0xc45f68) | 0x5fa3c1..0x5fa435 | `+0x168` (`mHFOV`, degrees) | 0x5f37c0 `SetHFOV`; also sets `+0x170` = 1/(2·tan(FoV·scale·π/360)), which uses the full angle |
| `Field of View Scale` (0xc45f54) | 0x5fa43a..0x5fa4ae | `+0x16c` (`mHFOVScale`) | 0x5f3830 `SetHFOVScale`, with the same `+0x170` update |
| `Aspect Ratio` (0xc45f44) | 0x5fa4b3..0x5fa527 | `+0x164` (`mAspectRatio`) | 0x5f38a0 |

- The member names `mHFOV` and `mHFOVScale` are the exe's meta strings 0xc36f14 and 0xc36f08, stored at 0x4d29fe and 0x4d2a61.
- Lua `CameraGetFOV` (0x7729c0, registered at 0xc19fa5) returns `+0x168 × +0x16c`, which is the `Field of View` number.
- `CameraSetFOV` (0x772b20) calls 0x5f37c0.

### 1.2 Projection matrix [exe, PROVEN]

**0x5f4320 `Camera::_BuildProjectionMatrix(out, zn, zf)`:**
- If `zn == zf`, it uses `mNearClip` and `mFarClip` (`+0x174`, `+0x178`).
- If the camera is orthographic (`+0x17c`), it calls 0x672880.
- Otherwise:
  ```
  fov    = [+0x16c] * [+0x168] * [0xc45b18]        ; 0xc45b18 = 0.0130899698f = pi/240
  aspect = [+0x164] > 0 ? [+0x164] : 0x489ae0()    ; viewport width / height
  call 0x672740(out, fov, aspect, zn, zf)
  ```

**0x672740 `PerspectiveFov(out, fovY, aspect, zn, zf)`:**
- `m11 = 1/tan(fovY/2)`. The tan is 0xb53cc7, the CRT single-precision routine; its main path divides (divsd), as tan does.
- `m00 = m11/aspect`, `m22 = zf/(zn−zf)`, `m23 = −1`, `m32 = zn·zf/(zn−zf)`. This is the right-handed D3DX layout.
- **So the angle is vertical, and the horizontal follows from the aspect.**

**Other uses of the camera FOV:**
- 0x5f4450 `GetProjectionMatrix` caches the matrix at `+0x120` and rebuilds it when `+0x163` is set.
- The render-view setup copies that matrix (via the call at 0x67be30), the view matrix and near/far into the render camera parameters.
- At 0x67bec4 it also calls 0x5f3fb0 `GetAdjustedFOV(&h, &v)`, which gives `v = FoV·scale·π/240` and `h = v·aspect`. That linear horizontal is used only for effect and culling parameters.
- Every other use of the π/240 constant agrees: the frustum at 0x5f4150, the cull cone at 0x5f59cf, and the world/screen helpers at 0x5f8713 and 0x5f9325.

### 1.3 Aspect [exe + LOCAL, PROVEN]

- **The fallback.** 0x489ae0 returns `int[0xdd3d58] / int[0xdd3d5c]`, the viewport size.
- **Sizing the viewport.** 0x489720 `SetScreenSize(w, h)` stores the window size at 0xdd3d60/64.
  - When the force-16:9 flag (0xdd3d8c) is set and `|w/h − 16/9| > 0.01`, it pillarboxes (`w = h·16/9`) or letterboxes (`h = w/(16/9)`).
  - Otherwise the viewport is the window.
- **Who sets the flag:**
  - `Project.lua` line 181 calls `RenderForce_16_by_9_AspectRatio(true)` [LOCAL]. The binding 0x72d280 sets the flag (0x489ac0) and the aspect 1.7778 (0x489a90).
  - `EpisodeSystem.lua` calls `RenderSetAspectRatio(1.7777777910232544)` [LOCAL].
  - `AspectRatio.lua`'s preference callback returns early when `SubProject_IsEpisode()` is true [LOCAL].
- **The cameras.** `module_camera.prop` has `Aspect Ratio` = 0.0 [LOCAL: `json/prop/module_camera.prop.json`]. So every scene camera projects at the viewport aspect: 16:9 in-game, letterboxed on other window shapes.
  - `module_camera.prop` also sets `Field of View` = 60 and `Field of View Scale` = 1.
  - `UICamera.lua` changes `Field of View Scale` only on `cam_ui.prop` cameras.

**Cross-check [SRC, prior art].** TelltaleToolLib `T3/Camera.h` `_BuildProjectionMatrix` uses `PerspectiveFov((mHFOV * mHFOVScale) * 0.01308997f /*pi/240*/, mAspectRatio, …)`, and its `GetAdjustedFOV` matches. This agrees with the trace above, which stands without it.

## 2. CameraLens.lua: what `Field of View` holds [LOCAL: CameraLens.pseudo.lua, PROVEN]

- **`fToFov(f) = 2·deg(atan(43.2666 / 2f))`.** 43.2666 = √(36² + 24²), the full-frame diagonal.
  - `SetFocalLength` (main/16) and `ApplyAllSettings` (main/21) write the result straight into `AgentSetProperty(camera, "Field of View", …)`, with no unit or axis conversion.
- **`ApplyAllSettings` runs every frame.** `OnSceneFinishedLoading` adds it to `Callback_OnPostUpdate`, and each frame it rewrites the current camera's `Field of View` = fToFov(mFocalLength).
  - So a lens camera's own `Field of View` is never used: not the 35 on `cam_cutsceneChore`, the 60 from `module_camera`, or the 49.13 in `cam_cutscene.prop`.
- **Every scene camera has a lens.** `module_camera.prop` → `cam_lensKit.prop` → `Lens - Current Lens` = `lens_default.prop`, fixed at 46.393 mm (range [46.39, 46.39]), which gives FoV = 50.000°.
- **Lens table** (`fov_lens_table.py`; vFOV = 0.75·FoV; hFOV at 16:9):

| Lens | Default f (mm) | Range | FoV prop | vFOV | hFOV 16:9 |
|---|---|---|---|---|---|
| lens_default | 46.393 | fixed | 50.000° | 37.500° | 62.220° |
| lens_42mm | 42 | fixed | 54.504° | 40.878° | 67.051° |
| lens_50mm | 50 | fixed | 46.793° | 35.095° | 58.685° |
| lens_61mm | 61 | fixed | 39.054° | 29.290° | 49.836° |
| lens_70mm | 70 | fixed | 34.347° | 25.760° | 44.245° |
| lens_85mm | 85 | fixed | 28.558° | 21.419° | 37.167° |
| lens_100mm | 100 | fixed | 24.414° | 18.310° | 31.975° |
| lens_120mm | 120 | fixed | 20.439° | 15.329° | 26.910° |
| lens_35mm_120mm | 95 | 35–120 | 25.657° at activation | 19.243° | 33.543° |
| lens_70mm_120mm | 95 | 70–120 | 25.657° at activation | 19.243° | 33.543° |

## 3. Lens changes in D1

### 3.1 What the chores key [LOCAL: `json/chore/*.json` via `chore_summary.py`, plus a scan of every slice chore]

**`env_forestTreehouse_cs_treeHouse_1` (13.45 s).** These are its only camera, lens and FOV keys:

| Agent | Property | Keys |
|---|---|---|
| `adv_forestTreehouse.scene` | `Active Camera` | 2.000 → `…cs_treeHouse_1.chore:cam_cutsceneChore`; **8.266 → `…:cam_olivia_OTS`** |
| `cam_cutsceneChore` | `Lens - Current Lens` | **4.104 → lens_70mm.prop; 8.266 → lens_85mm.prop** |
| `cam_cutsceneChore` | `Lens - Focal Length`, `- Focus Distance`, `- Auto Focus Enabled` | tracks exist, no keys |
| `cam_cutsceneChore` | absoluteNode | −0.228 pose A (8.61, 18.50, 36.70); 8.266 pose B (7.27, 18.25, 32.54); 8.266 pose C (2.07, 17.42, −10.62), a reverse angle behind Olivia; 13.45 pose D (1.90, 17.42, −10.21) |

No chore keys `Field of View`, `Field of View Scale` or `Aspect Ratio` on any treehouse camera.

**Blocker `bg_forestTreehouse_treeHouse_blocker` (slot 1, 21.97 s).** It sets each conversation camera once:

| Camera | Lens key | Pose key |
|---|---|---|
| **cam_olivia_OTS** | **0.538 → lens_70mm** | 0.308, at (−0.737, 17.599, 3.502) |
| cam_olivia_CU | 0.405 → lens_70mm | |
| cam_olivia_MED | 0.405 → lens_61mm | |
| cam_jesse_CU | 0.294 → lens_70mm | |
| cam_jesse_MED | 0.496 → lens_61mm | |
| cam_jesse_OTS | 0.289 → lens_70mm | |

**Later D1 chores:**
- `cs_treeHouse_5`: Active Camera `cam_olivia_OTS` at 0.
- `cs_treeHouse_6`: Active Camera `cam_Olivia_OTS` at 0; `cam_cutsceneChore` lens 70 mm at 1.645.
- `cs_treeHouse_7`: Active Camera `cam_cutsceneChore` at 0; lens keys 50 (0.0), 70 (3.452), 61 (12.175, 13.747), 70 (19.849).

**Zoom and `_att` cameras:**
- No D1 chore keys a zoom (`Lens - Focal Length`). The zoom lenses appear later: `action_sitUp_1`, `cs_forestWalk_19`, `cs_dragonCostume_1`, and blocker03's `cam_jesse_OTS`.
- The `_att` cameras are attached to character nodes through `Scene: Location Info`; for example, `cam_olivia_OTS_att` is on Olivia's node `abf7b1f744de42e0` at +3.878 x.
- Only the forestWalk chores use the `_att` cameras; D1 does not.

### 3.2 Why our director stays at 34.347° [LOCAL + Lua, PROVEN]

- **From 2.0 to 8.266** the active camera is `cam_cutsceneChore`. Its `Lens - Current Lens` track holds the first key's value before 4.104, so it has lens_70mm from the start. That hold is now PROVEN in the exe, see D3.
- **From 8.266** the active camera is `cam_olivia_OTS`, with lens_70mm from the blocker, which is again 34.347°.
- **The 85 mm key hits an inactive camera.** It lands on `cam_cutsceneChore` in the same frame that camera stops being active. CameraLens.lua ignores it, in either callback order:
  - **If the lens callback runs first:** `OnLensSelectionChange` (main/24/1) sees `agent == mCurCamera` and `SceneGetCamera == agent`, and starts a deferred re-activation of `cam_cutsceneChore`. The camera-change callback then calls `CameraLensInternal_OnCameraActivate("cam_olivia_OTS")`, which starts with `ThreadKill(mCachedCameraThread)` and so kills that re-activation.
  - **If the camera change runs first:** `SceneGetCamera` is already `cam_olivia_OTS`, so the lens callback returns.
  - Either way the end state is `cam_olivia_OTS` with 70 mm, which the footage confirms (§4).

### 3.3 The engine's lens model [LOCAL: CameraLens.pseudo.lua]

1. **`OnAgentSetup`.** On agents parented to both `cam_lensKit.prop` and `module_camera.prop` (but not `cam_ui.prop`), it adds key callbacks on `Lens - Focus Distance`, `Lens - Current Lens`, `Lens - Focal Length`, `Lens - Aperture`, `Lens - Auto Focus Enabled` and `Depth Of Field Enabled`. It also hooks the scene's camera-change callback to `CameraLensInternal_OnCameraActivate`.
2. **Activation (main/27).** It runs on a camera change, or on a lens change on the current camera.
   - It kills any pending activation, calls `RenderDelay(1)`, then starts a thread that `Yield`s until `RenderIsRendering()`.
   - Only then does it set `mCurCamera` and `mCurLensProps = Lens - Current Lens`.
   - If there is no lens, or the lens lacks the `lensDefinition.prop` global, it calls `ClearLensSettings` and stops; the engine then uses the camera's own `Field of View`.
   - If the camera or the lens changed, it calls `ClearLensSettings` (zoom = −1) and then `ApplyLensSettings`.
3. **`InitFocalLength` (main/17).**
   - `mFixedLens = (min == max)`.
   - `default = RangeClamp(zoom, Default Focal Length)`; `pct = (default − min)/(max − min)`, or 0 on a fixed lens.
   - `SetFocalLength` sets `mFocalLength = min + (max − min)·pct` and writes `Field of View = fToFov(mFocalLength)`.
   - Then `RenderDelay(1)`, then `Lens - Focal Length := pct`. That write fires the callback with an unchanged value, so it does nothing.
4. **`OnFocalLengthChange` (main/24/2).** It acts only when `agent == mCurCamera` and a lens is current.
   - It clamps the value to `[0, endRange]`, where `endRange` is 0 on a fixed lens and 1 otherwise, writing back the clamped value if it changed.
   - Then it calls `SetFocalLength` (as a zoom fraction) and `UpdateDOF`.
5. **Every frame (`ApplyAllSettings`).** It writes `Field of View = fToFov(mFocalLength)` on `mCurCamera`.
6. **`CameraCutDetector.lua`.** It compares `CameraGetFOV` values (FoV·scale, in degrees) against the change in the forward vector, and holds `RenderDelay(4)` on a camera change.

### 3.4 Divergences: our director and player versus the engine

| # | Ours | Engine | Effect | Status |
|---|---|---|---|---|
| D1 | The player renders `fovRadiansY = FoV·scale` (degrees → radians) | `vFOV = FoV·scale·π/240` (×0.75) | **Every shot is 1.35× too wide**: 34.35° instead of 25.76° vertical at 70 mm | PROVEN (exe + footage) |
| D2 | The player uses its render target's aspect and fills the window | A 16:9 viewport, letterboxed or pillarboxed when the window differs by more than 0.01; aspect 16/9 | None at 1280×720; wrong framing in other real-time window shapes | PROVEN (exe + Lua) |
| D3 | The director holds the first `Lens - Current Lens` key before it | `KeyframedValue<Handle<PropertySet>>::ComputeValue` 0x8ad840 (vtable 0xc5ea8c, slot 8, the same slot as bool 0x7d4f00 and float 0x5bd1c0): when the first key is later than t, or there is one key, it jumps (0x8ad936) to 0x8addd4, which outputs `samples[0].value` at full contribution. An empty track outputs weight 0 (0x8ad872) | The director matches the exe. The 3c ruling's "35°" estimate for the no-hold case was wrong anyway: without a hold the lens would be lens_default, 50° (vertical 37.5°). Tension: under the Post Ratings chore the hold should give a visible zoom at nested start (footage ≈258.1), and there is none (§4.5) | Hold PROVEN in ComputeValue; end to end UNRESOLVED |
| D4 | The lens applies in the activation frame | Deferred: `RenderDelay(1)`, a thread waiting on `RenderIsRendering`, then `RenderDelay(1)`; the cut detector also holds 4 frames | Not visible, because the held frames hide it | PROVEN (Lua); invisibility INFERRED |
| D5 | The zoom is set only from runtime change events after activation | `InitFocalLength` writes the default fraction into `Lens - Focal Length`; a chore that keeps a different constant zoom key changes it again on its next write and re-applies | None in D1. A risk where a held zoom key spans a camera re-activation (`action_sitUp_1`, `cs_forestWalk_19`) | INFERRED |
| D6 | `CameraView.fovDegrees` = FoV·scale | `CameraGetFOV` = FoV·scale, which the cut detector uses | **Correct; keep it.** `mcsm_look/composer.dart` needs FoV degrees, not the vertical angle | PROVEN |
| D7 | A camera without a lens uses `Field of View` | Same, and also a lens lacking the `lensDefinition.prop` global. Every `module_camera` camera inherits lens_default (50°), so 60° applies only outside the lens kit | None | PROVEN |
| D8 | — | Effects get `GetAdjustedFOV`'s linear `h = v·aspect`; TelltaleToolLib shows `HFOVParam = 2·tan(h/2)` [SRC]. Separately, `+0x170` = 1/(2·tan(FoV·scale/2)) uses the unscaled angle | Only if a 3e shader needs a camera FOV parameter | PROVEN for `h` and `+0x170`; the effect-param use is [SRC] |

## 4. Footage check

### 4.1 Same shot and pose [footage + LOCAL]

- **Time mapping.** The cut to `cam_olivia_OTS` is at **footage 266.350 s**: the frame difference peaks at 86 against a background below 20 [footage t=265.5–267, 60 fps]. So nested chore t = footage − 258.08.
- **Same content.** In 266.4–272 s the footage shows the same layout as our `reports/3e2/run1/frame_{9.00,10.50,12.00}.png`: Jesse in the foreground (another skin), Olivia at the window, the torch at right, the painting and the bookshelves.
- **Static camera.** `cam_olivia_OTS` has one absoluteNode key, in the blocker.

### 4.2 Method (`fov_register.py`)

- **Model.** The same pose with a different FOV means the background maps by a pure zoom about the centre: `x_f = s·x_o + t`, with x in image heights. Then `s = tan(vFOV_ours/2) / tan(vFOV_footage/2)`.
- **Features.** Gradient magnitude of blurred log-luminance, so lighting differences matter less.
- **Masks.** Characters, the sword, the subtitles, the torch flame and the near-left foreground object are masked out in both images.
- **Search.** Masked normalized cross-correlation (Padfield, skimage `cross_correlate_masked`) gives the best translation at each s.
  - s is swept from 1.0 to 2.4 in steps of 0.02 at 540 px.
  - Then it is refined over ±0.012 in steps of 0.0005 at full 1080 px. Warps are exact centre-to-centre affines.
- **Self-test.** A synthetic footage frame (ours ×1.5, shifted (+0.02, −0.01)) gives s = 1.5000 and t = (+0.0204, −0.0093).

### 4.3 Results

| Footage frame | Our capture (vFOV 34.347°) | s | NCC | t (heights) | Footage vFOV |
|---|---|---|---|---|---|
| 267.07 (chore 9.0) | frame_9.00 | 1.3520 | 0.654 | (0.000, +0.0005) | 25.751° |
| 268.57 (chore 10.5) | frame_10.50 | 1.3520 | 0.896 | (0.000, +0.0005) | 25.751° |
| 270.07 (chore 12.0) | frame_12.00 | 1.3520 | 0.892 | (0.000, +0.0005) | 25.751° |
| **mean** | | **1.3520** | | | **25.75° (±0.02°)** |

- **Precision.** NCC falls on both sides within ±0.001 in s.
- **No competing peak.** The best NCC outside s = 1.25–1.45 is 0.26–0.45, well below the main peak.
- **Orientation.** t ≈ 0 means our camera orientation matches the game's to about 0.03°.

**Hypotheses** (`fov_hypotheses.py`; s is the footage's predicted zoom relative to our capture):

| Hypothesis | 70 mm vFOV | s | 85 mm vFOV | s |
|---|---|---|---|---|
| A: vertical (current player) | 34.347° | 1.000 | 28.558° | 1.214 |
| **B: exe rule, ×0.75 (π/240)** | **25.760°** | **1.3515** | 21.419° | 1.634 |
| C: horizontal at 4:3, exact tan | 26.100° | 1.3333 | 21.613° | 1.619 |
| D: horizontal at 16:9 | 19.723° | 1.778 | 16.294° | 2.159 |
| E: diagonal of the 16:9 frame | 17.231° | 2.040 | 14.225° | 2.477 |

**Conclusion (PROVEN).** The measured 1.3520 is **B at 70 mm**: one step of 0.0005 away. It implies FoV 34.335° and f = 70.03 mm.
- C is 37 steps away, so the linear ×0.75 is confirmed.
- Every 85 mm reading and every horizontal or diagonal reading misses by 0.27 or more.

### 4.4 Landmarks by eye (frame_9.00 against 267.07)

Offsets are from the image centre, in image heights.

| Landmark | Ours | Footage | Ratio |
|---|---|---|---|
| Painting, left edge | 0.208 | 0.280 | 1.34 |
| Painting, right edge | 0.331 | 0.444 | 1.34 |
| Window, top | −0.2125 | −0.285 | 1.34 |
| Torch stick | 0.465 | 0.625 | 1.34 |

These agree with the registration. An estimate taken from the window's left edge is misleading: in our frame a mismatched foreground column covers that edge.

### 4.5 Other differences seen (not FOV; for 3f)

**The exterior camera path.**
- **What the footage shows** (t=253.6–263.5): one continuous crane.
  - It starts on the forest floor, with a Gabriel poster and the narrator's "But when one story ends, another one begins."
  - It rises through the canopy (leaf close-ups at footage 260.5–262.7) and comes out at ≈262.8 above the tree.
- **What we play.** A level dolly at y ≈ 18.5 that frames the treehouse from chore 0.
- **The likely explanation.** A sibling dump, `/Volumes/external/mcsm-data/research/2026-10-11/sp3f/chore_postratings_cs_treeHouse_1.txt`:
  - It shows a "(Post Ratings)" `cs_treeHouse_1`, 17.95 s long, that nests the original at 4.5.
  - Its own `cam_cutsceneChore` absoluteNode starts at (7.62, **2.28**, 36.72).
  - It enables the narrator line 367346032 at 2.355–6.242.
  - The outer chore would then start at footage ≈253.58, and the subtitle timing fits.
  - Its outer `Lens - Current Lens` track is empty, so it adds nothing (weight 0).

**The D3 tension.** With the exe hold, the nested chore's start (footage ≈258.08) should switch `cam_cutsceneChore` to lens_70mm. Coming from lens_default (50°), that is a visible 1.46× zoom.
- The footage shows **no jump** at 257.95 vs 258.25: the poster is the same size and no frame-difference spike appears anywhere in 253–263 [footage].
- So either the lens was already 70 mm, or CameraLens hadn't adopted `cam_cutsceneChore` as `mCurCamera` before the nested `Active Camera` key. In the second case the camera would show its own FoV 35 (vertical 26.25°), and the later step to 34.35 would be an invisible 1.9%.
- **Decisive test:** render the Post Ratings crane at footage ≈257 and ≈259.5 and register it the same way. The three readings differ: 37.5°, 26.25° or 25.76° vertical.

**The near-left foreground object.** A dark wooden column: its right edge is at −0.69 heights in the footage and −0.285 in ours (×1.35 = −0.38). Far geometry matches, so this is that object's pose or identity, not the camera.

## 5. The rule to implement

**Field of View (director, unchanged).**
- With a lens:
  - FoV = `2·deg(atan(43.26661682128906 / (2f)))`.
  - **On activation** (an `Active Camera` change, or a `Lens - Current Lens` change on the current camera): f = `clamp(Default Focal Length, zoom.min, zoom.max)`.
  - **Afterwards:** f follows `Lens - Focal Length` on the current camera as a fraction: `f = min + (max − min)·clamp(v, 0, fixed ? 0 : 1)`.
- Without a lens: FoV = `Field of View`.
- Multiply by `Field of View Scale`. Expose this number (CameraGetFOV semantics); the composer's cut detector uses it.

**Projection (player, the fix).**
- `fovRadiansY = FoV × FieldOfViewScale × π/240`, i.e. `vFOV° = 0.75 × FoV × scale`. This is a **vertical** angle.
- Aspect = the camera's `Aspect Ratio` if it is above 0, else the viewport's.
- The viewport is forced to 16:9:
  - pillarbox when window w/h > 16/9 + 0.01;
  - letterbox when w/h < 16/9 − 0.01.
  - Capture at 1280×720 is already 16/9.
- flutter_scene's `PerspectiveCamera(fovRadiansY:)` is already vertical (0.24.3 `camera.dart:515`: `height = tan(fovY/2)`, `width = height·aspect`). Only the angle changes; near 0.25 and far 600 stay.

**Triggers:**

| Change | Effect |
|---|---|
| Scene agent `Active Camera` changes | Re-activate: reset the zoom, take the lens default |
| `Lens - Current Lens` on the current camera | Re-activate |
| `Lens - Current Lens` on another camera | Nothing until that camera becomes active |
| `Lens - Focal Length` on the current camera, with a lens | Zoom fraction |
| `Lens - Focal Length` on another camera | Ignored; activation resets it |
| `Field of View` on a lens camera | Overwritten every frame |
| `Field of View Scale` | Multiplies the angle |
| `Aspect Ratio` > 0 | Overrides the viewport aspect (no treehouse camera sets it) |
| Property keys before the first key | Hold the first key, at full contribution (float 0x5bd1c0, bool 0x7d5091, Handle<PropertySet> 0x8ad840) |

**Test values** (scale 1, 16:9; hFOV = 2·atan(16/9·tan(vFOV/2))):

| f (mm) | FoV prop | vFOV (render) | hFOV |
|---|---|---|---|
| 35 | 63.4400° | 47.5800° | 76.1732° |
| 42 | 54.5041° | 40.8781° | 67.0512° |
| 46.39278 (lens_default) | 50.0000° | 37.5000° | 62.2198° |
| 50 | 46.7930° | 35.0948° | 58.6848° |
| 61 | 39.0535° | 29.2901° | 49.8364° |
| **70** | **34.3472°** | **25.7604°** | **44.2454°** |
| **85** | **28.5583°** | **21.4187°** | **37.1669°** |
| 95 (zoom-lens default) | 25.6572° | 19.2429° | 33.5428° |
| 100 | 24.4137° | 18.3103° | 31.9750° |
| 120 | 20.4388° | 15.3291° | 26.9096° |

**Other cases:**
- The `module_camera` default 60 gives vFOV 45°.
- `cam_cutsceneChore`'s own 35 would give 26.25°, but only if no lens applied.
- **D1 expectations:**
  - `cam_cutsceneChore` from 2.0 to 8.266: 25.7604°.
  - `cam_olivia_OTS` from 8.266 through `cs_treeHouse_5` and `_6`: 25.7604°.
  - `cs_treeHouse_7`: 35.0948° at 0, 25.7604° from 3.452, 29.2901° from 12.175, 25.7604° from 19.849.
  - Footage OTS measured: 25.75°.

## 6. Open items

1. **The D3 tension (§4.5).** Run the decisive test: render the Post Ratings crane and register it before and after footage 258.08.
2. **The exterior camera path.** Play the Post Ratings `cs_treeHouse_1`, which wraps the original at 4.5 s; this is the sibling's area.
3. **`docs/formats/visual.md`, "Cameras" (line 8)** still says the axis is unproven. Suggested text:
   > `Field of View` × `Field of View Scale` (degrees) is applied as a vertical angle of FoV·scale·π/240 rad (0.75×), with aspect = `Aspect Ratio` if > 0, else the viewport, which S1 forces to 16:9 [EXE 0x5f4320, 0x672740, 0x489720; footage 25.75° vs 25.76° at 70 mm].

   Also add the Handle<PropertySet> hold (0x8ad840) to the KeyframedValue notes in `docs/formats/narrative.md`.

## Files

**In the repo** (`research/2026-10-11/sp3f/`, no game data):
- `fov_lens_table.py`: the §2 lens table.
- `fov_hypotheses.py`: the §4.3 hypotheses and §5 test values.
- `fov_register.py`: the §4.2 registration. It needs numpy, scipy, skimage and PIL; use `/opt/anaconda3/bin/python3`.

**Off-repo** (`/Volumes/external/mcsm-data/research/2026-10-11/sp3f/camera-fov/`):
- footage frames and comparison images (`frames/`);
- registration logs `reg_*.txt` (first pass) and `reg2_*.txt` (final);
- `lens_table.txt`, `hypotheses.txt`;
- chore summaries for the blocker and `cs_treeHouse_1`.
