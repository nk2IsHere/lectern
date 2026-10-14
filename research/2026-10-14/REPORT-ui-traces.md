# UI trace report: Text2 background box, scene depth clears, Render Layer / Depth Write Alpha, PC cursor

No repo files were edited. Scratch disassembly and helpers are in `/Volumes/external/mcsm-data/research/2026-10-14/uitrace/`: `d.py` (fast indexed disasm), `pp.py` (prop dumper), the `f*.asm` dumps, and `e3_alpha.txt` (the SceneSimple shader).

Two corrections to `REPORT-ui-from-assets.md`:
- **§1 pass chain.** Only the first drawn scene record runs the full GBuffer → post chain. Every later scene, which includes every UI scene, takes a simple forward path and starts with a fresh depth and stencil buffer. Details in (b).
- **§1 Render Layer key.** `Render Layer` at 0x6a9bb7 / 0x6a9bf9 is now proven, not inferred. Details in (c).

---

### (a) Text2 Text Background box

**Keys** [EXE; setters from REPORT-text2-render, re-read here]

| Key | Stored | Notes |
|---|---|---|
| Text Background | R+0xa0 bit 0x80 | 0x6d1ed0; sets the mesh dirty |
| Min Width / Min Height | R+0x40 / R+0x44 = v×100 | 0x6d1cf0 / 0x6d1d10; constant 0xc30890 = 100 |
| Extrude X / Y | R+0x48 / R+0x4c | 0x6d1d30 / 0x6d1d70; clamped ≥ 0, **not** ×100 (raw layout px) |
| Background Color | R+0x88 | 0x6d1c80; read every draw, no rebuild |
| Background Alpha Multiply | R+0x3c | 0x6d1cd0; read every draw, no rebuild |

**Extents**, accumulated during placement in 0x6d1ff0 [EXE 0x6d221e–0x6d2432]:
- The box starts at (0,0,0,0), so it always contains the anchor.
- Per line: `maxY = max(maxY, y)`, then `y −= line.h`, then `minY = min(minY, y)`.
- Per element: `minX = min(minX, x_start)`, `maxX = max(maxX, x_end)`. These are advance-based layout boxes, not ink.
- Empty text gives the box (0,0,0,0) [0x6d2131].

**Box mesh 0x9be8e0** (M = R+0xc0; M+0x10 is a snapshot of the R+0xa0 flags). Only when the background bit is set [EXE 0x9be950–0x9be9e6]:
- If `MinW > maxX − minX`:
  - Left: `maxX = MinW`;
  - Centered: `minX = −MinW/2`, `maxX = +MinW/2` (centred on the anchor);
  - Right or None: `minX = maxX − MinW`.
- If `MinH > maxY − minY`:
  - Top: `minY = maxY − MinH`;
  - Bottom: `maxY = MinH`;
  - Middle or None: grow both sides by `(MinH − h)/2`.
- **Vertices: 12 float2 positions** (e = ExtrudeX, f = ExtrudeY) [EXE 0x9bea41–0x9beb5d]:
  - v0 (minX−e, maxY), v1 (minX−e, minY)
  - v2 (minX, maxY+f), v3 (minX, maxY), v4 (minX, minY), v5 (minX, minY−f)
  - v6 (maxX, maxY+f), v7 (maxX, maxY), v8 (maxX, minY), v9 (maxX, minY−f)
  - v10 (maxX+e, maxY), v11 (maxX+e, minY)
- **Indices:** the shared IB [0xdd53e0], built at 0x4755cb–0x475660 [EXE]:
  `0,1,3, 3,1,4, 2,3,6, 6,3,7, 7,3,4, 7,4,8, 8,4,5, 8,5,9, 7,8,10, 10,8,11, 2,0,3, 4,1,5, 6,7,10, 11,8,9`
  - That is 14 triangles: a rectangle extruded by (e,f) with **45°-style chamfered corners**, an octagon.
  - Draw range: vertices 0..11, 14 primitives [0x9bf001–0x9bf010].
- The cull box stored is `(minX−e, minY−f, maxX+e, maxY+f)` → R+0xc4..0xd0.

