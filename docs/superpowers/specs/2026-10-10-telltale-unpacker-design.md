# Telltale unpacker and catalog (sub-project 1)

Status: decided 2026-10-09/10; built 2026-10-10 and run on both seasons; every success criterion met (`mcsm verify` passes all 175 S1 and 221 S2 archives).
Still the reader layer under every converter.

## Decision

- A pure-Dart library, `packages/telltale` (no Flutter, no FFI), reads the original data in place, and a CLI, `tools/mcsm`, drives it.
  Why: converters and tools share one reader; nothing is extracted to disk.
- Only offline tooling reads Telltale archives; the runtime reads converted formats only.
- The library stops at the container header and class table; object bodies are the converters' job (sub-project 2).
- Strict readers, tolerant drivers: library calls and `verify` throw on the first format error, `catalog` and `extract` record per-file errors and continue.
- Keys, hashes and container constants come from community reverse engineering as facts, checked against our data (see docs/memory/decisions.md, prior art as reference).
- Alternatives considered:
  - extracting the archives to disk first (no space, and loses the override information);
  - reusing a community extractor (against the own-tooling rule);
  - an async byte API (the consumers are CLI and pipeline tools; sync is simpler and faster).

## Current design

Layers, each depending only on the ones below and tested on its own:

1. **Byte source** (`io/`): file, memory or slice; the only `dart:io` user; synchronous.
2. **Container** (`container/`): NCTT / ZCTT / ECTT into one seekable stream; chunks are decrypted (Telltale's modified Blowfish) and inflated on read, with an LRU chunk cache.
3. **Archive** (`archive/`): the TTA4 table; lookup by CRC-64/ECMA-182 of the lower-cased name (binary search, entries are sorted).
4. **VFS** (`vfs/`): mounts a season's archives from the `_resdesc_50_*.lua` descriptors, resolves overrides by priority, and takes an explicit enabled-set selection (an episode profile since the slice work, so a scene sees the copies the exe would).
5. **Typed readers**: encrypted Lua (`lua/`), serialized-object headers and the class table with a hash → name symbol table (`meta/`), content sniffing (`sniff/`).
6. **CLI** (`tools/mcsm`): `info`, `ls`, `cat`, `extract`, `catalog`, `verify` (later also `json`, `convert`, `slice`).

Other parts of `packages/telltale` (`assets/`, `props/`, `meta/types/`) were added by sub-project 2.

Facts settled by this work (details in the formats docs):

- Container and TTA4 layouts, chunk transforms and the season keys: docs/formats/telltale/archives.md.
- Descriptor and override rules, including the one S2 bytecode descriptor read by a small Lua 5.2 loader: docs/formats/telltale/resdesc.md.
- Every S1 meta file is MSV5; S2 is MSV6 except some `.vers` files: docs/formats/telltale/archives.md.
- Scripts are Lua 5.2 bytecode with 4-byte float numbers (sub-project 4 runs them on our own VM).
- Archived `.wav` files are FSB5; S1 voice is MPEG, S2 voice Vorbis: docs/formats/telltale/audio.md.
- S2's exe imports Oodle, but no shipped archive uses it [LOCAL].
- Unresolved symbol hashes are reported, never guessed.

Outputs:

- `mcsm catalog` writes `$MCSM_DATA/catalog/<season>/`: `files.jsonl` (one record per copy, with archive, set, priority, winner, kind and class table), `summary.json` and `summary.md`; deterministic, so catalogs diff across code changes.
- `mcsm extract` is selective (`--glob`, winners only by default, `--decrypt-lua`).
- `mcsm verify <install>` checks per archive: chunk sizes, table bounds and overlaps, name hashes, unique names, Lua decryption, meta header section sums; non-zero exit on any failure.

Errors:

- `TelltaleFormatError(source, offset, message)` for format problems; I/O failures become its subtype `TelltaleIoError`, so tolerant runs record them too.
- Tolerant mode catches only these; bugs in our own code are never swallowed.
- An archive that cannot be opened is listed in the summary's failed archives; resource descriptors stay strict, since the search order depends on them.
- Unknown magics, versions and symbols are catalogued as `unknown`, not errors.

Testing:

- Unit tests on synthetic data from an in-memory archive writer in the test support, so every reader is tested by round trip.
- Known-answer vectors for CRC-64 and Blowfish.
- Game-data tests tagged `gamedata` assert the `verify` invariants against `s1/` and `s2/` when present and skip otherwise; no game bytes are committed.

## Links

- Area overview: docs/areas/pipeline.md
- Formats: docs/formats/telltale/archives.md, docs/formats/telltale/lua.md, docs/formats/telltale/resdesc.md
- Code: packages/telltale, tools/mcsm
