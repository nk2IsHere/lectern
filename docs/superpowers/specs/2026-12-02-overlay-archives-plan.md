# Overlays packed into archives: the plan

Status: A1 to A6 done, A7 to A9 next (2026-12-02), for the [design](2026-12-02-overlay-archives-design.md). Each step is landed on its own
through the gate of its repository and leaves the game playable from folders. The steps that change prismarine are
landed there first. mcsm then moves its pin to them (`dart tools/pin.dart`). An agent works across both repositories
with `dart tools/pin.dart link <checkout>` until then.

The slicer, the cook and the game tools write either form, chosen with `--into=archive|folder`, the archive by default
(the owner, 2026-12-02). `game pack` and `game unpack` convert an overlay between the forms at any time; pack also folds
loose edits back. Nothing reads an archive in the live game folder before step A8: the folders stay unpacked until the
coordinator packs them. Every step until then proves itself on packed copies in an agent's own folder.

## A1, the archive package in prismarine

`packages/prismarine_archive`: a Rust crate in `native/` built by the package's hook through `prismarine_cargo`,
and its Dart binding. Dependencies, pinned in `Cargo.toml` and `Cargo.lock` with their licences in its comments and in
the package's README: `zip` `=9.7.3` (MIT; default features off, `zstd`, `deflate-flate2-zlib-rs` and `time` on), the
`zstd` 0.14.5 that it uses (BSD-3, building libzstd from source) and `time` 0.3 for the entries' times in UTC.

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
- The writer makes a new archive at `<out>.new` and takes entries from any isolate of the process by its handle:
  a file on disk, bytes, or an entry of an open archive copied raw (`raw_copy_file`). New entries are compressed with
  zstd at the given level on a pool of threads (`ZipFileBuilder`), stored when zstd saves under a tenth or when the
  caller asks, and appended as each one is ready (`add_prepared_file`) with its time. Finishing renames the archive
  over `<out>`. The slicer's entries therefore come in the order of its work.
- The rewrite writes an archive again in a given order: each kept entry copied raw, each new or replaced entry
  compressed, a removed path left out. The cook and `game pack` use it for the order of first need.
- Errors come back as one message per failed call with the path and the entry: an archive that is not a zip, a
  missing entry, a method the crate does not read, a CRC that does not match.
- Dart: `Archive.open(path)`, `find(name)`, `entry(i)`, `read(i)`, `range(i, start, length)`, `readMany(entries)`,
  `names`, `ArchiveWriter` (`add`, `addBytes`, `copy`, `finish`) and `rewriteArchive(out, entries, level:)`.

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

Every caller moves from a path to `GameFile`. Before the step `sliceFile` had 143 calls in 83 files (49 of them in
tests), `sliceListing` 72 calls in 43 files (21 in tests), `slicePaths` 8, `sliceFileByCase` 1 and `mappedFile` 3. A
path joined by hand under an overlay (`File('$slice/manifest.json')`, `'$cooked/<scene>/cooked.json'`) is a caller
too. One commit per package, each with its tests.

`GameFile` reads into the Dart heap: the bytes of an archive's read are native memory that is freed when the reading
isolate ends, and a one-shot worker's result would lose them. `sibling` finds a file beside another in the same
overlay (a clip's sidecar, a mesh's texture sidecar, an Enlighten scene's blobs), `sliceFiles` lists a folder's files,
`sliceHasFolder` and `sliceSpelling` replace the folder checks and the case lookups, and `overlayGameFile` reads an
overlay's own file. `packOverlay` and `unpackOverlay` (A4's core) are in `mcsm_paths`, so every package's tests run
on packed fixtures.

1. Done: `mcsm_chore` (the slice index, the clip and chore readers, their worker loads) and `mappedFile`, which maps a
   stored entry of an archive from the 64 KB step below its data on macOS and Linux; Windows reads it into the heap.
   The index's tests run on a folder and on a packed slice.
2. Done: `mcsm_game` (the session's boot, records, flows, scripts, the preloader and the schedule, its tests and the
   episode check) and `mcsm_enlighten`: a scene opens from its manifest's `GameFile` and the files it lists, which the
   Rust side takes in memory (`mcsm_enl_open_files`) in place of a folder path. A test opens an Enlighten scene
   packed in an archive and compares its solve with the folder's.
3. Done for the slice's files: `mcsm_look` and `mcsm_look_scene` (textures, meshes and their heads, materials and
   their sidecars, probes, fonts, particles, the S1 shipped mips). `Assets.readAhead` reads an archive's queued
   entries on a worker isolate in batches of one archive (up to 32 MB a batch within its 192 MB), through
   `Archive.readMany`: a scene's entries lie together in the archive's order of first need, and neighbours in the file
   come in one read. A file on disk is read by dart:io's threads as before. The streaming design's worker group
   (its step 6) takes these batches over when it exists. A mesh head read ahead by `SliceAssets` reads an archive's
   entry on its own isolate: a head is the first chunk of a GLB.
