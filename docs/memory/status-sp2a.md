---
name: status-sp2a
description: SP2a (MetaStream object reader + typed JSON) is done — lossless on 25,424/25,425 S1 narrative files; what it provides for later plans
type: project
---

As of 2026-10-10 on branch `sp2-converters`, `packages/telltale` reads any S1 scene, prop, chore, dlog, landb or wbox into a lossless value tree, and `MetaFile.toBytes()` reproduces the original bytes. Components:
- generated descriptors: `lib/src/meta/types/s1_types.g.dart`, from TTK data, MIT (see `THIRD_PARTY_NOTICES.md`);
- `MetaReader` and `MetaWriter`;
- custom codecs in `codecs.dart`;
- `metaToJson`.

`mcsm json <install> --glob … [--out DIR] [--check]` exports or verifies. The slice JSON is in `/Volumes/external/mcsm-data/converted/s1/json/`.

**Why:** it is the foundation for every later converter (D3: the typed JSON mirror).

**How to apply:**
- New classes (mesh, texture, skeleton, animation) need custom codecs added the same way: test-first, with a byte round-trip sweep.
- Keep `MetaF32Bits` in mind when consuming floats.
- Known gap: anim value type `691c7ae3b992f499` (one S1 chore).

Related: [[decision-sp2-converters]].
