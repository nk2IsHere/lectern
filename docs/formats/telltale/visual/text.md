# Font and world Text2 (S1)

This file covers S1's `.font` files and how the exe's Text2 lays out, plays back and draws text, with world (WorldXYZ) text in detail.

## `.font` (`Font`) [LOCAL 10/10 S1 fonts round-trip byte-exact]

- Members: `mName`, `mbUnicode`, `mHeight`, `mBase`, `mWiiScale`, `mFontScale`, `mGlyphInfo`, `mTexturePages`, `mIsDistanceField`.
- `mGlyphInfo` is a Map<u32 codepoint, GlyphInfo>, where GlyphInfo is {mTexturePage, mChannel, mGlyph TRect (UV), mWidth, mHeight, mXOffset, mYOffset, mXAdvance}.
- `mTexturePages` are embedded T3Textures whose pixels lie one after another in the async section.
- Pages are T3Texture surface format 4 = A4R4G4B4: little-endian words, alpha in the top nibble.
- Different copies of one font name differ between archives.
  The copy of `mojangBitmap_noFilter.font` that wins Ep101's mount order is "Mojang Bitmap_72" (height 72, base 66, 2 pages, proportional advances); another archive holds a 72-page Unifont_74.
- Text2 does not read `mFontScale`, `mWiiScale` or `mChannel`. [EXE]

## Text2 layout [EXE] [LOCAL layoutText tests]

Layout is in layout pixels, y up.
- The layout runs the markup pass (0x9f9520), words and greedy wrap (0x9bad50), line metrics (0x9bb020), pages (0x9bbe40), placement (0x6d1ff0) and the glyph quads with their drop shadows (0xa05630 → 0x9fa890 → 0xa08af0). [EXE 0x9f9520, 0x9bad50, 0x9bb020, 0x9bbe40, 0x6d1ff0, 0xa05630, 0x9fa890, 0xa08af0]
- Laying out a Text2 agent's text resolves its pending dialog text first; the per-frame caller is not traced. [EXE 0x9bc0e0] [INF]

### Metrics

- Glyph metrics are multiplied by the glyph scale gs (Text Glyph Scale or `^glyphScale^`).
- Advance = mXAdvance × gs × Kerning.
- A missing glyph, or one with an empty rect, draws as glyph 0. [EXE 0x6754b0]

### Wrap and lines

