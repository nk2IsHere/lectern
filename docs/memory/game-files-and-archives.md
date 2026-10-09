---
name: game-files-and-archives
description: Where the original installs live and the headline format facts. Full, sourced details are in docs/formats/
type: project
---

- `s1/`: Season 1, GOG build (`GameApp.exe`, build "101 2015-RC 2016.05.17"). 175 `.ttarch2` + 155 `.lua` in `Archives/`, ~5.9 GB.
- `s2/`: Season 2, GOG build (`Minecraft2.exe`, May 2018). 221 `.ttarch2` + 196 `.lua`, ~6.7 GB.
- Both are gitignored. Never commit them or anything derived from them.

Headline facts (all confirmed against the files on 2026-10-09; details and sources are in `docs/formats/`):
- Archive containers are ECTT/ZCTT/NCTT, with 64 KiB raw-deflate chunks. ECTT chunks use Telltale's *modified* Blowfish with little-endian words; the season keys are in `docs/formats/ttarch2.md`. No Oodle data anywhere.
- Name hash: CRC-64/ECMA-182 of the lowercased name. TTA4 tables are sorted by hash.
- Resource descriptors decrypt to plain Lua source, except one S2 bytecode patch. In-archive scripts are **Lua 5.2 bytecode with 4-byte float numbers**, which matters for script decompilation in sub-project 4.
- Meta files are MSV5 in S1 and MSV6 in S2. Both have the same 20-byte header plus a (typeCrc64, versionCrc32) class table.
- `.wav` = FSB5 (S1 MPEG, S2 Vorbis). `.bank` = FMOD Studio banks from FMOD **1.06 (S1) / 1.09 (S2)**. FMOD says 2.x loads them; pin 2.03.x (see `docs/formats/audio.md`). Not yet load-tested.
- Narrative classes (scene/prop/chore/dlog/landb/wbox) have byte-exact layouts in `docs/formats/narrative.md`. FMOD event symbol = crc64("{guid}"). Voice converts losslessly (S1 → mp3, S2 → ogg).
- Visual classes are in `docs/formats/visual.md`. **S1 and S2 use different mesh formats** (S1 D3DMesh v18 legacy; S2 v45 T3MeshData). Both compressed skeletal-animation codecs were reverse-engineered from the exes (no public decoder existed). The reference Python decoders are in `research/2026-10-10/`.

Related: [[storage-external-drive]], [[decision-prior-art-as-reference]].
