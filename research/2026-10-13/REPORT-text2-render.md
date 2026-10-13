# REPORT — Text2: how a world-space text agent is laid out and drawn (S1 GameApp.exe)

Scope: `RenderObject_Text2` (module_text2.prop) from the resolved string to pixels — markup, word wrap, lines, alignment, units, the agent-frame transform, glyph quads, the drop shadow, the draw pass, shaders and state, and what gates drawing. Worked through for the treehouse signpost `obj_signPostGabrielForestStageA`. String resolution (which text is shown) is in `REPORT-text2.md`; this report starts from its result.

Tags: `[EXE 0x…]` = read in S1 GOG GameApp.exe (PROVEN unless marked); `[LOCAL]` = game data, slice JSON or an earlier report; `[INFERRED]` = deduced, not read.
Raw dumps and scratch scripts (off-repo): `/Volumes/external/mcsm-data/research/2026-10-13/text2-render/` — `keys.txt` (key → callback), `cb.txt` (all style callbacks), `vt.txt`/`xform_a.txt` (vtable, draw 0x6d4430, transform 0x6d3c80), `layout_a.txt`, `f_*.txt` (layout, wrap, lines, pages, markup), `tok.txt`/`tagh.txt`/`color.txt` (markup tokens and tags), `elem.txt`/`ctorC.txt`/`geom.txt`/`quad.txt`/`vfill.txt`/`fill2.txt` (elements and vertex generation), `m_*.txt`/`draw2.txt` (mesh build and draw), `apply.txt` (D3D state apply), `shaders_named.txt` (programs 24222/41358/41310), `sign_layout.py` (the worked example), `probe/`, `scan/` (footage frames).

## Headlines

1. **Units are layout pixels.** Every glyph metric (`mXAdvance`, `mWidth`, `mHeight`, offsets, font `mHeight`/`mBase`) is used as-is in pixels, times `^glyphScale^`/Text Glyph Scale. For orientation 2 the whole text mesh is scaled by `Text Scale · Scale Non-Proportional / Pixels Per World Unit` into the agent frame. **Text Width is stored ×100** and then compared with pixel widths: wrap width = `100·TextWidth` px; `0` (or less) = no wrapping. `mFontScale`, `mWiiScale` and `mChannel` are never read on this path.
2. **Orientation enum: 0 Screen, 1 WorldZ, 2 WorldXYZ.** 2 = a planar mesh in the agent's own frame: text right = local +X, up = local +Y, plane z = 0, readable from local +Z (right-handed; not mirrored). It is placed at `agentPos + agentRot·(TextOffset + selectableAdjust)`, unscaled metres. The agent's rotation (0,1,0,0) turns it to face world −Z.
3. **Vertical alignment also snaps to the agent's Selectable box.** With any vertical alignment, the anchor y moves by the `Extents Min/Max` box: Middle → box centre, Top → box top, Bottom → box bottom. For the sign: `0.308 + 0.5417 = 0.8497`, the centre of the 0.583–1.083 board.
4. **Layout:** greedy word wrap with break opportunities at whitespace (plus CJK rules); line height = `font.mHeight · glyphScale · Leading`; Left/Centred/Right = line x0 of `0 / −w/2 / −w`; Top/Middle/Bottom = block y0 of `0 / H/2 / H` (y-up, lines go down). Centred and Right trim trailing whitespace; any alignment trims leading whitespace at a line start.
5. **Glyph quad** (px, y-up, cell bottom y): `x0 = x + mXOffset·gs`, `x1 = x0 + mWidth·gs`, `top = y + font.mHeight·gs − mYOffset·gs`, `bottom = top − mHeight·gs`. Skew moves the top edge +skew·gs and the bottom edge −skew·gs. UVs are the glyph rect + half a texel. Pen advance = `mXAdvance · gs · Kerning` (Kerning is a plain multiplier).
6. **Shadow** = a second copy of every glyph at `(+ShadowHeight, −ShadowHeight)` px (right and down; not × glyphScale), tinted Shadow Color using only the texture alpha. All shadows are drawn first, then all glyphs, in the same pass. `ShadowHeight < 0.1` → none.
7. **Draw:** pass 5 `Main_Alpha`, alpha blend (SrcAlpha, InvSrcAlpha), colour write RGB only, no z-write. Z-test (LESSEQUAL) and a −5e-7 depth bias only when `Depth Test` **and** orientation 2. Cull none when Double Sided. Effect 4 `SceneSimple_Texture` + VERTEX_COLOR for glyphs; effect 46 `SceneSimple_Texture_AlphaOnly` for shadows. Unlit, **no fog**, × `sExposure`. Vertex colour = style colour (Text Color, or a `^color^` tag) as U8N RGBA; Alpha Multiply goes in a constant. Point sampling for the noFilter font (sampler word 0x11).
8. **Markup** is `^tag:value^` (set), `^tag^` (reset one), `^^` (reset all), `\x` (escape), `<image:yoffset>`. The sign's string uses `^glyphScale:0.7^`, `^glyphScale:1^` and `^color:red^`.

