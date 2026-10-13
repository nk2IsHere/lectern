---
name: status-world-text
description: World-space Text2 drawn (the forest signpost) — S1 fonts convert into the slice, Text2 layout as the exe runs it, WorldXYZ placement and draw state; orientations 0/1 still go through the placeholder overlay
type: project
---

As of 2026-10-13 (branch `sp4`). Research: `research/2026-10-13/REPORT-text2-render.md` (§7 corrected: the game loads "Mojang Bitmap_72", not the Unifont_74 copy). Facts: `docs/formats/visual.md` "Font and world Text2 (S1)".

- **Fonts:**
  - `convertFont` (mcsm_convert) handles A4R4G4B4 pages and embedded T3Textures (`TextureInfo.fromObject`/`embeddedSpans`).
  - The slice writes `fonts/<name>.json` and `fonts/<name>/<page>.png`.
- **Layout:** `layoutText` (mcsm_look) covers markup, greedy wrap, line metrics, alignment, glyph quads and shadows.
- **Drawing:**
  - `WorldTextDraw` (mcsm_look_scene, `tt_text.fmat`) draws one shadow mesh and one glyph mesh per page.
  - `WorldTextBinding` (player) drives the Text2 agents of non-UI scenes in WorldXYZ.
- **Accepted:** a capture at 252.5 s shows the signpost reading "Gabriel Keynote!" (white, small) over "SOLD OUT" (red), centred on the board, not mirrored, with a drop shadow. No footage of the sign exists.
- **Open:**
  - orientations 0/1 (the UI overlay still uses Flutter's font: SP5);
  - CJK breaks, image markup, the font tag, Max Lines/Percent To Display;
  - the −5e-7 depth bias;
  - Text2 order against other Main_Alpha items (ruled: after the blended meshes, before particles).

**Why:** the user reported the signpost text didn't render.

**How to apply:** the overlay's text should move onto `layoutText` and the slice fonts when SP5 does the UI art.

Related: [[status-particles]], [[status-sp4e]].
