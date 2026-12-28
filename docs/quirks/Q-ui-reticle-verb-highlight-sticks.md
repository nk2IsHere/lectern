---
id: Q-ui-reticle-verb-highlight-sticks
title: Reticle verb labels stay yellow after the reticle moves to another verb
where: Reticle verb labels (e.g. Ep102 sorenCourtyard)
kind: faithful
added: 2026-10-24
evidence: [ORACLE ep102 sorenCourtyard reticle]
---

**Shipped behaviour.**
Reticle.lua's HighlightVerb turns the verb under the reticle yellow but never clears the previous one.
"Look at" and "Talk to" can both stay yellow until each one's own Deselect.

**Evidence.**
Exe harness: both labels highlighted at once; the logic is in the shipped Reticle.lua.

**Patch idea.**
Clear the previous verb's highlight when a new one is highlighted.
The mod Original Game Fixes corrects it.