## 1. Keys and state

The key binding starts at 0x6d2ca0 [LOCAL REPORT-text2]. Callbacks [EXE regs at 0x6d2d4a–0x6d3c14; bodies `cb.txt`]: R = RenderObject_Text2, T = layout object at R+0xbc. A ✱ setter marks the layout dirty (T+0x74 = 0) and the mesh dirty (R+0xb8 = 1) on change; a † setter marks the mesh dirty only.

| Key | Callback | Stored | Notes |
|---|---|---|---|
| Runtime: Visible | 0x69adb0 | R+0x2c bit 0x10000 (0x6bc150) | render-object visible flag |
| Text Font | 0x6d25e0 | T+0x10 Handle<Font> (0x6d4b10) | † if changed |
| Text Kerning | 0x6d1710 | T+0x14 ✱ | |
| Text Leading | 0x6d1740 | R+0x34 †, T+0x0 ✱ | |
| Text Skew | 0x6d1790 | T+0x18 ✱ | |
| Text Width | 0x6d17c0 | **T+0x4 = v × 100** ✱ | constant 0xc30890 = 100.0 |
| Text Max Lines To Display | 0x6d1800 | T+0x8 ✱ | |
| Text Color | 0x6d1830 | R+0x78 and T+0x1c ✱ | |
| Text Image Color | 0x6d18c0 | T+0x2c ✱ | |
| Text Shadow Color | 0x6d1930 | T+0x3c ✱ | |
| Text Shadow Height | 0x6d19a0 | T+0x4c ✱; `< 0.1` → stored 0 and R+0xa0 bit 0x40 cleared | |
| Text Alignment Horizontal | 0x6d1a60 | R+0xa0 bits 0x7 (1→0x1, 2→0x2, 3→0x4, else none); T+0xc = 0/1/2/3 for 1/2/3/else ✱ | |
| Text Alignment Vertical | 0x6d1b60 | R+0xa0 bits 0x38 (1→0x8, 2→0x10, 3→0x20, else none) † | |
| Text Orientation | 0x6d1c00 | R+0xa0 bits 0x1c00 (1→0x800, 2→0x1000, else 0x400) | no dirty flag |
| Text Scale | 0x6d1c40 | R+0x68 | |
| Text Glyph Scale | 0x6d1a00 | T+0x50 ✱ | |
| Text Image Scale | 0x6d1a30 | T+0x54 ✱ | |
| Text Scale Non-Proportional | 0x6d1c60 | R+0x6c..0x74 | |
| Text Background / Color / Alpha Multiply | 0x6d1ed0 / 0x6d1c80 / 0x6d1cd0 | R+0xa0 bit 0x80 / R+0x88 / R+0x3c | |
| Text Min Width / Min Height | 0x6d1cf0 / 0x6d1d10 | R+0x40 / R+0x44 = v × 100 † | background only |
| Text Extrude X / Y | 0x6d1d30 / 0x6d1d70 | R+0x48 / R+0x4c, clamped ≥ 0 † | background only |
| Text Offset | 0x6d15d0 | R+0x50..0x58 | |
| Text Confine | 0x6d4c70 | R+0xa0 bit 0x200 | screen orientations |
| Text Reference Screen Size | 0x6bc510 | R+0x98/0x9c | screen orientations |
| Text Playback Speed | 0x6d15f0 | R+0x60 | |
| Text Percent To Display | 0x6d1610 | R+0x5c | |
| Text Render Layer | 0x6bc170 | R+0x20 | sort layer of the draw |
| Text Distance Field Smoothness | 0x6d1db0 | R+0x64 | SceneText only |
| Text Alpha Multiply | 0x6d1cb0 | R+0x38 | |
| Text Pixels Per World Unit | 0x6d1dd0 | R+0xa4 | ctor default 100 [EXE 0x6d28f6] |
| Text Depth Test / Double Sided | 0x6d1630 / 0x6d1640 | R+0xa8 / R+0xa9 | |

**Enums** [EXE]:
- Horizontal 0 None, 1 Left Justified, 2 Centered, 3 Right Justified (0x53ab2e–0x53ab93).
- Vertical 0 None, 1 Top, 2 Middle, 3 Bottom (0x53acfe–0x53ad63).
- Orientation 0 Screen, 1 WorldZ, 2 WorldXYZ (0x5cb8ae–0x5cb8f5). That this table is EnumTextOrientationType is INFERRED: it is the only enum with these names, and module default 0 suits UI text.

