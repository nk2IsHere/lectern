---
name: game-files-and-archives
description: Where the original game installs live and what the Telltale archive/script containers look like
type: project
---

- `s1/` — Minecraft: Story Mode Season 1, GOG build (`GameApp.exe`, build stamp "101 2015-RC 2016.05.17"), 332 files in `s1/Archives/`, ~5.9 GB.
- `s2/` — Season 2, GOG build (`Minecraft2.exe`, May 2018), 417 files in `s2/Archives/`, ~6.7 GB. Ships `oo2core_5_win64.dll`, so some archive chunks may be Oodle-compressed.
- Both dirs are gitignored. Never commit them or anything extracted/converted from them.

Archive containers (`.ttarch2`), by 4-byte header:

| Header | S1 | S2 | Meaning (as observed) |
|---|---|---|---|
| `ECTT` | 121 | 183 | chunked, compressed + encrypted |
| `NCTT` | 53 | 33 | uncompressed; contains a plain `TTA4` table (`4ATT` on disk) |
| `ZCTT` | 1 | 5 | chunked, compressed, not encrypted |

Chunked layout (`ECTT`/`ZCTT`), confirmed on `ZCTT` in both seasons: magic, u32 chunk size (0x10000), u32 chunk count N, then N+1 u64 **absolute** file offsets (chunk i = `[off[i], off[i+1])`). Each `ZCTT` chunk is **raw deflate** (zlib wbits -15) and inflates to 64 KiB. Concatenated, the chunks form a `TTA4` stream. So S2's `ZCTT` archives use deflate, not Oodle. `ECTT` is presumably the same with the chunks Blowfish-encrypted (unverified until we have the key).

`NCTT`/`TTA4` layout confirmed by probe: `NCTT`, u64 block size, `4ATT`, u32 name-table size, u32 file count, then per file `u64 crc64, u64 offset, u32 size, u32 unk, u16 name_block, u16 name_offset` (28 bytes), then the name table (0x10000-byte blocks, null-terminated names).

What the NCTT archives hold (audio only, effectively):
- S1: 25,975 `.wav` (457 MB), 48 FMOD `.bank` (3.69 GB), plus `.anm`, `.chore`, `.font`, `.bankwavemap`, `.soundeventbankmap`, `.t3fxpack`.
- S2: 14,473 `.wav` (368 MB), 28 FMOD `.bank` (2.69 GB), `.t3fxpack`, `.soundeventbankmap`.
- Meshes, textures, skeletons, chores, dialog, language DBs and scripts are in the ECTT archives (not yet inspected).

Resource descriptor scripts `Archives/_resdesc_50_*.lua` / `_rescdesc_50_version_*.lua`: mostly encrypted Telltale Lua (header `\x1bLEo`, one `\x1bLEn` in S2); a handful are plaintext.
