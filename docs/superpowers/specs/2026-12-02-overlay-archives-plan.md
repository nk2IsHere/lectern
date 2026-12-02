# Overlays packed into archives: the plan

Status: plan (2026-12-02), for the [design](2026-12-02-overlay-archives-design.md). Each step is landed on its own
through the gate of its repository and leaves the game playable from folders. The steps that change prismarine are
landed there first. mcsm then moves its pin to them (`dart tools/pin.dart`). An agent works across both repositories
with `dart tools/pin.dart link <checkout>` until then.

Nothing reads an archive in the live game folder before step A7: the folders stay unpacked until the coordinator
packs them. Every step until then proves itself on packed copies in an agent's own folder.

## A1, the archive package in prismarine

`packages/prismarine_archive`: a Rust crate in `native/` built by the package's hook through `prismarine_cargo`,
and its Dart binding. Dependencies, pinned in `Cargo.toml` with their licences in its comments and in the package's
README: `zip` `=9.7.3` (MIT; default features off, `zstd` and `deflate-flate2-zlib-rs` on) and `zstd` `=0.14.5`
(BSD-3 or MIT, the zip crate's own version).

- The open archives are a process-wide table in the library. An archive opens once per path. Its handle is a
  number, valid in every isolate and isolate group of the process. Opening reads the central directory through
  `ZipArchive::new` and keeps the crate's metadata. It builds the table of lower-cased name hashes (FNV-1a over the
  UTF-8 bytes, 64 bits) sorted with their entry numbers. Two names that differ only in case fail the open.