## 2. Units, transform and orientation (Q1, Q3)

### 2.1 Pixel space

The layout and the vertex buffer use one 2D space: "layout pixels", x right, **y up**, z = 0. Every size comes from the font in pixels:
- line cell height = `font.mHeight · gs` (font +0x40) [EXE 0xa05b6b];
- descent = `(font.mHeight − font.mBase) · gs` (font +0x44 = mBase) [EXE 0xa05590];
- advance = `mXAdvance · gs · kerning` [EXE 0xa05b15–0xa05b2f, 0x9f8e4f, 0xa057d2];
- quad = `mWidth/mHeight/mXOffset/mYOffset · gs` [EXE 0xa08af0–0xa08c76].

`gs` is the style glyph scale: Text Glyph Scale, or `^glyphScale^`. The Font member offsets come from its meta registration [EXE 0x47c879–0x47cadc]: +0x3c mbUnicode, +0x40 mHeight, +0x44 mBase, +0x48 mWiiScale, +0x4c mFontScale, +0x50 mIsDistanceField, +0x54 mGlyphInfo, +0x68 mTexturePages.

**mFontScale, mWiiScale and GlyphInfo.mChannel** (glyph +4) are not read anywhere on the traced path (layout, element, quad, vertex fill, draw) [EXE].

**A missing glyph** (no map entry, or `rect.right − rect.left == 0`) is replaced by glyph 0, the box [EXE 0x6754b0–0x675523]. A glyph with `mWidth ≤ 0` emits nothing and **does not advance** [EXE 0xa05708–0xa05712]. Space and tab advance but emit no quad [EXE 0xa05718–0xa05727].

### 2.2 Text Width

`T+0x4 = TextWidth × 100` [EXE 0x6d17ce]. The wrap test compares it directly with pixel line widths [EXE 0x9bae0c–0x9bae17]. So **Text Width is in hundreds of layout pixels**, or "world units at the default 100 PPWU and Text Scale 1". Wrapping is on only when `T+0x4 > 0` [EXE 0x9bc2bc–0x9bc2d1]; 0 means a line breaks only at `\n`.

For the sign, 6.0 → 600 px → 1.2 m at PPWU 500. Its lines (414.4 and 296 px) never wrap.

### 2.3 Orientation 2 (WorldXYZ) — the sign's case [EXE 0x6d3c80]

The transform is computed every draw:

```
off   = TextOffset                                      // R+0x50, agent-local metres
sel   = the agent's Selectable object, if any           // ObjOwner list [[R+0x30]+0x50]+8, type 0x6d5800 (".?AVSelectable"), unnamed
if sel and (flags & 0x38):                              // any vertical alignment
    off.y += (sel.min.y + sel.max.y)/2                  // Selectable +0x14/+0x20 = "Extents Min/Max".y (setters 0x81a520/0x81a540)
    if Top    (0x08): off.y += (sel.max.y − sel.min.y)/2
    if Bottom (0x20): off.y −= (sel.max.y − sel.min.y)/2
node  = agent world transform {quat Q, pos P}           // 0x4ebdf0: no scale
pos   = P + rotate(Q, off)                              // 0x675a00 = v + 2w(q×v) + 2q×(q×v)
scale = ScaleNonProp · TextScale                        // R+0x6c..0x74 × R+0x68
if WorldXYZ (0x1000): scale *= 1/PPWU                   // 0x6d3e07–0x6d3e2c
frustum test: box (minX,minY,0)–(maxX,maxY,0) of the laid-out text (R+0xc4..0xd0) × scale, at (Q,pos)   // 0x5f7260; fail → not drawn
draw with world = T(pos)·R(Q)·S(scale)                  // 0x674320 at draw time (0x9bf709)
```
[EXE 0x6d3ca2–0x6d3db8, 0x6d3d08–0x6d3d6e, 0x6d3dc2–0x6d3ec5, 0x6d3ed2–0x6d3f1a]

