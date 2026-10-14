# Design report: rendering S1's UI from the game's own assets

No repo files were edited. Scratch work (copied disassembly helpers, a footage contact sheet, frame crops) is in `/Volumes/external/mcsm-data/research/2026-10-14/ui/`.

**Bottom line:** in the exe a UI scene is an ordinary scene. It has a perspective camera, D3D meshes drawn through the normal mesh path, Text2 agents in screen orientation, and chores. It renders after the 3D scene in its own full pass chain. The slice already holds almost every asset this needs. The faithful port is therefore "a SceneHost per UI scene", with screen-space Text2 added, rather than a better 2D overlay.

---

### 1. How the exe renders UI scenes

**Scene order and compositing**
- The `Scene Render Priority` setter is **0x494b40** [EXE]. It stores the value at scene+0xb8 and re-inserts the scene into the active list (0xdd580c/0xdd5810, next pointer at +0xc) in ascending order.
- The `Scene Render Layer` setter is **0x4935a0** [EXE]. It stores the value at scene+0xbc.
- The frame render is **0x482ba0**, called from 0x655ae8 [EXE]:
  - It walks the active list, skipping scenes whose +0x31 byte is set (hidden, [INFERRED]).
  - For each remaining scene, **0x4828b0** builds a 0x28-byte record whose +0x18 field is the Render Layer.
  - It insertion-sorts up to 32 records by layer (0x482e64…). That gives **layer, then priority, then activation order** ([INFERRED] ascending and stable, from the `jge` compare).
- The outer loop **0x485370–0x4860c6** is **scene-major** [EXE]. Each record gets its own full pass chain:
  - GBuffer: 0x4822e0, called at 0x485714;
  - Main_Alpha: 0x482790, called at 0x48596c;
  - Main_AfterPostEffects: 0x482810, called at 0x485d48.
- Each pass goes through **0x4820e0**, which emits `Scene "%s"` (0xc34bf8). For any view after the first it also emits `Scene Clear "%s"` (0xc34c04) when that view's clear flags (+0x29/+0x2a/+0x2b) are set.
- So each UI scene draws over the finished 3D frame, with its own camera and post chain. **Whether depth is cleared between scenes is not traced** (open item P0-b).

**Values in ep101** [LOCAL, manifest]

| Scene | Render priority |
|---|---|
| 3D scenes | 0 |
| ui_struggle | 11 |
| ui_dialog | 50 |
| ui_subtitle | 70 |
| ui_inventory | 90 |
| ui_reticle, ui_menuPause | 100 |
| ui_notification | 120 |
| ui_overlay | 150 |
| ui_popup | 300 |

- Every scene's Render Layer is 0, except `ui_bgMusic_*` (layer 150, priority −1, nothing drawable).

