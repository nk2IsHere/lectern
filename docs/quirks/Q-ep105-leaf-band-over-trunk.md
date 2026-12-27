---
id: Q-ep105-leaf-band-over-trunk
title: A thin band of leaf texels shows between a leaf block's underside and the trunk
where: Ep105 adv_newWorld, tree leaves over the trunk top
kind: faithful
added: 2026-10-29
evidence: [ORACLE ep105 adv_newWorld tree]
---

**Shipped behaviour.**
A thin band of alpha-tested leaf texels shows between the leaf block's underside and the trunk.

**Evidence.**
Exe harness camera shot from the reported camera: the exe frame shows the same band.

**Patch idea.**
Not in Original Game Fixes, as it needs another mesh. A crown has two shells, a solid one and the cut-out leaves 0.25
metres outside of it. The band is the underside of the outer shell, which crosses the trunk 0.25 metres below the solid
one. That underside would have to end around the trunk, with the sides of the shell drawn up there.