Consequences:
- **Text Offset** is in agent-local **metres**. It is rotated by the agent's world rotation and is **not** scaled by Text Scale or PPWU, nor by any agent scale (the node has none).
- **The mesh basis is the agent's local frame.** Text +x (reading direction) = local +X, text +y = local +Y, plane z = 0, plus the offset. Telltale's world frame is right-handed, +Y up [LOCAL docs/formats/visual.md], so the text reads correctly from the local **+Z** side and is mirrored from −Z. Double Sided draws both sides.
- **The sign:** rotation (0,1,0,0) = 180° about Y, so local +X → world −X and local +Z → world −Z. The text sits 0.07 in front of the board's local +Z face (board z ±0.0625), faces world −Z, and reads correctly from the world −Z side. Centre (local (0, 0.8497, 0.07)) = world (−3.5, 0.8497, 0.43) for the agent at (−3.5, 0, 0.5) [LOCAL scene props].
- **The Selectable comes from module_selectable.prop**, a parent of obj_signPostA.prop. Its `Extents Min/Max` are (−0.5,0,−0.0625)–(0.5,1.0833,0.0625) [LOCAL]. That the Selectable object exists even with `Game Selectable` = false is INFERRED. The data supports it: the result is the board centre (board y 0.583–1.083 [LOCAL glb], centre 0.833).

### 2.4 Orientations 0 and 1 (not used by the sign) [EXE 0x6d3f1d–0x6d4416]

- The anchor (`pos` above) is projected to the screen (0x5f87a0) and flipped `y ← 1 − y`.
- **Confine** (bit 0x200) clamps the anchor into [0.025, 0.975] of the screen, with the text extent taken into account per alignment.
- An orthographic camera spans `refW' × refH`, where `refW' = refW · (screenAspect / (refW/refH))` (Reference Screen Size, default 800×600). The text is drawn there at `(refW'·sx, refH·sy)` with scale `ScaleNonProp · TextScale`, in reference-screen pixels.
- **Screen (0)**: near/far 0/100, no depth (a 2D overlay).
- **WorldZ (1)**: uses the scene camera's near/far (camera +0x174/+0x178) and puts z at the anchor's projected depth (screen-facing, but at world depth) [INFERRED from the matrix tweak at 0x6d41bb and the z computation at 0x6d4226–0x6d4364].
- Z-test is never enabled for 0/1 (§5.2).

## 3. Layout (Q2) — 0x9bc0e0, run when T+0x74 = 0

### 3.1 Style and markup

**Style record S** (0x4c bytes; cur and default copies):

| Offset | Field | From |
|---|---|---|
| +0 | font | T+0x10 |
| +4 | colour | T+0x1c |
| +0x14 | image colour | T+0x2c |
| +0x24 | shadow colour | T+0x3c |
| +0x34 | kerning | T+0x14 |
| +0x38 | leading | T+0x0 |
| +0x3c | skew | T+0x18 |
| +0x40 | shadow height | T+0x4c |
| +0x44 | glyph scale | T+0x50 |
| +0x48 | image scale | T+0x54 |

[EXE 0x9bc18e–0x9bc23b]

**Markup pass** 0x9f9520 (tokenizer 0x9f92d0) works on UTF-8 code points:
- `\` escapes the next code point.
- `^` opens a **style tag** up to the next `^` (0x9f9820); an unterminated tag is dropped.
  - `^name:value^` sets a field (0x9f96a0 splits at `:`).
  - `^name^` resets that field to the default style.
  - `^^` resets the whole style [EXE 0x9f8b10].
- `<` opens an **image** token, `<texture:number>` (0x9f9ad0). The number is a vertical pixel offset added to the image's y [EXE 0xa05476]. It draws one quad (element vtable 0xc64c74, descent −1, so it is excluded from line metrics).
- Everything else becomes text runs (0x9fa290 → element ctor 0x9f9d60), each carrying a copy of the current style.

**Tag names** [EXE 0xa06480–0xa0684c; handlers vtables 0xc64d08–0xc64d68]: `font`, `kerning` (+0x34), `skew` (+0x3c), `color` (+0x4), `imageColor` (+0x14), `shadowColor` (+0x24), `shadowHeight` (+0x40), `glyphScale` (+0x44, parse 0xa06150), `imageScale` (+0x48). Numbers are parsed with the CRT atof (0xb52714).

**Colours** (0xa06920) are one of:
- `#rrggbb` (`%2x%2x%2x` / 255, alpha 1);
- a name from the table built at 0xa077a0: black, white, red, green, blue, cyan, magenta, yellow, dark-red, dark-green, dark-blue, dark-cyan, dark-magenta, dark-yellow, gray. `red` = (1,0,0,1) [EXE 0xd893f4];
- empty → white.

A `^color^` **replaces** Text Color, alpha included.

### 3.2 Words and wrapping (0x9bad50, word scanner 0x9baa40)

- **Break opportunities:** between any two code points where either one is space, tab, LF or CR. Otherwise the CJK/kinsoku rules of 0x9ba160 apply; two Latin characters never break.
- **Units:**
  - newline = LF or CR (0x9f8da0);
  - whitespace = space or tab (0x9f8dc0);
  - unit width = `mXAdvance·gs·kerning` (0x9f8e10).
