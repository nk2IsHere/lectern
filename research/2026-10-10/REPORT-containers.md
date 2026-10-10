# Archives, crypto, Lua and MetaStream headers: research report (2026-10-10)

> **Provenance.** This is the first research agent's report, which checked community facts against our files. The curated results are in `docs/formats/ttarch2.md`, `docs/formats/lua-and-resdesc.md` and `docs/formats/metastream-and-files.md`. This file keeps the evidence and sources. The probe scripts are in `research/2026-10-10/probes/`.

## Checks run against the installs

| Fact | Check | Result |
|---|---|---|
| Season keys and cipher variant | Decrypted ECTT chunks with every combination | Only Telltale's modified Blowfish with little-endian words inflates. Standard Blowfish, big-endian, and modified + big-endian all fail. Each season's key decrypts only its own data |
| Encrypted chunks | All 122 S1 and 188 S2 chunked archives | Order is Blowfish then raw inflate. Chunk lengths that aren't a multiple of 8 work (tail stays plain). Largest compressed chunk: 56,003 B (S1, of 117,776 chunks) and 62,838 B (S2, of 315,958). None stored uncompressed |
| Name hashes | 194,290 S1 + 112,350 S2 entries | 0 mismatches with CRC-64/ECMA-182 of the lowercased name. The case-sensitive hash fails |
| Name-table size | All archives | A multiple of 0x10000, up to 0x90000 seen. ttarch-docs calls this field "block size", which is wrong |
| TTA4 "X" field | S1 tested archives | X = header + default + debug section size (the file minus its async section) in 436/436. X = 0 for non-meta files and in some archives. Overall: 111,677 zero / 73,707 equal to size / 8,906 other |
| TTA4 "X" field | S2, all 112,350 entries | Always 0 |
| Loose descriptors | 150 S1 + 190 S2 `LEo` files | All decrypt to plain Lua source with CRLF line endings |
| Bytecode descriptor | S2 `_resdesc_50_Project_loc_gender_patch.lua` | `LEn`, decrypts to bytecode |
| In-archive scripts | 109 S1 + 122 S2 | All `LEn`; all decrypt to the Lua 5.2 header `1B 4C 75 61 52 00 01 04 04 04 04 00 19 93 0D 0A 1A 0A` |
| MetaStream versions | Samples of every extension, plus full scans of 6 archives | S1 is all MSV5. S2 is MSV6 except 25 `.vers` files in MSV5. MBIN, MBES, MTRE and MCOM were seen nowhere |
| Meta section sizes | Same files | Sum exactly to the file size |
| Class tables | Against TTK version databases | S1: 2,689/2,689 entries match on name and version. S2: 4,423 match; 3 distinct types unknown |
| Oodle | S2 executable imports | `Minecraft2.exe` statically imports `oo2core_5_win64.dll`; `GameApp.exe` has no Oodle. No shipped archive uses Oodle |
| FMOD versions | DLL version info | FMOD Studio API 1.06.02 (S1) and 1.09.04 (S2) |
| FMOD banks | Bank headers | RIFF `FEV `. Format 63/59 (S1) and 88/86 (S2). The SND chunk holds an unencrypted FSB5 (Vorbis) |

## Where sources disagreed with our files

| Source | Claim | What the files show |
|---|---|---|
| TTK's S1 game profile | TTA3, Lua 5.1.2 | TTA4, Lua 5.2 with 4-byte float numbers |
| ttarch-docs | TTA4 "X" field is always 0 | Not true for S1 (see table above) |
| "Telltale Tool – Debunked" paper, p.17 | LEo content is "compiled" | Resource descriptors are plain source, as the same paper says on p.18 |
| Same paper | The Blowfish F function indexes S-box 0 with the low byte | The code uses the high byte (standard Blowfish). Follow the code |

## Sources

Every source below was used for facts only; no code was copied.

| Short name | Location | Items used |
|---|---|---|
| ttarchext 0.3.2 | aluigi.altervista.org/papers/ttarchext.zip (`ttarchext.c` dated 2019-10-19) | Game keys L213/L218; modified Blowfish `blowfish_ttarch.c` L206-385; chunk reading L1485-1540; TTA4 L1213-1258; CRC L482-560; Lua decryption L1674-1683 |
| TelltaleToolLib | LucasSaragosa/TelltaleToolLib @ecf45ba | `Blowfish.h` L430/L435; `Blowfish.cpp` L248-396; `Meta.cpp` L356-414, L438-550; `TelltaleToolLibrary.cpp` L925-965 |
| Telltale Editor | LucasSaragosa/Telltale-Editor @347e5e6 | `Dev/Scripts/Games.lua` L11-26; `Resource/Blowfish.cpp` L63-247; `EngineLuaAPI.cpp` L323-535; `ResourceRegistry.cpp` L1139-1154, L2790-2805 |
| TelltaleToolKit | iMrShadow/TelltaleToolKit @07447b6 | `T3BlowfishKeyExtensions.cs` L150-159; `TTArchive2.cs` L53-97; `ResourceEntry.cs` L50-57; `Crc64.cs` L7-28; the `game_profiles` files; version databases |
| TTG Tools | HeitorSpectre/TTG-Tools @92d9e14 | `Forms/MainMenu.cs` L290-309 |
| ttarch-docs | Telltale-Modding-Group/ttarch-docs @0ce3ab2 | `README.md` |
| vgmstream | @7dc938f | `src/meta/fsb5.c` |
| Paper | "Telltale Tool – Debunked", LucasSaragosa/TelltaleToolPaper @72bc3e1 | pp. 6, 11–18, 21–22 |
