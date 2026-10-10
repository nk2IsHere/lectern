---
name: decision-sp2-converters
description: Approved sub-project 2 decisions (2026-10-10) — glTF+PNG, one .fscene per scene, typed-JSON mirror for logic data, glTF animation clips, own FMOD bank tooling, pure-Dart converter + minimal render proof
type: project
---

The user approved the recommendations in `docs/superpowers/specs/2026-10-10-slice-converters-proposal.md` on 2026-10-10:
- **D1:** visual assets become glTF 2.0 (`.glb`) + PNG textures, cooked by flutter_scene's build hooks.
- **D2:** one `.fscene` document per Telltale scene. Agents become nodes, and Telltale properties are kept as extras or components.
- **D3:** logic and narrative data (scene props, chores, dlog, landb, wbox) becomes a lossless typed JSON mirror. The scene/choice flow format is designed later, in sub-project 4, from this JSON.
- **D4:** skeletal animation (all three codecs) becomes glTF animations, in separate clip files. Non-skeletal tracks go into the JSON.
- **D5 = A:** our own FMOD bank tooling: a Dart bank parser (FModBankParser/Salt as reference only), event JSON + Ogg samples, and our own event player later. Voice becomes mp3 (S1) / ogg (S2).
- **D6:** output goes to `/Volumes/external/mcsm-data/converted/<season>/` (the drive is fast again).
- **D7:** a pure-Dart `packages/mcsm_convert` package plus an `mcsm convert` command, with per-class converters and validation. The first visual proof is the treehouse plus a posed Jesse rendered in flutter_scene.

**Why:** a faithful, editable, self-owned pipeline ([[decision-faithful-re-custom-flow-format]], [[feedback-own-the-tooling]]).
**How to apply:** these are settled. Don't re-ask them; build on them.