- Each entry gives its size, packed size, method, CRC, its time in seconds since 1970 (UTC, from the central
  directory's date and time) and the offset and length of its data when it is stored.
- Reads: an entry whole, a range of an entry and a batch of entries read in runs (sorted by offset, gaps under
  256 KB joined, one read a run, the crate reading each entry from the run's buffer). A read is a read at a position
  of the archive's one file handle, through Rust's `FileExt`. The bytes come back in memory of the library that
  Dart views as a `Uint8List` with a finalizer that frees it.
- The names come back as one byte array in entry order, for listings.
- The writer takes an ordered list of entries. Each one is a file on disk, bytes, or an entry of an open archive
  that is copied raw (`raw_copy_file`). New entries are compressed with zstd at the given level on a pool of threads
  (`ZipFileBuilder`), stored when zstd saves under a tenth or when the caller asks, then appended in the list's order
  (`add_prepared_file`) with the file's time. The writer writes to `<out>.new` and renames it over `<out>` at the end.
- Errors come back as one message per failed call with the path and the entry: an archive that is not a zip, a
  missing entry, a method the crate does not read, a CRC that does not match.
- Dart: `Archive.open(path)`, `find(name)`, `entry(i)`, `read(i)`, `range(i, start, length)`, `readMany(entries)`,
  `names` and `packArchive(out, entries, level:)`.

Checks: `cargo test` and clippy with undocumented `unsafe` denied; Miri over the unit tests that touch no C (the zstd
library is C); Dart tests that write archives, read every entry back by name in any case and by range, copy entries
raw into a second archive with the same bytes and times, read a deflated zip that Python's `zipfile` wrote and open
the crate's archives in Python 3.14's `zipfile` with `testzip`; an archive of 196,004 entries (zip64 by count) and
one over 4 GB written to the scratch folder (zip64 by offset), with the index's memory and open time recorded in the
area page. The library builds for macOS (arm64 and x86_64), Linux (x64 and arm64) and Windows (x64 and arm64): the
Mac, the workstation's container and the Windows build VM. prismarine's gate. A new area page,
`docs/areas/archive.md`.

## A2, the reader in mcsm_paths

- `GameFile`, a file of the game folder: a path in a folder overlay, or an archive's handle and an entry. It crosses
  isolates and isolate groups as numbers and a string. `bytes()`, `range(start, length)`, `length`, `modified`, and
  for a stored entry `storedRange` (the archive's path, the data's offset and length).
- `SliceOverlays` mounts a folder that holds `<name>.zip` as a packed layer: the archive opened, its loose files
  listed once. A lookup in a packed layer finds a loose file first, then the archive's entry, without case.
- `sliceGameFile(slice, rel)` gives the `GameFile` or null. `sliceListing` and `slicePaths` give entries of both
  forms, each with its `GameFile`; a packed layer lists from the archive's names and its loose files.
- `sliceFile` and `sliceFolders` keep working on folder layers. On a path in a packed layer they fail with the path
  and the fix (use `sliceGameFile`).

Checks: tests in `packages/mcsm_paths` over a small overlay stack (a season, an episode with its asset list, a mod on
top) in both forms: every file's bytes, ranges, times and the listings equal; a loose file over an archive's entry;
a name in another case; `sliceFile` failing on a packed layer. The mcsm gate on the folder form.

## A3, the callers

Every caller moves from a path to `GameFile`. Today `sliceFile` has 143 calls in 83 files (49 of them in tests),
`sliceListing` 72 calls in 43 files (21 in tests), `slicePaths` 8, `sliceFileByCase` 1 and `mappedFile` 3. Outside
the tests they are in `mcsm_game` (25 files), `mcsm_look` (13), `tools/mcsm` (9), the player (6), `mcsm_audio` (5),
`mcsm_chore` (4), `mcsm_audio_out` (3), `mcsm_look_scene` and `mcsm_enlighten` (1 each). One commit per package,
each with its tests, in this order:

1. `mcsm_chore` (the slice index, the clip and chore readers) and `mappedFile`: a stored entry of a packed layer is
   mapped from the page below its data, on macOS and Linux; Windows reads it into the heap as today.
2. `mcsm_game` (the session's boot, records, flows, scripts, saves' slice reads, the preloader and the schedule).
3. `mcsm_look`, `mcsm_look_scene` and `mcsm_enlighten`: textures, meshes and their heads (`readGlbHead` reads a range),
   materials, pools, shader bundles, probes and Enlighten data. The streaming reads (`Assets.readAhead`,
   `MeshStreams`) read through `readMany` where they read a scene's batch.
4. Audio: `mcsm_audio` reads banks and events through `GameFile`. prismarine's `prismarine_audio_out` gets a source
   with a range: its decoder and its stream feeder read `(path, offset, length)` with a read at a position in place of
   `std::fs::read(path)`, with a test against a stored entry of a real archive. That change is landed in prismarine first.
   `mcsm_audio_out` passes each voice file's `storedRange`.
5. The player and `tools/mcsm`'s readers (cook, verify, catalog).

A path that bypasses the lookup (`File('$slice/…')`, a folder joined by hand) is found by running on a packed copy
whose overlay folders hold only `metadata.yml` and the archive: such a read fails. The check of each commit is the
package's tests and the gate on the folder form; at the end of A3: D1 and the route fingerprints unchanged on the
folder form, then the same on a packed copy of the treehouse and of Ep201 made with A4's tool.

The alloc lint stays: a read of a file is cold work (`// alloc-cold:`), as the reads it replaces are.

## A4, pack, unpack and mark

`tools/mcsm`'s `game pack <overlay>… [--check] [--level=<n>]`, `game unpack <overlay>… [<path>…]` and
`game mark <episode>… --at=<commit> --step=<text>`, in a new `game_pack.dart` beside the other game commands.

- The order of first need from the episodes' `cooked/schedule.json` as the design gives it. A season's order follows
  its episodes' schedules in order. An overlay without schedules packs by path.
- The stored kinds: audio (`audio/`) and the records that `mappedFile` maps.
- Pack folds the loose files: a loose file replaces the entry, an entry of a removed path is left out, the rest is
  copied raw. Pack refuses two paths that differ only in case.
- `--check` reads every entry through `Archive` and compares it with the folder copy it came from, when one exists,
  else checks its CRC.
- `mark` adds a provenance step to `metadata.yml` and nothing else.

Checks: the treehouse and Ep201 with `s2` packed in an agent's copy of the game folder; `pack --check`; D1 on the
packed treehouse equal to the folder form's; a route replay of Ep201 to the treasure room with equal fingerprints and
plan digests; an unpack of one file read over the archive; a pack of that loose file folded back.

## A5, the other game tools on packed overlays

`take`, `balance`, `update`, `remake`, `copy`, `check`, `mods` and the About page.

- `take` writes the new overlay as a folder and packs it when the overlay it replaces was packed.
- `balance` writes a season's new versions as loose files over its archive and removes an episode's version from its
  archive. The season is packed again at the end of `update`. The check that every episode reads the same bytes
  before and after stays.
- `update --check` reads a packed overlay's times from its index, in two-second steps.
- `copy` extracts an episode's whole view. `check` reads every file through the lookup. `mods` checks a packed mod by
  its archive's paths. The About page lists a packed overlay with its count of loose files.

Checks: on a packed copy, a change that makes an episode stale and `update` making it again; `balance --dry-run` and
a balance with its byte check; `check` over both forms.

## A6, the player's measurements

As the design's step 6. On the workstation: Ep201 from a new game with the page cache of the copies dropped, folder
against packed: the first switch's hold and the bytes read. On the Mac: the same start and the footprint over the
Ep205 route. The streaming design's holds stay within their spread. The results go to the design's "Cold reads" and
to [perf](../../areas/perf.md).

## A7, the live folders packed

The coordinator packs the live folders on the Mac and on the workstation, after a `df` (the packed folder is about
23.5 GB beside the 65 GB folder while it is written; each overlay is packed and checked before the next):

```sh
mcsm game pack s1 s2 ep101 ep102 ep103 ep104 ep105 ep106 ep107 ep108 adv_forestTreehouse \
  ep201 ep202 ep203 ep204 ep205 adv_orderHallTreasureRoom201 --check
```

Pack deletes an overlay's folded loose files after its check. The gate and D1 then run on the packed form, with D1
byte-identical to its reference. `state.md`'s "Live data" and pipeline.md's "The game folder" say that the folders
are packed.

## A8, the corpus

One corpus run at the end, on the packed folder, against its baseline, after every change above.

## Order

A1 first. A2 needs A1 pinned. A3's steps follow A2 in order; its audio step needs `prismarine_audio_out`'s range
reads pinned. A4 follows A3. A5 and A6 follow A4 and may run side by side. A7 follows A5 and A6. A8 is last.
