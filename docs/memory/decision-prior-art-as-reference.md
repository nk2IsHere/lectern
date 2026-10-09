---
name: decision-prior-art-as-reference
description: Community Telltale RE work (format specs, keys, TelltaleToolLib, ttarchext, TTG Tools) is used as reference only; all code is our own
type: project
---

Decided 2026-10-09: we use community reverse-engineering work (published format notes, the per-game Blowfish keys, and the source of TelltaleToolLib / Telltale Editor, ttarchext and TTG Tools) as reference material for learning the formats. We write our own implementation and copy no code from it.

**Why:** we get the speed of using knowledge that already exists, and our codebase stays under a license we choose.

**How to apply:** read their source and docs freely, but don't vendor, link against or translate their code line by line. Cite the source in comments or format notes when a detail came from them (e.g. "field order per TelltaleToolLib"). Keys and magic constants are facts, not code, and may be used directly. Related: [[decision-faithful-re-custom-flow-format]].
