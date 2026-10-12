---
name: decision-vertical-slice
description: Build order: unpacker/catalog across both seasons first, then a vertical slice (Ep101 opening scene) through all layers, then widen
type: project
---

Decided 2026-10-09. Roadmap sub-projects, each with its own spec → plan → implementation cycle:
1. Unpacker + catalog (both seasons, done in full up front)
2. Converters (textures, meshes/skeletons, animations, audio, lang/dialog, scenes/props, chores)
3. Runtime core on flutter_scene (scene load, chore playback, lip sync, audio)
4. Logic conversion + scene/choice flow format + harness
5. Menus, saves, choice tracking

After #1, build a **vertical slice**: the opening scene of Episode 101, carried through #2–#4 until it plays faithfully. Then widen to all formats and episodes.

**Progress:**
- #1 is done (status-unpacker-done).
- #2 is done for the slice and merged to `main` locally on 2026-10-10. It covers S1 narrative JSON, textures, meshes, skeletons, animations, audio stage 1 and the bank event model, the treehouse slice + `.fscene`, and the render proof. See the status-sp2* memories.
- #3 is done for the slice (SP3a–3g merged to `main` locally by 2026-10-12): the Ep101 treehouse opening (D1) plays faithfully, driven by a scripted Dart driver standing in for #4. See the status-sp3* memories.
- Next is #4: run the treehouse's real logic (scene script, dialog graph, choices) through our own flow format instead of the D1 driver.

**Why:** proves the architecture end to end on real data before investing in breadth. Doing the unpacker in full first gives us complete knowledge of the formats to design against.

**How to apply:** while working on the slice, implement only the format features the slice needs, but don't make choices that block widening later. Related: [[decision-faithful-re-custom-flow-format]], [[decision-desktop-first]].
