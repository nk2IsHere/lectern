---
id: Q-input-xbox-only-glyphs
title: Only Xbox-style button glyphs ship, so other pads show A/B/X/Y prompts
where: Controller button prompts, all episodes
kind: enhancement
added: 2026-10-24
evidence: [LOCAL]
---

**Shipped behaviour.**
The PC game ships only Xbox-style button art (`ui_*_facebutton*`).
The port also accepts PlayStation and Switch pads, mapped by button position, so they show A/B/X/Y prompts.

**Evidence.**
The UI textures in the shipped archives.

**Patch idea.**
PlayStation and Switch glyph sets, picked by the connected pad.