**Draw**, 0x9bec60 [EXE 0x9bee53–0x9bf015]:
- Pass 5 (Main_Alpha). Effect 3 `SceneSimple` (table 0xdec378 + 3·0x5c = 0xdec48c).
- The world matrix is the same T·R·S as the glyphs (P+0x14 / +0x20 / +0x30). So the box is in layout px **before** scaling by `Text Scale · NonProp` (and /PPWU for WorldXYZ).
- Render state is the Text2 block (blend SrcAlpha/InvSrcAlpha, no z-write, RGB writes, z-test only for WorldXYZ + Depth Test).
- `BufferSimple` = `(bg.r, bg.g, bg.b, bg.a · BackgroundAlphaMultiply)` [0x9bee79–0x9beea9].
  - Text Alpha Multiply does **not** affect the box.
  - There is no gamma conversion ([0xd89591] = 0).
- Shader (program 24162, `e3_alpha.txt`): `rgb = max(c.rgb · sExposure, 0)`, `a = c.a`. No texture.
- **Order:** the box item is tagged `0x67aae0(2, TextRenderLayer, 0)`. Glyph batches are tagged from counter 1 when a box exists (`[ebp−0x94]` = 1 at 0x9befd8; incremented at 0x9bf5d9). So the order is box → shadows → glyphs.
- **Gating** [0x6d444a–0x6d44ef]:
  - text alpha < 1e-6 still draws when the background is on;
  - empty text draws the box only if MinW ≥ 1e-6 or MinH ≥ 1e-6.

**Data** [LOCAL slice props]

*ui_overlay fade*
- Props: `ui_overlay_text`, Min 10×6, Text Scale 2, Background black, inherited Centered / Middle, Extrude 2.
- The `ui_overlay` agent has no Text String override in the scene, so the box is the empty-text case [LOCAL].
- Box: ±502 × ±302 px → ×2 → ±1004 × ±604 reference px. That covers 1920×1080.
- `ui_overlay_fadeIn.chore` animates `Text Background Color` alpha 1 → 0 over 1 s; fadeOut does the reverse.
- `ui_overlay_textPaused` uses background (0,0,0,0.5).

*Subtitle*
- Props: `ui_subtitle_text`, pexico_small (height 30), Leading 0.9, Bottom / Centered, Extrude 5, black, BgAlphaMult 0.5, Max Lines 2.
- Line h = 27. Because of the double-leading quirk, pageH = 0.9·Σh. The block therefore spans y ∈ [−0.1·Σh, 0.9·Σh]:

| Lines | Box y range (reference px) |
|---|---|
| 1 | [−7.7, 29.3] |
| 2 | [−10.4, 53.6] |

- x range: [−w/2−5, w/2+5]. Chamfer 5 px.

*Other users:* ui_dialogBox_background, ui_dialogBox_button (grey 0.75, Min W/H).

**Port note:**
- Add a `TextBackground` mesh to the Text2 node using exactly these 12 vertices and 14 triangles, in layout px under the same node transform as the glyphs.
- Material: unlit constant colour × exposure, alpha blend, depthWrite false, depthTest per the glyph rule.
- Give it the lowest sub-order inside the text's renderOrder slot, below shadows and glyphs.
- Rebuild only when the geometry keys or layout change. Colour and alpha mult are uniforms, so the fade chore needs no rebuild.

---

### (b) Depth and colour clears between scenes

- **Scene Clear flags.** `Scene Clear "%s"` in 0x4820e0 only clears between *views inside one scene record*, for view index ≥ 1.
  - Its flags (+0x29 colour, +0x2a depth, +0x2b stencil) are constants set by each pass function, not by scene or camera keys.
  - Example: the GBuffer pass writes `0x01010100` at desc+0x28, which sets all three [EXE 0x48232b].