- Text Width × 100 is the wrap width; 0 means no wrap.
- The wrap is greedy at whitespace and fires when the width is reached (≥).
- Line height = (above − below) × Leading, with descents aligned to the smallest truncated descent; the page applies Leading again.
- Horizontal alignment 1/2/3 puts a line at x0 = 0 / −w/2 / −w.
- Vertical alignment 1/2/3 puts the block at y0 = 0 / H/2 / H.
- Lua writes the alignments by value name too: Text Alignment Horizontal None 0, Left Justified 1, Centered 2, Right Justified 3; Vertical None 0, Top 1, Middle 2, Bottom 3 (the enums' name tables); S2's end-of-episode credits are "Right Justified" (Menu_Credits.lua's `Menu_ShowCreditsEnd`). [EXE2 0x140106821–0x1401068a1, 0x140106a11–0x140106a91]
- The key setters store Text Shadow Height below 0.1 as 0, Text Width and Text Min Width/Height × 100, and clamp Text Extrude X/Y to ≥ 0. [EXE 0x6d19a0, 0x6d17c0, 0x6d1cf0, 0x6d1d30, 0x6d1d70]
- Centred and right-aligned lines drop a trailing space (0x9bb020); the page applies Leading a second time (0x9bbedf). [EXE 0x9bb020, 0x9bbedf]

### Quads

- A glyph quad's top = y + H·gs − yo·gs.
- UVs are offset by half a texel.
- The shadow is a copy at (+h, −h) px in Shadow Color, using the texture's alpha only.
- All shadows are drawn before all glyphs.
- The vertex colour is UBYTE4N in RGBA order.

### Markup

- Text2 markup is `^tag:value^`, `^tag^`, `^^`, `\x` and `<image:dy>`.
- `^color:…^` takes `#rrggbb` or a colour name from the exe's table (0xa077a0), else white. [EXE 0xa077a0]
- `^font:<name>^` sets the style's font to the font resource of that name, `.font` added when the name lacks it; `^font^` and `^^` go back to the text's own font; the tag table holds `font` beside the others in both exes. [EXE 0xa0651c] [EXE2 0x140956260, 0x140956290]
- Each glyph takes its metrics and page from its style's font [INF]: S2's closing credits title `^font:GameplayDisplayLarge.font^^glyphScale:0.8^HERO IN RESIDENCE` is large in the exe's frames. [ORACLE2 ep201 Cave of Wonders Return, the end of the episode]
- The credits name `MenuGameplaySmall.font`, which S2 doesn't ship; those lines draw in the text's own font in the exe's frames, as the port draws them [INF].
- The port lays markup fonts out in S2 sessions and draws their pages in S2's UI text; S1's UI text draw keeps the text's font (S1 uses the tag in its menus only).

### Shrink To Fit (S2) [EXE2 0x1408ee610, 0x1408edcb0, 0x140418c60, 0x140418c90, 0x1404186f0]

- Minecraft2.exe's layout takes a scale that multiplies the text's Glyph Scale (+0x54) and the next key's value (+0x58, Image Scale [INF]); Text Width stays.
- It lays the text out at scale 1; with Text Shrink To Fit (+0x13a) set, while the layout has more than one page (its page records at +0x98, 0x30 bytes each; Max Lines To Display lines a page, one page when that is 0) and the scale is above Text Shrink To Fit Minimum Scale (+0x13c), it subtracts 0.05 and lays out again.
- The reticle's noun (`ui_reticle_Noun.prop`: Text Width 4, Max Lines 1, Shrink To Fit) keeps "StampyCat & StacyPlays" on its one line so; without the shrink, its second line ("StacyPlays") is a page that never shows. The settings' controls screen keeps "Move Reticle/ Camera" on two lines at full size (Shrink To Fit from `ui_textMenu.prop`, no line limit). [ORACLE2 ep201 BeaconTown free walk, the pause menu's Controls]
- Whether GameApp.exe shrinks is not traced. No S1 prop or script sets Text Shrink To Fit (S2's set it true in 15 props), so the port applies the key wherever it is set, in both seasons. [LOCAL the one engine census, `$MCSM_DATA/evidence/oneengine/`]

## Inline images [EXE 0x9f9ad0, 0xa05240, 0xa05380, 0x9fa7a0, 0xa05c30]

- `<texture.d3dtx:dy>` is an element of the word like a glyph, with advance = texture width × Image Scale. [EXE 0x9f9ad0, 0xa05240]
- The name may also come without `.d3dtx` (`<ui_notification_keyboardAndMouseShift:-20>`, S2's keyboard glyphs): everything between `<` and `>` up to its last colon names the texture. [LOCAL ui_episode_english.landb]
- Image Scale is style +0x48, set by `^imageScale^` or the key Text Image Scale. [EXE 0xa05380]
- The image's descent is −1, so it stays out of the line metrics. [EXE 0xa05c30]
- dy × Image Scale is stored at +0x5c. [EXE 0xa05380]
- The draw puts the quad's bottom at the line's baseline (the glyph draw's y + d) + dy × scale, with size texture width × height × scale. [EXE 0x9fa7a0] [ORACLE ep102 Ghast Fight w/Axel swap-weapons prompt]
- The image is tinted by Image Color (+0x14, `^imageColor^`, key Text Image Color). [EXE 0x9fa7a0]
- It gets a drop shadow like the glyphs' when Shadow Height > 0. [EXE 0x9fa7a0]
- The UI prompts use inline images for the input glyphs, for example `ui_episode` line 367046838 `Press^imageScale:1^<ui_station_backOut_mouse.d3dtx:-20> to swap weapons`. [LOCAL]
- In that prompt the icon sits after "Press" at the texture's scaled size, its bottom 5 px under the baseline in the exe frame. [ORACLE ep102 Ghast Fight w/Axel]

## Playback: Percent To Display, linked lines and pages [EXE 0x6d1e20, 0x6d2760, 0x9bc830, 0x6d45ef–0x6d46db, 0x72c900, 0x6da180, 0x6dad20, 0x72c9f0]

- `SubtitleBindDisplayAgent(id, agent)` links the agent's Text2 (+0xb0) to the subtitle's resource controller (Subtitle +0x18); `SubtitleUnbindDisplayAgent` clears it. [EXE 0x72c900, 0x6da180, 0x6dad20, 0x72c9f0]
- Subtitle.lua binds `ui_subtitle_text` in its create callback and unbinds it in destroy. [LOCAL Subtitle.lua]
- The fraction shown p (float32) is sat(pct + 1e-6) when Percent To Display < 1. [EXE 0x6d1e20]
- Otherwise, with a link whose controller length (+0x3c) is over 0.75, p = sat(time (+0x18) / (length − 0.75)); else p = 1. [EXE 0x6d1e20, 0x6d2760]
- Pages hold Max Lines lines each (≤ 0: one page), with a table of cumulative element counts at T+0x94 and the total at T+0x98. [EXE 0x9bc830]
- Without a link the page drawn is 0; with one it is the last page whose start count / total ≤ p, in float32 divisions, so a long subtitle turns its pages as its line plays. [EXE 0x9bc830]
- With p < 1 the first `min(n, trunc((p − a)/(b − a) · Text Playback Speed · n))` elements of the page are drawn (at least 0), where a and b are the page's start and end fractions and n its count. [EXE 0x6d45ef–0x6d46db]
  The conversion is cvttss2si, so NaN draws none.
- With p ≥ 1 the whole page is drawn. [EXE 0x6d45ef–0x6d46db]
- Every character counts, spaces too, though spaces draw nothing. [ORACLE ep105 cs_aidenThroneRoom_4]
  The line "I killed you once, I can do it again." (37 characters, length 2.487 s, `ui_subtitle_text.prop` speed 2) shows "I" at chore time 0.06, "I killed" at 0.21, "I killed you once, I" at 0.48, "…I can do it" at 0.75 and "…do it agai" at 0.83, that is trunc(74 · t / 1.737) characters each time; counting glyphs only would give 23 at 0.75 instead of the 31 shown.
- Newlines are not counted, and inline images are. [INF]
- So a subtitle types out over the first 1/speed of (length − 0.75) and then stays whole. [ORACLE ep105 cs_aidenThroneRoom_4]
- The background box is the page's full box from the first frame. [ORACLE ep105 cs_aidenThroneRoom_4]
- The cumulative element counts of the Max Lines pages are built at 0x9bc3c0–0x9bc612. [EXE 0x9bc3c0, 0x9bc612]

## WorldXYZ text (orientation 2) [EXE]

### Placement

- The mesh lies in the agent's local XY plane at `pos + rot·(Text Offset + the Selectable Extents snap)`.
- It is scaled by NonProp × Text Scale / Pixels Per World Unit.
- Any vertical alignment snaps the anchor to the middle, top or bottom of the Extents box.
- The WorldXYZ transform is the Text Offset (plus the Selectable extents snap for any vertical alignment), rotated and unscaled; the mesh is scaled by Non-Proportional · Text Scale / Pixels Per World Unit. [EXE 0x6d3c80]

### Draw state

- World text draws in Main_Alpha with alpha blending, z-test only with Depth Test, and no z-write.
- It is unlit, not fogged, and multiplied by sExposure; Alpha Multiply is a shader constant.
- The background box draws on empty text when it has a minimum size, and whatever the text alpha. [EXE 0x6d444a–0x6d44ef]
- The background colour is Background Color with its alpha times Background Alpha Multiply. [EXE 0x9bee79]
- A Text2's render layer is its own "Text Render Layer", which its key callback writes to the render object's layer (+0x20); it never reads "Render Layer". [EXE 0x6d3a28, 0x6bc170]

### Culling [EXE 0x6d47d9–0x6d484c]

- CULL = !Text Double Sided. [EXE 0x6d47d9–0x6d484c]
- A single-sided WorldXYZ text draws only from its agent's local +Z side, where it reads correctly; from behind (mirrored) nothing is drawn. [ORACLE ep106 swamp free run]
  `ui_openingCredits03_storyBy` and `_10_music` are shown at their chore-placed spots while the cameras pass behind them, and no text is drawn.
- Seen from the front, in `amb_cemeteryShortcut_1` at 14.0 s, the credit reads on the gravestone's end face. [ORACLE ep106 amb_cemeteryShortcut_1]
- `module_text2.prop` defaults Double Sided to true. [LOCAL]
- Every episode's `ui_openingCredits.prop` sets it false, with Depth Test true, Text Scale 0.7, Orientation 2 and Text Render Layer 500. [LOCAL]
- The opening credits are world texts that the free-run chores place on blocks along the route (absoluteNode, non-transient) and leave visible after their chores, so the later free-run cameras see them from behind or far away. [LOCAL]

### Visibility

- `Runtime: Visible` and alpha × Alpha Multiply ≥ 1e-6 gate the draw.
- Particle emitters attached to a hidden agent keep drawing; see [particles](particles.md) "Visibility".

## Background box [EXE 0x9be8e0, 0x4755cb, 0x6d1ff0]

- The placement computes the extents from (0, 0, 0, 0) over each line's top (maxY before the line's drop) and bottom (minY after it) and each element's advance. [EXE 0x6d1ff0]
- The Text Background mesh takes those extents grown to Min Width/Height by alignment, then a rectangle extruded by (Text Extrude X, Y) with chamfered corners: 12 vertices and 14 triangles from a shared index buffer. [EXE 0x9be8e0, 0x4755cb]
- The box draws before the text's shadows and glyphs, at sub-order 0. [EXE 0x9be8e0]
- With Text Background, `TextGetExtents` returns the cull box the layout stores: the box grown to Min Width/Height and extruded. [EXE 0x9be8e0]

## Text agent calls

- `TextSet`, `TextSetScale`, `TextSetWidth`, `TextSetHorizAlign` and `TextSetVertAlign` write keys on the agent's props, created if missing (SetKeyValue with create; the write lands in the runtime set R). [EXE 0x40ba70, 0x4097b0, 0x733010]
- `TextSet(a, s)` writes "Text String": a string or number, else "". [EXE 0x730170]
- `TextSetScale` and `TextSetWidth` write "Text Scale" and "Text Width" as floats. [EXE 0x730bc0, 0x730cb0]
- `TextSetHorizAlign` and `TextSetVertAlign` truncate their argument and keep 1, 2 or 3, anything else being 0. [EXE 0x730da0, 0x730ec0]

## Screen text (orientation 0)

- Screen text (Text Orientation 0) projects its anchor through the scene's camera and draws the text with an ortho camera over the reference screen, scaled by Text Scale · Non-Proportional, without a z-test. [EXE 0x6d3f1d–0x6d4416]
- It draws in any scene, 3D ones included. [EXE 0x6d3f1d]