- **Words:** a word is a maximal unbreakable run, and may span style runs. Each word becomes one element (vtable 0xc64cd4) whose width is the sum of its advances and whose height is `mHeight·gs` [EXE 0xa05a70].
- **Placement:** for each word (width ww), with line width lw and wrap width W:
  - **newline** → the newline element (vtable 0xc64ca4, height `mHeight·gs` of its style) is appended to the **current** line, and the line ends [EXE 0x9badd1–0x9badf8].
  - **wrapping on and `lw + ww ≥ W`** (note ≥) [EXE 0x9bae0c–0x9bae17]:
    - if `ww < W`, end the line and start the word on a new line;
    - else split the word by characters, filling lines while the sum stays below W [EXE 0x9bae56–0x9baf18].
  - **otherwise** append the word and add `ww` to lw.
- **Leading whitespace** at a line start (lw ≤ 0) is skipped when Horizontal ≠ None (T+0xc ∈ {0,1,2}) [EXE 0x9bc281–0x9bc296, 0x9baadb–0x9baae8, 0x9baf1d–0x9baf3c].

### 3.3 Line metrics (0x9bb020)

`trim` = Horizontal is Centered or Right [EXE 0x9bc2eb–0x9bc2ff].

```
width = Σ element advances; if trim: width −= trailing whitespace of the last element (removed from it)   // 0x9bb18f–0x9bb1b8, 0xa054b0
D     = smallest trunc(descent) among elements with descent ≥ 0   // std::sort by (int)descent ascending, take [0]; 0x9ba710, 0x9bbcb1
above = max over elements of  height − max(desc − D, 0)
below = min over elements of  −max(desc − D, 0)                   // ≤ 0
line.h = (above − below) · leading       // only because byte [0xd89594] == 0 (never written)  0x9bbde7–0x9bbdff
line.base = |below|   (+8)
line.D    = D          (+0xc)
line.quads = Σ element quad slots (one per code point)            (+0x20)
```
[EXE 0x9bbd07–0x9bbe1a]

With one style per line this is simply `h = mHeight·gs·leading` and base = 0. Mixed glyph scales in one line align their descents: an element with a larger descent is lowered by `desc − D`.

### 3.4 Pages, Max Lines (0x9bbe40)

- A page holds up to `Max Lines` lines (≤ 0 = all).
- **Page height = Σ line.h · leading.** Leading is applied a second time here [EXE 0x9bbedf–0x9bbef1] — a quirk; with Leading = 1 it is invisible.
- T+0x94 is a table of cumulative quad counts per page; T+0x98 is the total [EXE 0x9bc3c0–0x9bc612].

### 3.5 Placement (0x6d1ff0)

```
y = Middle ? pageH·0.5 : Bottom ? pageH : 0                       // 0x6d21cc–0x6d2205  (flags 0x10 / 0x20; Top and None → 0)
for line in page:
    y -= line.h
    x  = Centered ? −0.5·line.width : Right ? −line.width : 0      // 0x6d2358–0x6d2388
    for element: element.emit(x, y + line.base, line.D, quadIndex, buffer); x += element.width   // 0x6d23b7–0x6d2432
```

So relative to the anchor:
- **Top**: the block hangs below it.
- **Middle**: the block is centred on it.
- **Bottom**: the block sits above it.
- **Left**: the text starts at it. **Centered**: the text is centred on it. **Right**: the text ends at it.
- **Horizontal None** behaves like Left for placement, but turns off whitespace trimming.

## 4. Glyph quads and the shadow (Q2, Q4)

`emit` for a word (0xa05630), per code point:

```
v = max(descent − line.D, 0)
g = glyph(cp)
if g.mWidth > 0:
    if cp not space/tab: quad(index, page = font.mTexturePages[g.mTexturePage], g, x, y − v, skew, colour, shadowH, shadowColour, gs)   // 0x9fa890
    x += g.mXAdvance · gs · kerning
index += 1                       // every code point owns a quad slot
```
[EXE 0xa0567d–0xa057f4]

`quad` [EXE 0x9fa890]:
- if `shadowH > 0`: shadow record (x + shadowH, y − shadowH, colour = shadowColour) into the **shadow** collector (+0x44), then
- the main record (x, y, colour) into the main collector.
- Records are grouped by font, then texture page; the distance-field flag picks the map [EXE 0xa096c0].
- The shadow offset is in raw layout pixels, **not × gs** (×TextScale/PPWU like the rest of the mesh in WorldXYZ).