- **Full-path condition.** In the scene loop the full path (GBuffer, Main_*, post, then 0x482810) runs only when `[0xd8ef36] && scene.AfterEffectsEnabled (+0x168, setter 0x493840) && recordIndex == 0` [EXE 0x4854e1–0x485502; the index is [ebp−0x25c], looped at 0x4860b9].
- **Simple path for every other record** [EXE 0x485e05–0x48606e]. Two branches:
  - **A** (a frame composite is still pending, [ebp−0x26d]): builds pass lists 3–6 (Main_Shadows, Main_NoShadows, Main_Alpha, Main_AfterPostEffects) on colour RT 0 and depth RT 3. The first list carries clear flags desc+0x64 = 0 (colour), +0x65 = 1 (depth), +0x66 = 1 (stencil) [0x485f24–0x485f35].
  - **B** (usual after the 3D scene): `0x65a6e0(desc)` builds the same four lists. The first carries depth = 1.0, stencil = 0, and clear flags `colour = [ebp−0x255]` (true only if nothing has been drawn yet this frame), `depth = 1`, `stencil = 1` [0x485feb–0x486062, 0x65a824–0x65a84d].
- **Answer:** every UI scene starts with a **cleared depth (1.0) and stencil (0)**. It depth-tests only against its own meshes. Colour is kept, so it composites over the frame.
- **Also:** UI scenes, and any 3D scene that is not first, get no GBuffer, glow or post passes.

**Port note:**
- One `Scene.render` per UI scene with its own depth buffer is exact.
- Disable glow, outline and post for every host except the first.
- Draw order between scenes stays layer → priority → activation.

---

### (c) Render Layer and Render Depth Write Alpha

**Key names.**
- Symbol 0xdd64b0 is initialised from the string 0xc30074 "Render Layer" [EXE 0xc07260].
- Both callback objects carry setter 0x6bc170 (`RO+0x20 = v`) with this = mesh+0x10:
  - 0x6a9bb7: thunk vtable 0xc4b4c4;
  - 0x6a9bf9: thunk vtable 0xc4b4f4 (the other allocator / this-adjust branch).
- Both feed the single `0x428960(sym 0xdd64b0)` registration at 0x6a9c11 [EXE].
- Same pattern for Depth Write Alpha: sym 0xdd64c8 ← "Render Depth Write Alpha" (0xc300ac), setter 0x69bbf0 → mesh+0x33e.

**Mesh fields** [EXE]:

| Field | Key | Setter |
|---|---|---|
| +0x33c | Depth Test | — |
| +0x33d | Depth Write | — |
| +0x33f | 3D Alpha | 0x69bc00 |
| +0x340 | Depth Test Function | — |
| +0x344 | Color Write | 0x69bc10 |
| +0x345 | Cull | — |
| +0x346 | Force As Alpha | 0x69b2b0 |
| +0x378 | Sorted Alpha Ref | — |
| +0x454 | After Post-Effects | 0x69ba20 |
| +0x468 | Constant Alpha | — |
| +0x46c | Constant Alpha Multiply | — |
| +0x470 | `set` = Constant Alpha ≥ 0 (the default −1 → unset) | 0x69be90 |

**Consumer: mesh draw builder 0x6a1ba0** [EXE]
```
a        = ConstAlpha · ConstAlphaMult
effDWA   = (set && 3DAlpha && DepthWrite && (a==0 || a==1)) ? 1
           : ForceAsAlpha ? DepthWrite : DepthWriteAlpha          // 0x6a1d1c–0x6a1d6a (same as getter 0x69be00)
blend    = 0x4f6360(matBlend, translucent)                         // 0 + translucent → 1 (SrcAlpha/InvSrcAlpha)
alphaPath= blend∉{0,3} || set || ForceAsAlpha                      // 0x6a2005–0x6a2031
ZWRITE   = alphaPath ? effDWA : DepthWrite                         // 0x6a3596–0x6a35f4 → field 2 at 0x6a3c50
ZENABLE  = DepthTest (0x6a3223);  ZFUNC = mZTestType−1 (default 4 → 3 LESSEQUAL, 0x6a3243)
COLORWRITE = 0 if !ColorWrite (0x6a3c99); item emitted only if ZWRITE || ColorWrite (0x6a3b8e–0x6a3bb1)
pass     = AfterPost ? 6 : shadowVariant ? 3 : 4 + alphaPath       // 0x6a364c–0x6a367f (5 = Main_Alpha)
```
- Alpha ref (field 8) is set only for blend modes 2–4 and 10–14 [jump table 0x6a40d8 / 0x6a40e0]. Mode 1 has none, so alpha-0 pixels still write depth. That there is also no alpha-test shader variant is [INFERRED].