4. Done: the cooked root and the programs. `prismarine_frame`'s `FileSource` (bytes, bytes off the isolate, a reader
   that goes to a worker, listings of folders and files) with `FolderSource` and `pulledSource`, and
   `prismarine_render`'s `ArchiveSource` over a folder of an open archive, landed in prismarine first. `Pulled` reads
   its scenes' `cooked.json`, pools and texture arrays (`RenderAssets.atSource`) through it. mcsm gives it
   `OverlaySource`, an overlay's own files of either form through `overlayGameFile` and `overlayEntries`:
   `ShaderIndex.load` (an episode's `shaders/` and `cooked/shaders/`), `Assets`' shards, merged forms and texture
   arrays, the S1 programs of `LookPasses` and the player's `slicePulledSource`.
5. Done: audio. `prismarine_audio_out` keeps one table of the process that maps a sound's path to a range of another
   file (`mapSoundRange`): its decoders, cache, stream feeder and native engine read every sound through it, at a
   position of the file, and `soundExists` looks in it; a test decodes stored entries of a real archive. That change
   is landed in prismarine first. `mcsm_audio` reads the events, symbols, banks and ambiences through `GameFile` and
   names banks and voices by `sliceDiskPath`, the path a file has in its overlay's folder; `diskGameFile` reads by
   such a path in either form. `mcsm_audio_out`'s `mapSliceAudio` maps a packed overlay's stored audio entries to
   their paths before the engine, the samples or the sim's prefetch read them.
6. Done: the player, the UI mod, D1's check and the record cooks (agents, symbols, branches, schedule; the
   treehouse's come out byte-identical), the scene and program cooks with A5 and the game folder tools with A6.

A path that bypasses the lookup is found by running on a packed copy whose overlay folders hold only `metadata.yml`
and the archive: such a read fails. The check of each commit is the package's tests and the D1 seed fingerprint
(`route_bench seed --until=40 --fingerprint`) against the D1 reference's, on the folder form; at the end of A3: D1 and
the route fingerprints unchanged on the folder form, then the same on a packed copy of the treehouse and of Ep201.

The alloc lint stays: a read of a file is cold work (`// alloc-cold:`), as the reads it replaces are.

## A4, pack, unpack and mark

Done: `game_pack.dart` and `game_pack_command.dart`; the order of first need is `needOrder`, and an episode's
scenes take its schedule's scene order. Pack writes two archives, `<overlay>.zip` and `cooked.zip` (everything under
`cooked/`), and leaves an archive whose entries all stay as they are; `PackedLayer` reads both, a loose file first.
On a copy of the treehouse with the part of `s1` that it reads (21,224 files, 1.43 GB, packed to 581 MB in 18 s),
`pack --check`, D1 and its seed fingerprint equal the folder's; Ep201's overlay packs to 668 MB of data and 506 MB of
cooked data, and its route to 200 s fingerprints equal.

`tools/mcsm`'s `game pack <overlay>… [--check] [--level=<n>]`, `game unpack <overlay>… [<path>…]` and
`game mark <episode>… --at=<commit> --step=<text>`, in a new `game_pack.dart` beside the other game commands.

- The order of first need, one function that the cook uses too: an episode's from its `cooked/schedule.json` as the
  design gives it, a season's from its episodes' schedules in order, by path for an overlay without schedules.
- The stored kinds: audio (`audio/`) and the records that `mappedFile` maps.
- Pack folds the loose files through the rewrite: a loose file replaces the entry, an entry of a removed path is
  left out, the rest is copied raw. Pack refuses two paths that differ only in case.
- `--check` reads every entry through `Archive` and compares it with the folder copy it came from, when one exists,
  else checks its CRC.
- `mark` adds a provenance step to `metadata.yml` and nothing else.

Checks: the treehouse and Ep201 with `s2` packed in an agent's copy of the game folder; `pack --check`; D1 on the
packed treehouse equal to the folder form's; a route replay of Ep201 to the treasure room with equal fingerprints and
plan digests; an unpack of one file read over the archive; a pack of that loose file folded back.

## A5, the slicer and the cook write either form

Done. `--into=archive|folder` on `mcsm slice` and `mcsm cook`, the archive by default for the slicer. A cook keeps the
slice's form unless `--into` is given.

- The slicer's one write (`SliceRun.write`) adds each file to `OverlayWriter` of `mcsm_paths`, the slice's archive
  `<out>/slices/<name>/<name>.zip`, compressed on the slicer's thread and appended at once, audio stored. The files a
  later phase reads or writes again stay loose until the slice command finishes the archive (`sliceStaged`): the
  meshes, rigs and materials (the streams, the materials and the drawable passes read them), `shaders/` (impellerc
  reads it and writes the bundles), `scripts/` (unluac reads the bytecode) and the top-level records. They go in at
  the end, the manifest last. A file written again after it went in stays loose and is folded in by a raw copy of
  the archive. The symbols' names come from the records and flows as they are written, in the path order that the
  listing gave. `--only` writes a folder.