**Vertex fill** per record [EXE 0xa08af0–0xa08d06]. H = font.mHeight, s = skew·gs, rect = g.mGlyph UV, N = page size (T3Texture +0x3c/+0x40, 512):

```
top    = y + H·gs − g.mYOffset·gs
bottom = top − g.mHeight·gs
xl     = x + g.mXOffset·gs
xr     = x + g.mWidth·gs + g.mXOffset·gs
v0 (top-left)     = (xl + s, top,    0)  uv (left + 0.5/N,  top + 0.5/N)
v1 (bottom-left)  = (xl − s, bottom, 0)  uv (left + 0.5/N,  bottom + 0.5/N)
v2 (bottom-right) = (xr − s, bottom, 0)  uv (right + 0.5/N, bottom + 0.5/N)
v3 (top-right)    = (xr + s, top,    0)  uv (right + 0.5/N, top + 0.5/N)
colour = bytes trunc(sat(c)·255) for R,G,B,A
```

- **Vertex format 0xb** [EXE 0x657570]: POSITION float3 @0, TEXCOORD float2 @0xc, COLOR U8N×4 @0x14, stride 0x18. Engine type 3 = D3DDECLTYPE_UBYTE4N [EXE 0x986113], so the colour arrives in **RGBA order** (no BGRA swizzle). This also answers the "vertex colour byte order" open item in visual.md for engine type 3.
- **Indices:** the shared quad index buffer [0xdd53e4] holds (4k, 4k+1, 4k+2, 4k+2, …) [EXE 0x4756d0]. The rest of the pattern, (4k+3, 4k), is INFERRED → triangles (v0,v1,v2), (v2,v3,v0).
- **Buffer order:** shadow vertices first, then main [EXE 0x9fa740]; within each, one contiguous batch per texture page.
- **Half-texel UV offset:** with point sampling this shifts the glyph image by half a texel up-left inside its quad. The last half column and half row sample the texel just outside the glyph rect (atlas padding).

## 5. Drawing (Q5)

### 5.1 Passes, effects, order [EXE 0x9bf320, 0x9bec60]

- **Pass:** `ctx.passes[5]` (0x658f60(5)) = **Main_Alpha** [EXE pass name at 0x4827d4]. That is the same pass as blended particles [LOCAL REPORT-particles].
- **Effects** (0x65fc20; names from the effect table at 0xdec378):

| Effect | Name | Used for | Features |
|---|---|---|---|
| 4 | `SceneSimple_Texture` | glyphs | 0x200000 = VERTEX_COLOR |
| 46 | `SceneSimple_Texture_AlphaOnly` | shadows | VERTEX_COLOR |
| 45 | `SceneText` | distance-field fonts | VERTEX_COLOR |

  The effect lookups are at 0x9bf38f, 0x9bf3ae and 0x9bf3cd; the selection is at 0x9bf5dc–0x9bf5f0.
- **Order:** with shadows there are 2 sub-passes: sub-pass 0 draws the shadow batches (+0x4c lists, page table +0x6c), sub-pass 1 the main batches (+0x3c, +0x5c) [EXE 0x9bf524–0x9bf557]. So all shadows of the object are drawn before all glyphs.
- **Draw items:** one per texture page. `DrawIndexed(TRIANGLELIST, firstVertex, 2·quads)` [EXE 0x9bf7a5–0x9bf7b6]. Each item is tagged (2, Text Render Layer, running counter) via 0x67aae0.
- **World matrix:** `T·R·S` from §2.3 (0x674320).
- **Per-object constants** (`BufferSimple`, param 0xb, 0x28 bytes) = `(1,1,1, AlphaMultiply)`, then zeros, then DF smoothness [EXE 0x9bf665–0x9bf6a7, 0x9bf769].
- **Texture:** the page texture at sampler slot 0xe [EXE 0x9bf781].
- **Text Color** reaches the GPU only through the vertex colours. The copy at P+0x3c is loaded but unused for glyphs [EXE 0x9bf427–0x9bf453].

### 5.2 Render state [EXE 0x6d47d9–0x6d484c]

Field numbering follows the render-state table [LOCAL sp3g REPORT-glow/pig-shadow].
- **Blend:** mode 1 (0x4f67a0 → 0x4f67c1): blend on, op ADD, SRCALPHA / INVSRCALPHA (tables 0xc62fb8 / 0xc62fcc).
- **ZFUNC** = 3 → LESSEQUAL.
- **CULL** = `!DoubleSided` → none for the sign.
- **ZWRITE** = 0.
- **COLORWRITE** = 7 (RGB): the G-buffer alpha (glow mask) is untouched.
- **ZENABLE = field 28 = (Orientation == WorldXYZ && Depth Test).**
  - Field 28 makes the apply code set **D3DRS_DEPTHBIAS = −5e-7** (constant 0xc63070) [EXE 0x987e7e–0x987efd].
  - With Depth Test false, or for orientations 0/1, there is no z-test.