**ui_mask** [LOCAL]: mAlphaMode 1, `set`, a = 0, 3D Alpha false, Depth Write Alpha true.
- Result: Main_Alpha, alpha blend, invisible colour, **depth write on**, LESSEQUAL test.
- The timer bar (mAlphaMode 1, Layer 2) draws later in the same pass and fails where the mask (nearer, at z 0.07) has written.
- The ui_dialog scene overrides the masks to Layer 0, between timerBackground −3 and the bar 2.

**Sort keys** (64-bit) [EXE]:

| Draws | Builder | Key, high → low |
|---|---|---|
| Alpha | 0x67a990 | kind(16) · (layer+0x8000)(16) · n(12) · sub(10) · 24 zero bits |
| Opaque | 0x67a880 | kind · layer · state ids |
| Text2 | 0x67aa60 | kind 2 · layer · n = 0xfff · counter |

- In the alpha key, `n = (1 − clamp(d,0,200)·0.005)·4095`, so far draws sort first.
- Mesh alpha items are also kind 2. Within a layer, Text2 therefore draws after every alpha mesh of that layer.
- The ascending sort direction is [INFERRED]. The ui_dialog layer data and the mask's function confirm it.

**Port note:**
- `Node.renderOrder = f(pass, layer, n, sub)`. Keep opaque < Main_Alpha < AfterPost; inside Main_Alpha use layer, then quantised view depth far → near, then text last.
- Translucent material with `depthWrite = effDWA`, `depthTest = DepthTest`, LESSEQUAL; colour mask off when Color Write is false.
- ui_mask: blend + alpha 0 (or colour writes off) + depth write.

---

### (d) PC mouse cursor

The cursor is **an engine overlay, not a scene agent.**
- `GameWindow_PlayMode` vtable 0xc6494c, slot 3 = 0x9f1ad0 → **0x472bf0** [EXE; RTTI 0xdc2a74]. The caller of slot 3 was not traced.
- Per cursor (array 0xdd4cd4):
  - device position (0x566f60), clamped to [0, W] × [0, H], where W, H = [0xdd3d60] / [0xdd3d64];
  - texture = cursor+0x18, or cursor 0's texture as fallback;
  - Size +0x58, Offset X +0x6c, Offset Y +0x70, Color +0x5c.
- **Quad:** top-left `(mx + OffX, my − OffY)`, size `Size × Size` window pixels, y down.
  - Ortho camera `0x6725c0(0, W, H, 0, 0, 1)`; world = T(pos)·S(size) [0x472f21–0x473091, 0x4716d0, 0x471b80–0x471d0f].
  - Device pixels: the quad does not scale with resolution or the 16:9 letterbox.
- **State:** blend mode 1, no z-test, no z-write, cull off [0x472c52–0x472c86]. Sprite object default pass 6, Main_AfterPostEffects [0x470fea]. Tinted by Cursor Color.

**Data** [LOCAL]:
- `cursor.prop` (also created by `Cursor.lua`): Offset X −16, Offset Y +16, Size 32 → a 32×32 quad centred on the mouse (hotspot = texture centre).
- `cursor_default.prop` → `ui_cursor_default.d3dtx` (64×64 centred crosshair; in the slice as `textures/ui_cursor_default.png`).
- `cursor_highlight.prop` → `ui_cursor_highlight.d3dtx`.
- Key 51c25e409538692a = "Cursor Texture" (CRC64 matches; string at 0xc403dc).
- Lua:
  - `Cursor_Highlight(b)` → `CursorSet("cursor_highlight" | "cursor_default")`; Button.lua:489 / 492 call it on hover.
  - `CursorHide` refcounts through a ReferenceMap per scene or input map.

**Port note:** draw last in Flutter, after all scenes:
```
rect(mx − 16, my − 16, 32, 32)
```
- Device pixels × DPR, using the slice PNG with filtering.
- Swap the texture on `CursorSet`; honour `CursorHide` refs and Cursor Color.

---

**Open:**
- The vtable-slot-3 caller and its frame position. It is [INFERRED] to come after the scene loop.
- The render-list sort direction (ascending is inferred from data).
- Opaque UI meshes in the simple path. Only the alpha path was verified, and every traced UI glb is mAlphaMode 1.
