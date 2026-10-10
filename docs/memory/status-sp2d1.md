---
name: status-sp2d1
description: SP2d-1 (slice driver) is done — `mcsm slice` converts the treehouse's whole reference closure (rigs, per-skeleton clips, records) with a manifest; what 2d-2 consumes
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `mcsm slice <install> <scene>` runs `SliceWalk` and writes `converted/<season>/slices/<scene>/`:
- `rigs/`: one GLB per character, with one shared skin; skinned mesh nodes are scene roots;
- `meshes/`, `textures/`, `skeletons/`;
- `animations/<skl>/`: clips per (animation, skeleton), from chores (nested-agent remaps) and lipsync lines;
- `json/` records;
- `manifest.json`: agents with transform, attachment, visibility, mesh visibility, skeleton and rig/mesh outputs; assets; `references` (FMOD events); `unresolved`.

The treehouse slice converts 2,506 assets with 0 failures in 14 s. Khronos gives 0 errors and 0 warnings on 1,711 GLBs. 625 of the 630 preload entries are in the closure. Report: `docs/reports/2026-10-10-sp2d1-slice-run.md`.

**Why:** plan 2d-2 builds the `.fscene` from `manifest.json`, and the render proof (2f) loads this directory. Light, camera and scene values join the manifest in 2d-2 Task 1; until then they're only in the `json/` records.

**How to apply:**
- Agent transforms in the manifest are in the **Telltale frame (right-handed)**. Convert them for `.fscene` with `T.z → −T.z`, `Q → (−x, −y, z, w)` (visual.md "World frame").
- Rigs are multi-root prefabs. Per-agent mesh visibility overrides are in `agents[].meshes`; a rig's `extras.visible` holds the prop defaults.
- The walker classifies `HandleBase` type CRCs; don't treat sound events as missing files.
- The remaining gaps are listed in the report's "Not covered": node clips for rigid objects and cameras, Lua references, and particle/probe codecs.

Related: [[status-sp2c]], [[status-sp2b]], [[decision-sp2-converters]].