### 5.3 Shaders (quality 0 programs; `shaders_named.txt`)

The VS (3916) is shared: `pos = ViewProj·World·v0`; `colour = BufferSimple.c9 · v2`; `uv = TexMatrix·v1`.

| Program | ps | Output |
|---|---|---|
| glyph, 24222 (effect 4, VERTEX_COLOR + VAR_ALPHA) | 3910 | `c = tex · colour`; `rgb = max(c.rgb · sExposure, 0)`; `a = c.a` |
| shadow, 41358 (effect 46) | 5606 | `rgb = max(colour.rgb · sExposure, 0)`; `a = tex.a · colour.a` (texture RGB ignored) |
| distance field, 41310 (effect 45) | 5604 | `a = smoothstep(0.5 − k, 0.5 + k, tex.r) · colour.a` with k = DF smoothness; rgb as the shadow's |

- **Not lit, not fogged.** Effects 4/45/46 have no VAR_FOG variant at all [LOCAL fxpack program list].
- The VAR_ALPHA variant is INFERRED from the blend mode. Without it ps 3907 writes alpha 1, which would draw opaque glyph boxes.
- **Sampling:** the noFilter font pages carry sampler word **0x11** (wrap U/V, unfiltered = point). The other mojang fonts carry 0x111 (filtered) [LOCAL font JSON; bit meaning LOCAL visual.md]. Pages are 512² ARGB4 (mSurfaceFormat 4) with one mip.
- **mChannel** (15 on every glyph) is ignored: alpha always comes from the texture's own alpha.
- **No gamma conversion** of the colours: [0xd89591] = 0.

## 6. Visibility (Q6)

1. **`Runtime: Visible`** → R+0x2c bit 0x10000 [EXE 0x69adb0 → 0x6bc150]. It starts from `Scene: Start Visibility` [LOCAL REPORT-api-engine]. **The sign starts hidden** (Start Visibility false); chore `env_forestTreehouse_cs_forestWalk_7` keys it [LOCAL slice]. That the render-object walker skips the draw on this flag is INFERRED, as for particles.
2. **The draw itself** (vtable slot 5, 0x6d4430) returns early if any of these holds:
   - R+0xaa == 0 (set to 1 in the ctor 0x6d2912 and never cleared);
   - `TextColor.a · AlphaMultiply < 1e-6` while Background is off;
   - the context lacks flag `[ctx+0x5c] & 0x20`;
   - `[0xe02d4c] == 0`;
   - the layout is empty while Background is off (or the background is below Min W/H);
   - the frustum test in 0x6d3c80 fails.
   [EXE 0x6d444a–0x6d44ef, 0x6d45a6–0x6d45ad]
3. **Re-layout and mesh rebuild** (0x6d1ff0) happen at draw time when R+0xb8 is dirty, when the page changed, or when R+0xac < [0xd892ac] [EXE 0x6d44f5–0x6d4527].
4. **Percent To Display:**
   - `p = PercentToDisplay < 1 ? sat(pct + 1e-6) : (linked line R+0xb0 with length > 0.75 ? sat(t/(len − 0.75)) : 1)` [EXE 0x6d1e20].
   - The page is the last one whose cumulative start fraction is ≤ p; without a linked line it is always page 0 [EXE 0x9bc830, 0x6d2760].
   - If p < 1, the quads drawn in the page = `min(n, trunc((p − a)/(b − a) · PlaybackSpeed · n))`, where a and b are the page's start and end fractions [EXE 0x6d45ef–0x6d46db].
   - Per batch, the first k glyphs of that page in index order are drawn [EXE 0x9bf582–0x9bf5a4].
5. **Max Lines** = 0 → one page with every line. With p = 1 everything is drawn.

## 7. The sign, worked through [LOCAL data + the formulas above; `sign_layout.py`]

> **Correction (2026-10-13):** these numbers use the Unifont_74 copy of `mojangBitmap_noFilter.font` (72 pages, every advance 37). The copy the game loads, which is the winning copy in resource-set order and the one in the slice, is "Mojang Bitmap_72": height 72, base 66, 2 pages, proportional advances (G 41, i 15, space 21). With it, line 1 is 385.7 px and line 2 is 308 px, and the first glyphs start at x −191.45 and −152 (`packages/mcsm_look/test/text_layout_data_test.dart`).