**Camera**
- Every gameplay UI camera (`cam_ui_*`, from `cam_ui.prop`) is **perspective**, not orthographic [LOCAL]:
  - Field of View 20, Aspect Ratio 0 (meaning: use the viewport's);
  - placed at (0, 0, 41), rotated (0,1,0,0) to look down −Z.
  - Two exceptions: `cam_ui_action` sits at z 3 and `cam_ui_struggle` at z 11.57.
- The exe's FOV rule is a vertical angle of 0.75 × FoV × scale (0x5f37c0; REPORT-camera-fov) [EXE prior].
- `UICamera.lua` sets `Field of View Scale` = `Camera - Non-TV Field Of View Scale` on non-TV platforms. That is cam_ui.prop's unnamed key a8c4435f… = 1.0 [LOCAL; the key identity is INFERRED]. On PC the vertical FOV is therefore 15°.
- **What that means on screen** [INFERRED, computed]:
  - At z 0 the visible area is 2·41·tan 7.5° = 10.80 tall × 19.19 wide at 16:9.
  - The authoring is consistent with this: `ui_dialog_background.glb` is exactly 19.2 wide, and `ui_subtitle_text` sits at y −5.4, the bottom edge.
  - So 1 unit = 100 px of a 1920×1080 reference.
- Aspect: S1 forces a 16:9 viewport (binding 0x72d280 → 0x489ac0 / 0x489a90) [EXE prior]. `viewport169` in the player already does this. `AspectRatio.lua` plays per-agent `Aspect Ratio - Chore` on ratio changes; this is moot at a forced 16:9 [LOCAL].

**Lighting and blending of UI meshes**
- UI scenes set: After Effects off, Fog off, LightEnv off, HDR lightmaps off [LOCAL]. Ambient Color is (1,1,1) on 55 UI scenes and (0,0,0) on 14 (e.g. ui_subtitle, which has only text). Gameplay UI scenes have no lights.
- So the normal S1 mesh shading reduces to texture × diffuse × ambient.
- Only the 3D UI scenes have real lights: ui_diorama, ui_credits, ui_characterSelect*, ui_cubeStat. That is another reason to use the normal look path rather than a 2D shortcut.
- UI glbs carry `alphaMode BLEND` and mFlags 0x1C0. Mode 1 is SrcAlpha / InvSrcAlpha; the demotion rule is at 0x6a20e2 (REPORT-crack-alpha) [EXE prior]. S1 blends in display space, which `installTtLook` already models.

**Agent keys that drive UI meshes** (already generic in `AgentLook` / `SceneBinding`)
- Visibility: `Runtime: Visible` and per-texture `<stem> - Visible`.
- Position: chores and Lua `AgentSetWorldPosFromLogicalScreenPos`.
- `Render Axis Scale`. The dialog timer chore keys only `Render Axis Scale` and `Render Diffuse Color` (green → yellow → red) [LOCAL chore].
- `Render Diffuse Color`, `Render Constant Alpha`.
- D3D Mesh swaps (`telltale.altMesh`, the keyboard prompt keys).

**New keys the UI needs**
- **`Render Layer`** sorts draws inside a scene. ui_dialog uses background −2/−3, mask 0, bar 2; the struggle pointer is 20; `ui_mask` is −400.
  - Text2's `Text Render Layer` setter 0x6bc170 writes RenderObject+0x20, the draw item's sort layer [EXE]. Items are tagged (pass, layer, counter) via 0x67aae0 [EXE prior].
  - The mesh render object registers the same setter at 0x6a9bb7 / 0x6a9bf9 [EXE]. That those registrations are for `Render Layer` is [INFERRED].
- **`Render Depth Write Alpha`** (string 0xc300ac). `ui_mask` uses Constant Alpha 0, layer −400 and Depth Write Alpha true, at z 0.07 in front of the timer bar (z 0.0135). It is an invisible depth mask that clips the bar [LOCAL]. So UI scenes need depth test and write between their own meshes. The consumer of this key is untraced.

**Text2 in UI**
- UI text uses orientation 0, Screen: the `module_text2` default, which UI props don't override [LOCAL]. The path is 0x6d3f1d–0x6d4416 (REPORT-text2-render §2.4) [EXE prior]:
  - the anchor (agent pos + rot·(Text Offset + Extents snap)) is projected through the scene camera (0x5f87a0), then y ← 1 − y;
  - optional Confine clamps it into [0.025, 0.975];
  - the text is drawn by an orthographic camera spanning refW′×refH reference pixels (near/far 0/100), scaled by Text Scale·NonProp, with no z-test.
- `ui_text.prop` sets Reference Screen Size 1920×1080, Text Color 0.878, shadow height 3 at α 0.7, font `mojangBitmap_small` [LOCAL].
- **Check:** `ui_overlay_text.prop` (the fade) has Min 10×6 → ×100 = 1000×600 px, × Text Scale 2 = 2000×1200 px. That covers the 1920×1080 reference, so the model is consistent [LOCAL + INFERRED].
- The draw is pass 5 Main_Alpha, SceneSimple_Texture shaders, unlit, and point-sampled for the noFilter font [EXE prior].
- **Untraced:** the Text Background box (0x9bf160 / 0x9be8e0). It drives the subtitle backing (black, Background Alpha Multiply 0.5, Extrude 5) and the screen fade.

### 2. What the slice already contains

- **Scenes:** all 72 ui_* scenes are in the ep101 manifest with `kind: ui` and `renderPriority`. They have **no `fscene`**: `slice_job.dart` emits `fscene` only for `kind == '3d'` (line 1055) and builds `.fscene` files only for `ep?.scenes ?? [main]` (line ~1100).
- **Mesh agents:** 441 ui_* agents carry meshes, and **441 / 441 have existing outputs** (glb meshes, plus rigs for the skinned ones such as `ui_dialog_controller*` and `ui_reticle_icon*`). That is 157 `meshes/ui_*.glb` and 548 `textures/ui_*` files.
  - Example: `ui_dialog_mouse.glb` is a 5.5×0.64 quad with `textures/ui_dialog_mouse.png`.
- **Fonts:** all 10 S1 fonts are converted (`fonts/*.json` plus pages): pexico_*, mojangBitmap_*, Bevan, Rockwell.
- **Props:** `json/prop` holds every UI prop (ui_text, ui_subtitle_text, ui_dialog_mouse, ui_mask, cam_ui, …).
- **Chores:** `json/chore` holds the UI chores (timer, Show/Hide, mouse Select/Deselect, struggle fills, prompt families).

**Needed in the slicer:** emit `scenes/<ui>.fscene` for kind `ui` (`buildSliceScene` already filters agents by scene tag) and set `'fscene'` in the manifest entry, then re-slice ep101. The alternative of building nodes from manifest entries in the player would duplicate the fscene path; I don't recommend it.

### 3. Architecture proposal for the player

**A. UI hosts (`apps/mcsm_player/lib/src/app/scene_host.dart`, `scene_hosts.dart`, `session.dart`)**
- Load a `SceneHost` for each active, non-hidden ui_* scene that has drawables, with `SceneHost.load(game, a, 'ui_dialog.scene', episode: true)`. This works unchanged once the fscene exists.
- `syncHosts` today keeps only 3D scenes (`_is3d`). Add a second `SceneHosts` keyed by the UI scenes in `game.scenes.active`, preloaded at session start; the set is small and UI.lua adds them early.
- Camera: the UI scene's camera agent (`g.scenes.scene(name).camera`) through the existing camera path (`cameraFov` 0.75 rule, Camera Push, the same z mirroring).
- **Paint (`_ScenePainter.paint`, realtime_mode.dart ~660, and capture):** after `scene.render(c, canvas, viewport: vp)`, render every drawn host in exe order: stable sort by Scene Render Layer, then active-list order. Generalise to one list holding the current 3D host and the UI hosts.
  - With no skybox, flutter_scene clears each scene to transparent and composites it with `drawImageRect`, so each UI scene lands over the frame like the exe's scene-major chain.
- Look: `LookBinding.attach` with `SceneLook.read(scene: ui)` already picks up ambient, no fog/LightEnv and no glow (After Effects off). Two additions:
  - map `Render Layer` (and `Text Render Layer`) onto flutter_scene's `Node.renderOrder` (0.24.3 `node.dart:150`, which pins translucent order);
  - support `Render Depth Write Alpha` (a translucent/invisible material that writes depth) for `ui_mask`.
- Binding: `SceneBinding` already applies chores and property state per node: visibility, Render Axis Scale (timer), Diffuse Color, alt meshes (QTE keys), texture Visible keys. The UI chores then animate the real meshes, including the timer, the mash fill and button select/deselect.

**B. Screen Text2 (`binding/world_text.dart`, `mcsm_look_scene` `WorldTextDraw`, `mcsm_look` `layoutText`)**
- `WorldTextBinding` skips ui_ scenes (world_text.dart:74) and orientation ≠ 2 (:111). Add orientation 0 (and 1 later):
  1. Project the anchor through the UI scene camera (`worldToScreen`, mcsm_game `api/rest.dart`), then apply Confine.
  2. Place the glyph mesh on a plane facing the camera at the anchor's view depth *d*, scaled per reference pixel by (2·d·tan(vfov/2)/refH) × Text Scale·NonProp. A plane parallel to the image plane maps affinely, so this equals the exe's ortho draw exactly, and the text stays inside the scene's Main_Alpha sort, ordered by `renderOrder`.
  3. Turn depth test off for orientation 0.
  4. Put the transform on the node rather than baking it into the cache key; today `model` is part of the key, so a moving anchor rebuilds every frame.
- Add the Text Background box (after its trace), Max Lines (the subtitle uses 2), and Percent To Display / Playback Speed.

**C. What stays in Flutter**
- The virtual cursor, until the exe's PC cursor is traced.
- Letterbox bars, the F1 debug panel and the end-of-slice card.

**D. What `OverlayModel` becomes**
- `overlayOf` (mcsm_game `overlay.dart`) stays as a headless *semantic* model used by `d1_test` / `montage_data_test`, the autopilot, the panel and route checks.
- `paintOverlay` stops drawing texts, marks, prompts, the timer and the fade when `--ui=assets` (the default once P2 lands). `--ui=overlay` stays for A/B comparison until then.

### 4. Phasing, validation, risks

**P0 — traces (small, before code)**
- a. The Text Background box (0x9bf160 / 0x9be8e0: Min W/H, Extrude, colour × Background Alpha Multiply).
- b. Whether and where depth is cleared between scenes in the 0x485370 loop (the Scene Clear flags).
- c. The consumer of `Render Depth Write Alpha`, and confirm the key names registered at 0x6a9bb7 / 0x6a9bf9.
- d. How the PC cursor is drawn.

**P1 — meshes from assets (texts still from the overlay)**
- Slicer: UI fscenes; re-slice ep101.
- UI hosts with Render Layer → `renderOrder` and the depth mask.
- Covers: dialog buttons and backings, the timer bar (masks, colour chore), the reticle crosshair and verb backings, struggle/QTE prompts with keyboard alt meshes and the mash fill, and the notification backing.
- Drop `OverlayMark` / `OverlayPrompt` / timer painting.

**P2 — screen Text2**
- Subtitles with background, choice texts, reticle noun/verb, notification text, "Paused".
- The fade comes from `ui_overlay`'s background box.
- Retire overlay text painting.

**P3 — menus**
- Inventory, pause menu, header/popups and the list templates (`ui_listButton` etc. are probably cloned by Lua; check runtime-agent node creation in `SceneBinding.runtimeOnly`).

**P4 — 3D UI scenes**
- Diorama, character select, credits: lit, with characters, once the slice reaches the menus.

**Validation**
- Footage is `reference/footage/ep101-gamezard-0-10m.mp4` (1920×1080, 60 fps; footage t = 253.59 + runtime t, from status-sp3f). Crops are in the scratch `frames/`:
  - 270 s: a subtitle in speaker colour (salmon) on a 50% black box;
  - 274 s: the choice with the segmented green/yellow timer bar, dark rounded backing bars and the notification "You have a limited time to choose!";
  - 535 s: the free-walk inventory hotbar on the left and the reticle crosshair.
- **The footage was played on an Xbox pad.** It shows the controller layout (`ui_dialog_controller*`, X/Y/B/A facebuttons), not our mouse layout.
  - Pixel registration of the dialog needs a controller-mode run (pad input is still open, per status-sp4d2).
  - Subtitles, the timer bar, the backings, the reticle, inventory and notifications can be registered now with the `research/2026-10-11/sp3f/accept.py` method, using new crops.
- Also: golden PNGs from capture mode per UI scene. Geometry asserts: the timer's mask positions; the subtitle anchor at −5.4 lands at the bottom edge; 1 unit = 100 ref px.

**Risks**
- **Performance:** one `Scene.render` (offscreen target plus `drawImage`) per drawn UI scene, about 4–7 active at once. Skip scenes with no visible drawable. Later, merge the `cam_ui` scenes that share an identical camera (z 41, FoV 20) into one Scene with `renderOrder` bands.
- **Compositing:** a transparent-cleared, premultiplied, display-space image composited over must equal blending directly. This needs a pixel test, including the alpha accumulation.
- **Unmodelled semantics:** depth-mask behaviour and the between-scene depth clear.
- **Sampling and resolution:** point sampling for the noFilter font and UI pages; render UI at device pixel ratio.
- **Unimplemented Text2 features:** Percent To Display and Max Lines.
- **Mouse layout has no footage reference.**