- The cook reads its inputs through `GameFile`. A step that reads a folder by path gets one on disk: the arrays' cook
  a folder of the textures written from the archive, the programs' cook the four pulled effects of `shaders/programs`
  (`ownFolderOnDisk`). It writes its files loose into the slice, then `foldCook` puts them into the archives once:
  `cooked.zip` written again in the order of first need with the entries that stay copied raw, the old programs,
  bundles and pools of a step that writes them anew left out. The data archive is written again only when the cook
  wrote into it, S1's plain programs.
- `--into=folder` writes as before. The tests' fixtures stay folders, and a test slices and cooks a fake install
  both ways and compares every file.

On the treehouse, at e834d8a6 (`--views`, cooked with `--agents --symbols --branches --schedule`, then
`--programs`): the folder form is byte-identical to the base commit's (`diff -r`, 22,051 files, 1.5 GB). The
archive form is 584 MB of data and 26 MB of cooked data; `game unpack` of it equals the folder form file by file. Its
two archives hold the entries in the order that `game pack` gives a packed copy of the folder form. The order of
first need takes a folder's files by path, where it took the listing's order.

## A6, take, balance, update and the other game tools on both forms

Done. `--into=archive|folder` on `take`, `update` and `remake`. An episode keeps its form unless `--into` is given; a
new season is sliced into folders, built and packed.

- `take` reads a slice of either form. Into an archive it writes the episode's overlay with `writeOverlayArchives` in
  the order of first need: the entries that differ from what lies beneath (sizes and CRCs compared first, then the
  bytes) copied raw from a packed slice, a folder slice's files compressed, the manifest and asset list as bytes with
  the manifest's time. Into a folder, a packed slice's entries are written out with their times.
- `balance` gives a packed season its new versions as loose files. Its archive is written again only when a version
  leaves a path out. A packed episode's archive is written again without the copies it drops and with those it keeps.
  The check that every episode reads the same bytes before and after stays.
- `update` and `remake` slice and cook in the episode's form. `update --check` reads a packed overlay's times from its
  index, in two-second steps. The records' cook and `tidy` fold their files into a packed episode.
- `copy` writes a packed view out. `check` reads every file through `GameFile`. `mods` checks a packed mod by its
  archives' paths and finds a module's shipped script in a packed season. The About page lists a packed overlay with
  its count of loose files.

Checks: the tools' tests on packed and folder fixtures (take into an archive over a packed season and back into a
folder, copy, staleness, balance, mods); on a game folder of the treehouse in an agent's copy: a game folder built
from the treehouse's folder slice (`build`, `check` the same), then `pack s1 adv_forestTreehouse --check` (`check`
the same), a `take` of the packed slice (the episode stays packed), of the folder slice `--into=folder` and again
`--into=archive` (`check` the same after each), `copy` (22,052 files), `balance --dry-run` and `balance` (nothing to
move with one episode), `update --check` current, then marked at an older commit, stale, and `update` making it again
from the install into its packed form (slice, cook, take and balance), `check` the same and `update --check`
current. Ep201 was not remade: the treehouse covers every path of these tools but S2's shader bundles and the
preload schedule's scenes.

## A7, the player's measurements

A first warm check on the Mac (load 5–19), Ep201's route replayed to 200 s with its own overlay packed over `s2` as a
folder, two runs each: the recap's first hold 2,728–3,156 ms on the folder and 2,739–2,908 packed, the treasure room's
830–872 and 884–929, the later two 4,428–4,586 and 4,261–4,632, then 2,664–2,754 and 2,644–2,680. The holds are within
their spread. Cold reads and the spinning disk are not measured yet.

As the design's step 6. On the workstation: Ep201 from a new game with the page cache of the copies dropped, folder
against packed: the first switch's hold and the bytes read. On the Mac: the same start and the footprint over the
Ep205 route. The streaming design's holds stay within their spread. The results go to the design's "Cold reads" and
to [perf](../../areas/perf.md).

## A8, the live folders packed

The coordinator packs the live folders on the Mac and on the workstation, after a `df` (the packed folder is about
23.5 GB beside the 65 GB folder while it is written; each overlay is packed and checked before the next):

```sh
mcsm game pack s1 s2 ep101 ep102 ep103 ep104 ep105 ep106 ep107 ep108 adv_forestTreehouse \
  ep201 ep202 ep203 ep204 ep205 adv_orderHallTreasureRoom201 --check
```

Pack deletes an overlay's folded loose files after its check. The gate and D1 then run on the packed form, with D1
byte-identical to its reference. `state.md`'s "Live data" and pipeline.md's "The game folder" say that the folders
are packed.

## A9, the corpus

One corpus run at the end, on the packed folder, against its baseline, after every change above.

## Order

A1 first. A2 needs A1 pinned. A3's steps follow A2 in order; its audio step needs `prismarine_audio_out`'s range
reads pinned. A4 follows A3. A5 and A6 follow A4 in order. A7 may run beside A5. A8 follows A6 and A7. A9 is last.
