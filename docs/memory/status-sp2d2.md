---
name: status-sp2d2
description: SP2d-2 (.fscene) is done — `mcsm slice` writes scenes/<scene>.fscene (scene 0.4.1) from the manifest; treehouse 3,173 nodes, 0 structural problems; what 2f needs to know
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `mcsm slice` also writes `slices/<scene>/scenes/<scene>.fscene` through `buildSliceScene` (mcsm_convert; dependency `scene: 0.4.1`). It contains:
- agents as nodes;
- the right-handed → left-handed transform mirror;
- rig and mesh prefab instances with explicit per-mesh visibility overrides;
- bone attachments as `Attachment`s;
- `telltale.agent`, `telltale.light`, `telltale.camera`, `telltale.scene` and `telltale.clips` components (the original values, flattened through the prop chain).

The treehouse has 3,173 nodes, 2,931 instances and 0 structural problems, and round-trips identically. Report: `docs/reports/2026-10-10-sp2d2-fscene.md`.

**Why:** this is the D2 scene document that the render proof (2f) and the runtime harness load.

**How to apply:**
- flutter_scene skips component types without a codec, so the runtime must register codecs for `telltale.*`.
- Rigs are multi-root GLB prefabs. Override targets are `LocalId(0x5ce4e5, glTF node index)`, so keep rig node order stable (joints first, then meshes).
- `telltale.*` keys are in the **Telltale (right-handed) frame**; mirror any vector read from them.
- Mesh agents hold their meshes as child nodes; `missingOutputs` lists GLBs that failed to convert.
- Not mapped to flutter_scene built-ins yet: lights and cameras, and `Render Global Scale`. That's sub-project 3 work.
- The handedness convention is inferred from data. 2f must check it visually (readable text, correct left/right).

Related: [[status-sp2d1]], [[decision-sp2-converters]].