- **Text:** dlog node `signGabriel` → Start → Text, landb 367346035 in env_foresttreehouse_english.landb. The markup is `^glyphScale:0.7^` + 16 characters + LF + `^glyphScale:1^^color:red^` + 8 characters.
- **Style:**
  - colour: line 1 white (Text Color), line 2 red (1,0,0,1);
  - shadow (0,0,0,0.6), offset 7 px;
  - kerning 1, leading 1, skew 0;
  - font Unifont_74 (mHeight 74, mBase 65, every advance 37).
- **Lines** (y-up layout px):

| Line | gs | Width | h | Cell (y range) | x0 |
|---|---|---|---|---|---|
| 1 | 0.7 | 414.4 | 51.8 | [11.1, 62.9] | −207.2 |
| 2 | 1.0 | 296.0 | 74.0 | [−62.9, 11.1] | −148.0 |

  Page height 125.8; Middle → the block spans ±62.9 around the anchor.
- **Ink extent:** x −204.4 … 198.1 px, y −54.9 … 53.8 px. The first glyph of line 1 spans x [−204.4, −184.1], y [16.7, 50.3]; the first of line 2 spans x [−144, −115], y [−54.9, −6.9].
- **Metres** (× 1/500): ink x −0.409 … 0.396, y (agent-local) 0.740 … 0.957, on the plane z = 0.07. Cap height is 0.067 m on line 1 and 0.096 m on line 2. The shadow is offset (+0.014, −0.014) m in text right/down.
- **World:** centre (−3.5, 0.8497, 0.43). Text right = world −X, normal = world −Z. Visible from −Z, z-tested with bias, drawn in Main_Alpha after the opaque passes.

## 8. Port notes (Dart / flutter_scene)

- [ ] Text2 state per agent: the key map of §1 (Width ×100, Shadow < 0.1 → 0, alignment and orientation flags, PPWU default 100).
- [ ] Markup tokenizer (`\`, `^…^` set/reset/reset-all, `<img:dy>`), the tag table and the colour names/hex.
- [ ] Words: break at whitespace/LF/CR (CJK rules later); widths `adv·gs·kern`; greedy wrap with `≥ W`; character split for over-long words; leading-whitespace skip (align ≠ None); trailing trim (Centered/Right).
- [ ] Lines: h = (above − below)·leading, D = smallest int descent, base offsets; page height Σh·leading (the double-leading quirk); Max Lines pages.
- [ ] Placement: valign y0 ∈ {0, H/2, H}, halign x0 ∈ {0, −w/2, −w}, y-up, lines downward.
- [ ] Quads per §4, including skew, the half-texel UVs, glyph-0 fallback, and no advance when `mWidth ≤ 0`; shadow copies at (+sh, −sh), drawn first.
- [ ] WorldXYZ transform: Selectable-extents snap for any vertical alignment; offset rotated, unscaled; mesh scale `NP·TextScale/PPWU`; frustum cull by the text box.
- [ ] Material: unlit, unfogged, `rgb·sExposure`, alpha blend, depth test (+ tiny bias) only for WorldXYZ + Depth Test, no depth write, RGB writes only, cull none when Double Sided, nearest + wrap for sampler 0x11; shadow material = colour × tex.a only.
- [ ] Visibility: `Runtime: Visible`, alpha < 1e-6 skip, percent/page logic (only p = 1 is needed for the sign).
- [ ] Acceptance (once footage exists): the sign in cs_forestWalk_7 — two centred lines (white small over red large) on the board centre, a soft black drop shadow down-right, crisp point-sampled glyphs, not fogged.

## Open

- **Footage:** `ep101-gamezard-0-10m.mp4` ends inside the forest walk before the sign is shown (scan 540–600 s, `scan/sheet540.png`). There is no visual confirmation yet of size, colour, shadow or which side the text reads from.
- **The visibility walker:** the exact caller of vtable slot 5 and its test of R+0x2c bit 0x10000, `[ctx+0x5c] & 0x20` and `[0xe02d4c]` were not traced.
- **The Selectable:** whether it is instantiated when `Game Selectable` is false. The board-centre result says yes.
- **VAR_ALPHA:** how it is added to effects 4/46 (presumably from the blend mode via 0x660ba0); the bytecode of both variants is in `shaders_named.txt`.
- **Orientation 1 (WorldZ):** the depth semantics were read only at matrix level. The enum-name ↔ EnumTextOrientationType association is by elimination.
- **Background box** (Min W/H, Extrude, 0x9bf160/0x9be8e0) and **image markup** sizing (0xa05380) were not worked through; the sign uses neither.
- **Draw order:** the order of Text2 items against other Main_Alpha items (render layer / counter sort) is not traced.
