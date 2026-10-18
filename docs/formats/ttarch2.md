# `.ttarch2` archives (MCSM S1 + S2)

Tags: **[LOCAL]** = confirmed against our `s1/`/`s2/` files. **[SRC]** = reference only. **[ORACLE]** = measured in the running game (GameApp.exe under cdb in the Windows VM, docs/memory/reference-exe-oracle.md; or the game's FMOD under CrossOver). Sources are listed at the end.

## Container

On-disk magics are little-endian u32s, written reversed in community docs (`ECTT` = "TTCE").

| Magic | Count S1 / S2 | Layout | Chunk transform |
|---|---|---|---|
| `NCTT` | 53 / 33 | `NCTT`, u64 streamLen, TTA4 stream from offset 12. Always `12 + streamLen == fileSize` [LOCAL] | none |
| `ZCTT` | 1 / 5 | `ZCTT`, u32 chunkSize, u32 N, (N+1)×u64 absolute offsets | raw deflate (wbits -15) [LOCAL] |
| `ECTT` | 121 / 183 | same as ZCTT | Telltale Blowfish **decrypt, then** raw deflate [LOCAL] |

The following hold for all 396 archives [LOCAL]:
- chunkSize = 0x10000;
- off[0] = 12 + 8(N+1), and off[N] = fileSize;
- offsets strictly increase;
- N = ceil(streamLen / 64 KiB).

Largest compressed chunk: 56,003 B (S1) and 62,838 B (S2). If a stored chunk is exactly chunkSize bytes, ttarchext treats it as uncompressed [SRC]; MCSM has none.

Lowercase `eCTT`/`zCTT` carry an extra u32 compression type (0 = zlib, 1 = Oodle) [SRC]. No MCSM archive uses them [LOCAL]. `Minecraft2.exe` imports Oodle, but the shipped S2 data doesn't use it.

`t3fxpack` files are ZCTT containers nested inside NCTT archives [LOCAL].

## TTA4 table (decoded stream)

`'4ATT', u32 nameTableSize, u32 count`, then `count × {u64 crc, u64 offset, u32 size, u32 X, u16 namePage, u16 nameOffset}` (28 bytes), then the name table.

- Each name is NUL-terminated at `namePage*0x10000 + nameOffset`. nameTableSize is a multiple of 0x10000, up to 0x90000 seen [LOCAL].
- `offset` is relative to `dataStart = 12 + 28*count + nameTableSize`. `size` is the exact file size; there is no per-file compression [LOCAL].
- The table is sorted ascending by crc (unsigned) [LOCAL]. Data order differs from table order.
- `crc` = CRC-64/ECMA-182 (poly 0x42F0E1EBA9EA3693, init 0, no reflection, xorout 0, check 0x6C40DF5F0B497347) over the **ASCII-lowercased** name. 0 mismatches in 194,290 (S1) + 112,350 (S2) entries [LOCAL]. This is **not** CRC-64/XZ.
- `X`: always 0 in S2. In S1 it is either 0 (non-meta files, some archives), or equal to the meta file's size excluding the async section [LOCAL]. It looks like a preload size. We record it but don't need it.

## Telltale Blowfish (ttarchext "version 7", "modified")

- **Keys** (55 bytes, used in full) [LOCAL, both decrypt only their own season]:
  - S1 `MCSM`: `8CD29B9987DE94A9E69DA5947FCEC1BCCC9C8EDDB1A6669FB28ADDBA9CDEC29AD376627FAECCA7D1D8E6D9D2AB63829F92CC9498D3E4A0`
  - S2 `MC2`: `8CD29B9987DE94A9E69EA5947FCEC1BCCC9C8EDDB1A7669FB28ADDBA9CDEC29AD377627FAECCA7D1D8E6D9D2AB64829F92CC9498D3E4A0`
- **Differences from standard Blowfish** [SRC: ttarchext, TTL, TE, PAPER; LOCAL: only this variant + LE works]:
  1. Before keying, the initial S0[118] is byte-swapped: 0x5E5C9EC2 → 0xC29E5C5E.
  2. Key schedule: standard (key bytes cycled into P big-endian). The P/S expansion uses the **standard** encrypt function.
  3. Encrypt rounds i = 0..15 XOR with P[i], except rounds 1,2,3,4 use P[3],P[4],P[1],P[2]. Final R ^= P16, L ^= P17.
  4. Decrypt is the mirror: i = 17..2 uses P[i], except i=4→P2, i=3→P1, i=2→P4. Final R ^= **P[3]** (standard uses P1), L ^= P0.
  5. Each 8-byte block is two **little-endian** u32s (L = bytes 0–3, R = bytes 4–7).
  6. ECB, no IV, no padding. The trailing `len % 8` bytes are left as plaintext.
- The F function is standard (high byte → S0). PAPER's wording disagrees; the code is authoritative.

## Sources

- ttarchext 0.3.2 `ttarchext.c` / `blowfish_ttarch.c` (aluigi.altervista.org/papers/ttarchext.zip): keys L213/L218; modified Blowfish L206-385; fread L1485-1540; TTA4 L1213-1258; CRC L482-560.
- TelltaleToolLib (LucasSaragosa) @ecf45ba: `Blowfish.h` L430/L435, `Blowfish.cpp` L248-396.
- Telltale Editor (LucasSaragosa) @347e5e6: `Resource/Blowfish.cpp` L63-247.
- "Telltale Tool – Debunked" paper (LucasSaragosa/TelltaleToolPaper) pp. 6, 11–18.
- TelltaleToolKit (iMrShadow) @07447b6: `TTArchive2.cs` L53-97, `ResourceEntry.cs` L50-57.
