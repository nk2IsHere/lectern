---
id: Q-ui-two-line-choice-glyph-overlap
title: A two-line choice text runs into the choice box's button glyph
where: Ep105 adv_skylandTown, a two-line choice
kind: faithful
added: 2026-10-28
evidence: [ORACLE ep105 adv_skylandTown choice]
---

**Shipped behaviour.**
A long choice text wraps to two lines and runs into the choice box's button glyph (the A glyph sits on the box's top edge).

**Evidence.**
Exe harness: the exe lays it out the same, the port's capture matching within 1–2 px.

**Patch idea.**
Reserve the glyph's space in the choice text's wrap width, or move the glyph clear of a two-line text.
The port's own choices keep the glyph beside the text (`pad_choices.dart`), thus it does not show there.
