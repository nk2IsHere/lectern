# Telltale unpacker & catalog: design (sub-project 1)

**Status:**
- Section 1 (structure and layers) was approved by the user in chat on 2026-10-09.
- Sections 2–4 were written on the night of 2026-10-09/10 while the user was away. They had authorized autonomous work, so these sections are **awaiting review**.
- Facts marked *confirmed* were checked against the real game files with throwaway probes. Facts marked *reference* come from community RE work (see [prior-art decision](../../memory/decision-prior-art-as-reference.md)) and still need to be checked against our data.

**Outcome (2026-10-10):** implemented on branch `telltale-unpacker` and run on both seasons. Every success criterion below is met; see `docs/reports/2026-10-10-unpacker-run.md`.

## Context

This is sub-project 1 of the MCSM → flutter_scene port (see [roadmap](../../memory/decision-vertical-slice.md)). Every later stage reads original game data through this layer:
- converters (#2)
- the vertical slice of Ep101's opening scene
- logic conversion (#4)

The runtime itself never reads Telltale archives. It reads only our converted formats. This library is offline pipeline tooling, but it is written in pure Dart (no Flutter, no FFI) so converters can share it.

### Goals

1. Read every file in every `.ttarch2` of both seasons without extracting the archives (the internal disk is full).
2. Decrypt Telltale-encrypted Lua (scripts and `_resdesc_*` resource descriptors).
3. Resolve which copy of a file the game would use when several archives contain it, following the game's own archive-priority rules.
4. Identify every file, by extension and by sniffing its content. For serialized-object files, read the class table and resolve type-name hashes to names.
5. Produce a deterministic, diffable **catalog** of both seasons. Format work in later sub-projects is planned from it.
6. A CLI for people and scripts: `info`, `ls`, `cat`, `extract`, `catalog`, `verify`.

### Non-goals

- Parsing the *bodies* of serialized objects (meshes, textures, chores, …). That is sub-project #2. This layer stops at the container header and class table.
- Decompiling Lua bytecode, if the scripts turn out to be bytecode. That is sub-project #4.
- Writing or repacking Telltale archives. The only exception is a minimal writer under `test/` for building synthetic fixtures.
- Any Flutter code.

## 1. Structure and layers (approved)

The repo is a Dart pub workspace:

```
mcsm/
  pubspec.yaml                 workspace root
  packages/telltale/           pure Dart: reads Telltale data
    lib/src/hash/              CRC-64 (name hashes), CRC-32 (version hashes)
    lib/src/crypto/            Telltale Blowfish + per-game key table
    lib/src/container/         NCTT/ZCTT/ECTT → one random-access byte stream
    lib/src/archive/           TTA4 table → named entries
    lib/src/vfs/               mounts many archives, priority/override resolution
    lib/src/lua/               encrypted-Lua decryption
    lib/src/meta/              serialized-object headers + hash→name symbol table
    lib/src/sniff/             content identification (magic numbers)
  tools/mcsm/                  CLI: info · ls · cat · extract · catalog · verify
  docs/formats/                our own format notes, with sources cited
```

The layers build strictly upward. Each depends only on the layers below it and can be tested on its own:
1. **Byte source:** a file or an in-memory buffer. This is the only place `dart:io` is used.
2. **Container:** turns chunked archives into one seekable stream. It decrypts and inflates each chunk only when read, with a small LRU chunk cache.
3. **Archive:** parses the TTA4 table and looks entries up by name hash.
4. **VFS:** mounts every archive of a season and resolves overrides.
5. **Typed readers:** Lua decryption, serialized-object headers, sniffing.
6. **CLI:** the only layer that knows about output paths.

## 2. Data flow, VFS and catalog

### 2.1 Game profile

`GameProfile.detect(installDir)` identifies the season from the executable (`GameApp.exe` → S1, `Minecraft2.exe` → S2). The profile holds:
- the game id
- the Blowfish key
- the Lua encryption scheme
- the expected serialized-object container version

Keys and constants are facts taken from reference sources and are allowed under the prior-art decision.

### 2.2 Byte source (sync)

```dart
abstract interface class ByteSource {
  int get length;
  Uint8List read(int offset, int length);   // throws RangeError past end
  void close();
}
// FileByteSource (dart:io RandomAccessFile), MemoryByteSource, SliceSource(parent, offset, length)
```

The API is synchronous because the consumers are CLI and pipeline tools, and sync reads are simpler and faster there. Portability is preserved through `MemoryByteSource`. The runtime never needs this layer (see Context).

### 2.3 Container (confirmed layouts)

| Magic on disk | Layout | Chunk transform |
|---|---|---|
| `NCTT` | `NCTT`, u64 stream length, then the TTA4 stream inline from file offset 12 | none |
| `ZCTT` | `ZCTT`, u32 chunk size (0x10000), u32 N, (N+1)×u64 **absolute** offsets | raw deflate (*confirmed*) |
| `ECTT` | same as ZCTT | Telltale *modified* Blowfish (little-endian words, ECB, tail left plain), then raw deflate (*confirmed*, both seasons) |

`ChunkedStream` implements `ByteSource` over the logical (uncompressed) stream:
- Logical offset `o` lies in chunk `o ~/ chunkSize`.
- A read that spans chunks is assembled from several of them.
- Decoded chunks are kept in an LRU cache (default 64 chunks, about 4 MiB).
- Every chunk except the last must inflate to exactly `chunkSize` bytes. Anything else is a format error.

### 2.4 Archive (confirmed layout, TTA4)

The stream starts with `4ATT`, then u32 name-table size, then u32 file count. Each entry is 28 bytes: `u64 nameCrc64, u64 offset, u32 size, u32 unknown(0), u16 nameBlock, u16 nameOffset`.

The name table follows. Names are null-terminated and addressed as `nameBlock*0x10000 + nameOffset`. **File data offsets are relative to the end of the name table** (*confirmed*).

Entries are sorted by `nameCrc64` (*confirmed*), so `lookup(name)` is a binary search on `crc64(lowercase(name))`. The hash is CRC-64/ECMA-182: poly 0x42F0E1EBA9EA3693, init 0, no reflection, no xorout. That was *confirmed* on 500/500 names, while unlowered names matched only 493/500.

TTA2/TTA3 are not supported. Encountering them is a clear error, since neither season uses them.

### 2.5 VFS and override resolution

`GameVfs.mount(profile)` does three things:
1. Decrypts and reads every `Archives/_resdesc_50_*.lua`, which registers archive sets.
2. Mounts each set's archives.
3. Builds an index of `name → [copies]`, ordered by priority.

`vfs.open(name)` returns the winning copy as a `ByteSource`. `vfs.copies(name)` returns every copy, so the catalog can report shadowing.

The rules are now known (see [lua-and-resdesc.md](../../formats/lua-and-resdesc.md)): each set's archives are mapped into `<Name>`, and `<Name>` is mapped into `logicalDestination` at `priority`. The highest priority wins.

At boot, the retail game enables only game-data sets and `constant` main sets. `bootable` (episode) and `localization` (gender/voice) sets are enabled later by scripts. The VFS therefore takes an explicit **enabled-set selection**, which defaults to everything enabled for cataloguing, and reports which sets a winner depends on.

All descriptors decrypt to plain source except one S2 bytecode patch (`_resdesc_50_Project_loc_gender_patch.lua`). That one is read by a small **Lua 5.2 bytecode loader** plus a straight-line evaluator, which also seeds the script work in sub-project 4. Lua 5.2 here uses 4-byte float `lua_Number`.

As a fallback, if no descriptor mentions an archive, it's mounted at the lowest priority and flagged in the catalog.

### 2.6 Typed readers

- **Lua** (`lua/`): recognizes `\x1bLEo` / `\x1bLEn` / plain `\x1bLua` / plain-text source, and decrypts to a standard Lua chunk or source. The output records which form it is (bytecode version byte, or source).
- **Serialized-object header** (`meta/`): recognizes the container versions present (*confirmed:* every S1 meta file is `MSV5`; S2 is `MSV6`, except some `.vers` files in `MSV5`; layout `magic, defaultSize, debugSize, asyncSize, n, n×(u64 typeCrc, u32 versionCrc)`, then sections, with sizes summing to the file size). It parses the section sizes and the class table, a list of (type-name CRC-64, version CRC-32) pairs. Bodies are left alone.
- **Symbol table** (`meta/symbols`): maps CRC-64 to type name. It's built from:
  - a curated seed list in the repo (type names are identifiers, not content)
  - names harvested at run time from strings in the game executable, by hashing every identifier-like string in `GameApp.exe` / `Minecraft2.exe`

  Unresolved hashes are reported, never guessed.
- **Sniffing** (`sniff/`): magic-number identification independent of extension. *Confirmed* so far: archived `.wav` files are **FSB5** (FMOD sample banks); S1 voice uses codec 11 (MPEG) and S2 uses codec 15 (Vorbis). It also covers FMOD Studio `.bank` (RIFF/`FEV `), serialized-object containers, Lua forms, text, and `unknown`.

### 2.7 Catalog output

`mcsm catalog <installDir> --out <dir>` writes to `<dir>/catalog/<season>/`:

- `files.jsonl`: one record per *copy*, sorted by (name, priority desc). Fields:
  - `name`, `ext`, `archive`, `set`, `priority`, `winner` (bool), `size`, `crc64`
  - `kind`: e.g. `meta:MSV5`, `fsb5:mpeg`, `fmod-bank`, `lua:bytecode`, `lua:source`, `text`, `unknown`
  - for serialized objects: `classes: [{type, typeCrc, versionCrc}]`
  - `error` (when present)
- `summary.json` and `summary.md` (for people):
  - counts and bytes per extension, kind and class (and version)
  - archives per set
  - unresolved symbol hashes
  - shadowed-file report
  - errors

Output is deterministic: the same input gives byte-identical files, so catalogs can be diffed across code changes. The default output root is `$MCSM_DATA`, falling back to `--out`. Everything in practice lives under `/Volumes/external/mcsm-data/`.

`mcsm extract` is selective, using `--glob` and `--winners-only` (the default), and offers `--decrypt-lua`. It writes `<out>/extracted/<season>/<name>` and avoids anything exFAT can't handle (see [storage](../../memory/storage-external-drive.md)).

## 3. Error handling and verification

- **Typed errors.** `TelltaleFormatError(source, offset, message)` carries the archive name and the offset of the problem. There are no bare `Exception`s.
- **Two modes.**
  - *Strict* (library default, `verify`, tests): the first error throws.
  - *Tolerant* (`catalog`, `extract`): each file's error is recorded in its catalog record and the run continues.

  Bugs in our own code are never swallowed. Only `TelltaleFormatError` is caught in tolerant mode.

  I/O failures (missing file, permission denied) are turned into `TelltaleIoError`, a `TelltaleFormatError` subtype, at the `FileByteSource` / `GameInstall.readFile` layer, so tolerant runs record them too. This was amended after the final review.

  In tolerant mode an archive that can't be opened is recorded in `GameVfs.failedArchives` and in the catalog summary's `failedArchives`/`errors`, and the run continues. Resource descriptors stay strict: without them the search order is unknowable.
- **`mcsm verify <installDir>`** runs the self-checks that prove the readers are correct, archive by archive:
  1. Every chunk decrypts and inflates to the expected size.
  2. Every table entry lies within the stream, and no two entries overlap.
  3. Every name hashes back to its stored CRC-64.
  4. Every name is unique within an archive.
  5. Every encrypted Lua decrypts to a recognizable chunk or source.
  6. Every serialized-object header parses, and its sections sum to the file size.

  It prints a per-archive pass/fail table and exits non-zero on any failure.
- **Unknowns are data, not errors.** An unknown magic, container version or symbol is catalogued as `unknown`, with its first bytes, and the run continues.

## 4. Testing

- **TDD per layer** with `package:test`. Unit tests use **synthetic data only**. `test/support/` contains a minimal archive *writer* (NCTT/ZCTT/ECTT, TTA4) that builds fixtures in memory, so every reader is tested by round trip.
- **Known-answer vectors:**
  - CRC-64/ECMA-182 check value (`"123456789"` → `0x6C40DF5F0B497347`)
  - published Blowfish test vectors for the standard cipher
  - for the Telltale variant (if it differs), round-trip tests plus the `gamedata` checks below, which only pass if decryption is exactly right
- **Game-data tests** are tagged `@Tags(['gamedata'])`. They run against `s1/` and `s2/` (or `$MCSM_S1` / `$MCSM_S2`) when present and are skipped otherwise. They assert *invariants*, the same ones `verify` checks, never copyrighted content. No game bytes are ever committed as fixtures.
- **Gates:** `dart analyze` reports nothing, `dart format` is clean, and `dart test` (including `gamedata`) passes.

## Success criteria

1. `mcsm verify` passes for **every** `.ttarch2` in both seasons: S1 has 175 and S2 has 221.
2. 100% of name hashes match `crc64(lowercase(name))`.
3. 100% of encrypted Lua files decrypt to a valid Lua chunk or source.
4. The catalog classifies ≥ 99% of winning files as a known `kind`. Every serialized-object class-table hash is either resolved or listed as unresolved.
5. Override resolution is implemented from the descriptors' actual contents, and the shadowed-file report is produced.
6. All gates in §4 are green.

## Open questions (not blocking)

- ~~Are the scripts source or bytecode?~~ Answered: bytecode, Lua 5.2 with 4-byte floats. Sub-project #4 will need our own decompiler or a transpiler.
- Can modern FMOD (2.x, via `flutter_scene_fmod`) load FMOD Studio 1.06/1.09 banks? This matters for sub-project #2's audio path.
- What is `oo2core_5_win64.dll` used for in S2? The exe imports it, but no shipped archive uses Oodle.
