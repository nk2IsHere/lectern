---
name: decision-desktop-first
description: Platform scope: desktop (macOS/Windows/Linux) first; converted formats and runtime must stay portable to mobile/web
type: project
---

Decided 2026-10-09: the player targets desktop (macOS/Windows/Linux) first. Mobile and web come later and must not require reworking the converted formats or the runtime core.

**Why:** desktop is the fastest route to a playable, faithful build. The user still wants mobile and web later.

**How to apply:** native libraries are fine behind an interface that has a portable implementation path. Converted asset formats must not assume desktop-only features: textures use KTX2, which can be transcoded, and audio has to be streamable. Keep episode data split so it can be packaged or downloaded per episode later. Related: [[decision-faithful-re-custom-flow-format]], [[target-engine-flutter-scene]].
