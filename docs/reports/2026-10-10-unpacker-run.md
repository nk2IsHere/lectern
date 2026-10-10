# Unpacker run on both seasons (2026-10-10)

This is the first full run of `mcsm verify` and `mcsm catalog` (sub-project 1) against the GOG installs in `s1/` and `s2/`. It records numbers only, no game content.

- **Outputs:** `/Volumes/external/mcsm-data/{verify-s1.txt, verify-s2.txt, catalog/s1/*, catalog/s2/*}`.
- **Machine:** M2 Pro, 12 cores.
- **Binary:** `dart compile exe`, run with `--jobs 12`.

## Verify (success criteria 1–3)

| | S1 | S2 |
|---|---|---|
| Archives | 175 (121 ECTT, 53 NCTT, 1 ZCTT) | 221 (183 ECTT, 33 NCTT, 5 ZCTT) |
| Entries (copies) | 194,290 | 112,350 |
| Unique names | 99,782 | 73,171 |
| Failures | **0** | **0** |
| Loose Lua files | 155, all pass | 196, all pass |
| Wall time | 9.0 s | 23.5 s |

Every chunk decrypted and inflated to its exact size, and every name hash matched. Every Lua file decoded, every bytecode chunk loaded and consumed exactly, and every MSV5/MSV6 header's sections summed to its file size. The nested t3fxpack containers verified as well.

## Catalog (success criteria 4–5)

| | S1 | S2 |
|---|---|---|
| Winners classified as a known kind | 99.996% (4 text/empty) | 99.993% (5 text/empty) |
| Content kinds | MSV5 166,811 · FSB5/MPEG 25,975 · Lua LEn 1,021 · RIFF WAVE 383 · FMOD bank 48 · other 52 | MSV6 97,235 · FSB5/Vorbis 14,473 · Lua LEn 553 · FMOD bank 28 · MSV5 25 · other 36 |
| Types seen in class tables | 279 | 370 |
| Unresolved type hashes | 8 | 10 |
| Read errors | 0 | 0 |
| Names with several copies | 44,933 | 19,957 |
| …of which sizes differ (real overrides) | 21,763 | 9,742 |
| Sets (constant / bootable / localization) | 51 / 11 / 85 | 81 / 8 / 102 |
| Unregistered archives | 3 | 20 |
| Unmounted (superseded) archives | 3 | 0 |
| Missing archives | 0 | 0 |

The two most frequent unresolved type hashes appear in both seasons:
- `9f60b383c5b65967`: 280 refs in S1, 245 in S2
- `1c0688fd6a78c6d1`: 263 refs in S1, 141 in S2

They are the first things to chase when parsing the files that use them (sub-project 2).

### Largest extensions (all copies; winners; uncompressed size)

| ext | S1 copies | S1 winners | S1 MB | S2 copies | S2 winners | S2 MB |
|---|---:|---:|---:|---:|---:|---:|
| chore | 54,586 | 17,839 | 1,053 | 18,673 | 9,889 | 346 |
| anm | 41,938 | 26,083 | 755 | 29,804 | 20,751 | 427 |
| d3dmesh | 33,159 | 20,131 | 994 | 23,271 | 17,224 | 1,736 |
| wav (FSB5) | 25,975 | 19,998 | 457 | 14,473 | 11,499 | 368 |
| d3dtx | 17,816 | 6,185 | 2,941 | 12,228 | 6,284 | **16,683** |
| prop | 11,645 | 6,334 | 7 | 7,840 | 4,734 | 7 |
| landb | 2,751 | 847 | 94 | 1,733 | 770 | 54 |
| lua | 1,021 | 313 | 16 | 553 | 322 | 11 |

S2's textures are about 5.7× larger than S1's (16.7 GB uncompressed), which matters for the KTX2 conversion budget.

## Surprises and findings

- **ZCTT archives aren't encrypted.** The first real-data run caught the container applying the game key to ZCTT chunks; fixed, with a regression test.
- **`gameDataArchives` is optional** in resource descriptors (e.g. S1 `Chinese102`).
- **Four S1 descriptors register the same set name `Shaders`** with equal `descriptionPriority`. The tie-break depends on the engine's discovery order, which is still unknown (see `docs/formats/lua-and-resdesc.md`).
- **Unregistered archives:**
  - S1: debug menu, JesseMale107/108 dialog archives.
  - S2: 20 localisation archives.

  They are probably registered by scripts at runtime, or by descriptors inside archives.
- **The external drive wrote at ~0.9 MB/s** (`dd` of 200 MB took 231 s). Reads were fast. **Resolved the same day:** the user replaced the cable, and the drive now writes ~725 MB/s (S2 catalog in 7 s).
  - Cataloguing S2 took 169 s to the external drive versus 6 s to the internal disk, with byte-identical output. The code is fine; the drive is the bottleneck.
  - This will dominate sub-project 2, which writes gigabytes. Check the drive or connection, or use faster storage, before then.
- `files.jsonl` is large: 237 MB for S1 and 147 MB for S2, mostly class-table lists repeated per file.

## Decisions made during implementation (overnight, autonomous)

These were made without the user and need review.

- **Worked on branch `telltale-unpacker` in the main checkout** rather than a separate worktree, because the gamedata tests find the gitignored installs by relative path.
- **ZCTT chunks are never decrypted.** Found on real data; regression test added.
- **Lua chunks must be consumed exactly.** Trailing bytes are an error. This is stricter than the plan, and every real script still loads.
- **`gameDataArchives` is optional.** The plan's test assumed it was required; real descriptors contradict that.
- **Superseded duplicate-set archives are reported as "unmounted"**, not "unregistered".
- **Tie-break for equal `descriptionPriority`: first in sorted filename order.** The engine's real order is unknown; this only affects S1 shaders.
- **I/O errors become `TelltaleIoError`**, a `TelltaleFormatError` subtype (spec §3 amended).
- **Tolerant mount:** a bad archive is recorded in `failedArchives` and the run continues. Resource descriptors stay strict.

## Deferred minor findings from the final review

1. The Lua evaluator throws an untyped error on malformed bytecode that decrypts fine.
2. A non-ASCII TTA4 name would be hashed inconsistently (all real names are ASCII).
3. A truncated last chunk is only caught indirectly.
4. `--jobs 0` or a non-numeric value crashes instead of printing a usage error.
5. `cat` writes "not found" to stdout.
6. There is no global chunk-cache budget: about 0.5–0.65 GB RSS after a full mount plus reading every file's head.
7. Small spec extras are missing: a per-winner set-dependency report, the leading bytes of unknown-kind files, the `lua:source`/`lua:bytecode` kind names, a full list of shadowed files, and archive counts by container kind in the summary.
8. `extract --out` and `catalog --out` lay out files differently.
9. Small nits in `info` output and in `checkReadRange`.
