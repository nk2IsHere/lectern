# Overlays packed into archives

## Goal

Each overlay of the game folder can be packed into one zip archive. Packed is the default form of a shipped game
and of the live game folders, as the goal "Overlays packed into archives" in [goals](../../memory/goals.md) asks.
CryEngine's `.pak` files are the model: zip archives that the engine mounts, with loose files beside them for
development. The lookup reads through an archive as it reads a folder today. A folder stays a full overlay for
development, edits and mods.

The work changes how files are stored and read, not what they hold. Every file reads the same bytes packed and
unpacked. Routes, fingerprints, plans and D1 stay byte-identical between the two forms.

The streaming design ([spec](2026-12-01-streaming-design.md) "File access") already reads through one reader that
gives bytes or a byte range of a game path. This design is that reader's archive side. The steps of
its plan are done; the results are in [perf](../../areas/perf.md) and [pipeline](../../areas/pipeline.md).

## Decisions

The owner decided these on 2026-12-02.

- The container is zip with zstd compression (zip's method 93). An entry that zstd does not shrink by at least a
  tenth is stored.
- Each overlay has two archives: `<overlay>.zip` with its converted files and `cooked.zip` with its cooked data
  (everything under `cooked/`). The overlay stays a folder that holds `metadata.yml`, the two archives and loose
  files that override the archives' entries. A recook rewrites `cooked.zip` alone (the owner, 2026-12-02).
- The extension is `.zip`. Loose files are read over the archive in every build.
- Mods stay folders. The reader accepts a packed mod.
- The live game folders on the Mac and the workstation are packed. The gate and D1 then run on the packed form.
- The slicer, the cook and the game tools write either form, chosen with `--into=archive|folder`. The archive is the
  default: an episode is sliced straight into its archive. `mcsm game pack` and `mcsm game unpack` convert an
  existing overlay between the two forms at any time.
- No zip container code of our own. The Rust crates `zip` and `zstd` do the format and the compression behind a
  prismarine package, built like the other Rust packages for the six targets. A part of the first design that these
  crates do not give is dropped or made simpler (below, "Libraries").

## The game folder today

All numbers are of the live folder `$MCSM_DATA/converted/game/` on the Mac, read only (2026-12-02).

| Overlay | Files | Under 16 KB | GB |
|---|---|---|---|
| `s1` | 196,004 | 127,713 | 14.6 |
| `s2` | 140,860 | 73,352 | 29.3 |
| S1's episodes and the treehouse, each | 829–7,102 | 654–4,675 | 0.1–1.4 |
| S2's episodes and the treasure room, each | 28,687–57,503 | 24,474–48,493 | 0.7–3.0 |
| All 17 overlays | 648,173 | 452,606 | 65.0 |

An S2 episode's own overlay is mostly its programs: Ep201 holds 45,440 files, 33,594 of them in `shaders/` and
10,674 in `cooked/`. Ep201's whole view (its own files and the files of `s2` that its asset list holds) is 99,575
files and 11.9 GB.

Ep201's preload schedule (`cooked/schedule.json`) lists 17,965 files of 6.28 GB: 2,218 textures (4.41 GB), 8,405
meshes (1.12 GB), 3,023 records (0.56 GB), 3,891 clips (0.19 GB) and a few hundred skeletons and clip sidecars. The
median file is 24 KB and 13,313 files are under 64 KB. Of the files that its scenes' packages list, 91 % are in the
season's overlay (17,561 of 19,198 scene reads).

The textures are KTX2 without supercompression: S2's are BC3 (12.0 of 13.8 GB), BC1 and RGBA8, S1's BC1, BC3 and
BGRA8. S1's cooked texture arrays are mostly RGBA8 (2.7 of 4.4 GB). The cooked geometry pools (`pool_<n>.glb.gz`)
and the shader bundles (`*.gz`) are gzip files of their own.

## The layout

An overlay stays a folder of the game folder with its `metadata.yml`. A packed overlay holds its files in two
archives in that folder, at the paths the files have in a folder overlay: `<overlay>/cooked.zip` holds every path
under `cooked/` (the scenes' pools and texture arrays, the pulled programs, the records and the schedule) and
`<overlay>/<overlay>.zip` holds the rest. Either may be missing: a season has no cooked data.

```
converted/game/
  s2/          metadata.yml, s2.zip
  ep201/       metadata.yml, ep201.zip, cooked.zip, meshes/obj_x.glb (a loose file, read over the archives')
  ep202/       metadata.yml and its files (a folder overlay)
  ui.yml       a pointer to mods/ui/, a folder overlay
```

- `metadata.yml` stays outside the archive. Tools that record a step (`take`, `mark`) rewrite only that file. The
  About page and `game update --check` read it as today.
- Loose files in a packed overlay's folder are read over the archives' entries at the same path. An edit, a fix or
  a new file is a loose file. `mcsm game pack` folds them into the archives.
- A cook rewrites `cooked.zip` and leaves the data archive as it is: Ep201's are 668 MB of data and 506 MB of cooked
  data. Each archive is in the order of first need, the scenes' cooked folders in the schedule's scene order too. A
  path under `cooked/` is looked up in `cooked.zip`, then in the data archive, so an overlay packed whole into one
  archive still reads.
- Packed and folder overlays mix freely in one stack: a folder mod over a packed episode over a packed season.
- Mods stay folders. The repository's mods (`mods/ui`, `mods/hdr`) are in git as our own files. The reader accepts a
  packed mod in the same form as any overlay, for the runtime mods that a player adds later. A player's zip tool
  writes deflated entries, which the reader reads too.
- A season's archive is large (`s2` about 14.6 GB packed) and needs zip64, which APFS, NTFS, ext4 and exFAT hold;
  FAT32 does not hold a file over 4 GB. A split into parts is left out until a target needs it.

CryEngine reads paks the same way ([CryPak][crypak]). Its paks are zip files. A loose file is preferred over a pak's
in development. A patch pak added later is preferred over older ones. Its shipped builds prefer the pak against
cheating. The port is offline with mods as overlays. Loose files win in every build here.
CryEngine's per-level cache paks, one per asset type (`cgf.pak`, `dds0.pak`, `xml.pak` …) built from recorded
resource lists, were dropped from packaged builds in 3.6.7: they were made for optical discs
([LevelCache][levelcache], [resource lists][reslists]).
Archives per kind are left out here for the same reason: a scene's meshes, textures and records are read together.

## Libraries

The archive code is the Rust crates `zip` 9.7.3 ([zip2](https://github.com/zip-rs/zip2), MIT) and `zstd` 0.14.5
(BSD-3, the bindings of the C library `libzstd`, built from the source that the `zstd-sys` crate ships). They
go into a new prismarine package, `prismarine_archive`, whose build hook builds them through `prismarine_cargo` with
the Dart binding beside them. `zip` 9.7.3 is the last release that builds with the project's Rust 1.88. Its default
features are turned off: the package enables `zstd` and `deflate-flate2-zlib-rs` (a Rust port of zlib) for the
deflated entries of a player's zip. Encryption, bzip2, LZMA and the other methods are left out.

The crate gives what the first design wanted, with these exceptions.

| Need | From the crate | Glue of ours |
|---|---|---|
| The central directory read once | `ZipArchive::new`, its metadata shared by `Arc` (`metadata`, `unsafe_new_with_metadata`) | One open archive per path per process |
| A lookup without case | `index_for_name` matches the exact name | A sorted table of lower-cased name hashes to entry numbers |
| An entry's bytes, a range of them | `by_index` (decodes and checks the CRC), `by_index_seek` (a stored entry) | A reader that reads at a position, with no shared cursor |
| Entries read in runs | An archive over any reader that seeks | A reader over a buffer that holds a run of the archive |
| zstd, stored, deflate | Methods 93, 0 and 8 | The choice to store an entry that saves under a tenth |
| Raw copy of an unchanged entry | `raw_copy_file`, which keeps its timestamp field | – |
| Entries in a chosen order | Entries are written in the order they are added | – |
| Packing on several cores | `ZipFileBuilder` compresses on any thread, `add_prepared_file` appends | A pool of threads and a window that keeps the order |
| zip64 | Written when the entries pass 65,535 or the offsets 4 GB | – |
| Times | The central directory's date and time, two-second steps; the extended timestamp field on write | – |

Two parts of the first design are dropped.

- **Alignment.** The first design padded the local header to start each stored entry's data at a multiple of 64
  bytes. `with_alignment` pads entries written anew, but `raw_copy_file` does not. An archive rewritten from
  copies would lose it. The reader reads entries into buffers. A mapping starts at the page below an entry's
  data. Nothing reads a typed view of more than one byte over an archive's pages. Entries are not aligned.
- **Times in seconds.** The crate reads the central directory's extended timestamp fields but exposes them only on
  an entry opened through its local header, which is a read per entry. The index takes the central directory's
  date and time, which zip stores in two-second steps. The packer writes them in UTC with the extended timestamp
  for other tools. The cook's staleness check compares times of packed entries in two-second steps: a source
  changed within two seconds after its record was cooked reads as current. A slice and its cook are minutes apart.

The index costs more than the first design's 32 bytes an entry: the crate keeps about 250 bytes an entry with its
name. A test archive of 196,004 entries, the count of `s1`, took 48 MB and opened in 185 ms on the Mac. Ep201's
stack (`s2` and `ep201`) needs about 50 MB. The index is native memory, one per process: the isolates and the
streaming design's worker group use the same open archive by its handle.

Few zip tools extract zstd entries. Python 3.14's `zipfile` reads and tests them. macOS's `unzip` (Info-ZIP 6.0)
and its `bsdtar` (libarchive 3.7.4, built without zstd) list them but do not extract them. The port's own
`mcsm game unpack` extracts any entry.

## The archive format

The archive is a standard zip file ([APPNOTE](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT)).

- **Compression per entry.** The packer compresses each file with zstd at level 9 and keeps the compressed form when
  it saves at least 10 %. Otherwise the entry is stored. By the measurements below this stores Ogg and mp3 audio,
  PNG images and the `.gz` pools and bundles. It compresses KTX2 textures, GLB meshes and clips, JSON records,
  scenes, GLSL and Enlighten data. No table of kinds is kept. The packer's caller stores two kinds always: the
  audio that the mixer reads by range and the records that `mappedFile` maps.
- **zip64** for every archive that needs it: `s1` has 196,004 entries, over zip's 65,535. `s2` is over 4 GB.
- **Times** as above: the central directory's date and time in UTC with the extended timestamp field.
- **Names** are UTF-8 paths with `/`, unique without case. The packer refuses two paths that differ only in case, as
  Telltale's names ignore case.
- **Order.** The packer writes the entries in the order of first need (below). The central directory is at the end,
  as in every zip.

## The reader

### Mounting

`SliceOverlays` reads an overlay's folder once. A folder that holds `<name>.zip` is a packed layer. Its loose files
are found by one recursive listing of the folder, which holds only `metadata.yml`, the archive and a few edits when
packed. The layer then answers lookups from memory, with no `stat` per lookup. A folder overlay keeps today's
lookup by path. The episode view (`_EpisodeView`, what an episode holds of its season) applies to both forms.

The archive opens once per process. A lookup is a binary search over the lower-cased name hashes, as `_PathSet` does
today. The names come once from the crate as one byte array for listings. A lookup without case also serves Linux,
where today a missed name lists the folder.

### Files and ranges

`sliceFile` returns a path. Its 97 callers and the 58 callers of `sliceListing`, `sliceFolders` and `slicePaths`
open it with `File`. A path into an archive cannot be opened so. The lookup gains a file handle, `GameFile`, which
the folder and the archive forms both give:

- `bytes()` reads the whole file, decoding a compressed entry;
- `range(start, length)` reads a part, which a stored entry reads in place and a compressed one by decoding from its
  start up to the range's end (the mesh head reader reads only a GLB's first chunk);
- `length`, `exists` and its time;
- for a stored entry, the archive's path, the data offset and the length, which a native reader takes.

Listings give paths with their `GameFile`. Every caller moves to the handle. `sliceFile` keeps working on a folder
overlay and fails loudly on a packed one, with the path asked for and the fix. A packed stack has no hidden
extraction.

Native readers take ranges. The audio mixer's voice folder (`soundDir`) and the stream feeder read a whole file by path
in Rust today (`std::fs::read`). They get the archive's path with the entry's offset and length and read that range.
Audio is always stored. `mappedFile` (the 45 MB manifests that the sim, the UI and the build isolate share) maps a
stored entry's range of the archive in place of the whole file, from the page below the entry's data.

### Workers

Each read is a read at a position of the archive's one handle in the process (`pread` on macOS and Linux, a read
with an offset on Windows, through Rust's `FileExt`). The handle keeps no cursor that two isolates could share. A
compressed entry is decoded on the thread that reads it, in the isolate or worker that asked for it.

An entry that a consumer drops and reads again (`MeshStreams.dropBytes`) pays its decoding again. The run trace
counts these reads.

### Reads, not mappings

The reader reads entries into buffers and does not map the archives, apart from `mappedFile`'s entries. On the Mac a
cold read through a mapping took 5 to 15 times as long as reads into buffers (below): each fault reads a few pages.
The kernel's read-ahead for a mapping is short. Read-ahead advice (`madvise`, `F_RDADVISE` on macOS,
`posix_fadvise` on Linux) differs on each system and Windows has no match for it. The worker group reads the ranges
it needs itself, on all three systems alike.

### Read runs

A batch of needed entries (a scene's files from the schedule) is sorted by offset. Neighbours with gaps under 256 KB
are read in one read. The crate then reads each entry from that buffer, through an archive view over it. The
streaming design's memory budget limits how far ahead the worker reads, not how it reads.

## Order of first need

The packer orders an archive by the schedules of the episodes that read it.

- An episode's archive starts with its boot (`manifest.json`, `assets.json`, `cooked/schedule.json`, the cooked
  records), then each scene in order of first need (the dialog runs' first-use seconds) with its cooked folder (pools,
  texture arrays) and its scheduled files by first use, then its programs, then the rest by path.
- A season's archive takes the episodes in order (Ep201 to Ep205), each one's scheduled files that are not placed yet
  in the same order, then the units that the season keeps whole (an audio bank's folder, an Enlighten scene) by path.
- The order is a choice of the packer and not a format rule. A pack without schedules writes by path.

With `s2` laid out so, from the scenes of each episode's schedule, the season files that a scene's package adds come
in few contiguous runs:

| Episode | Scenes | Season files read | Contiguous runs |
|---|---|---|---|
| Ep201 | 84 | 11,384 | 84 |
| Ep202 | 82 | 7,796 | 435 |
| Ep203 | 78 | 6,997 | 500 |
| Ep204 | 81 | 8,042 | 578 |
| Ep205 | 81 | 8,647 | 892 |

The largest scenes read about 3,000 files in 24–108 runs. A later episode's files that an earlier one placed are
where the earlier one needed them. The scene order in this count is the schedule's order, not the play order. The
packer's order by first-use time is expected to do no worse.

## Cold reads

Two sets of Ep201 were copied out and read in the schedule's order: the start set (the recap's and the treasure
room's scheduled files and cooked folders, 1,431 files, 481 MB) and the small set (all 13,313 scheduled files under
64 KB, 296 MB). Each was read from a folder and from a zip of the set. The zip was read entry by entry and in runs,
and cold from a zip of the entries in shuffled order.

On the workstation's spinning disk the zips were packed with zstd at level 9: the start set to 61 MB, the small set
to 51 MB. A cold read follows a drop of the copies' pages from the page cache (`posix_fadvise`). The reads were made
by the measurement tool in Rust with the two crates, two runs each, in ms, with the machine otherwise idle (load
1.1):

| Set | Folder cold · warm | Zip cold · warm | Zip in runs cold · warm | Zip shuffled cold |
|---|---|---|---|---|
| Start, 1,431 files, 481 MB | 6,474–6,754 · 80–82 | 615–630 · 197 | 747–748 · 228–232 | 921–924 |
| Small, 13,313 files, 296 MB | 3,652–3,668 · 91 | 461–481 · 205–206 | 558–559 · 211–212 | 1,454–1,490 |

- Cold, the zip reads the start set 10 to 11 times as fast as the folder and the small set 8 times. It reads an
  eighth of the bytes and few long ranges.
- Warm, the zip takes 0.2 s for 0.3 to 0.5 GB on one core: the time is the decoding. The streaming design's worker
  group decodes on several threads.
- In runs, the one read of the set comes before the decoding, which then waits. Entry by entry, the kernel's
  read-ahead runs during the decoding. The worker overlaps the next run's read with this run's decoding.
- Shuffled, the zip is 1.5 to 3 times slower cold than in order.
- The folder's cold numbers are a lower bound: the copies' folder entries and inodes stayed cached. The drop needs no
  privileges and covers only file pages.

On the Mac's SSD the same sets were read with Dart from a folder, from a stored zip by position and read, from the
same zip through a mapping and from a zip of the entries in shuffled order. The copies were written with
`F_NOCACHE`, which leaves them out of the page cache: a 256 MB file written so read at 2.8 GB/s the first time and
8.7–11 GB/s after. Times are of two runs each, in ms, while another agent loaded the Mac (load 10–15):

| Set | Folder cold · warm | Zip cold · warm | Zip mapped cold · warm | Zip shuffled cold |
|---|---|---|---|---|
| Start, 1,431 files, 481 MB | 332–427 · 109–156 | 153–155 · 86–102 | 1,080–2,346 · 110–128 | 462–746 |
| Small, 13,313 files, 296 MB | 1,640–2,382 · 343–561 | 101–119 · 87–105 | 555–748 · 48–59 | 2,053–2,274 |

- In order, the stored zip reads the small files 16 to 20 times as fast as the folder cold and 4 to 5 times warm.
  Each folder file costs an open, a read and a close; cold, each one waits for the SSD on its own.
- Shuffled, the zip is as slow cold as the folder. The gain comes from the order, not from one file.

## Size

Each kind was sampled at random over the workstation's copy of the game folder (636,763 files, 64.2 GB; up to 400
files and 80 MB a kind) and packed file by file with the `zstd` crate, as zip packs entries. The share is the packed
size against the full size, with the entries that save under 10 % stored. Decoding is in MB of output a second on one
core of the workstation's Ryzen 7 5800X:

| Kind | GB | Deflate 6 | zstd 3 | zstd 9 | Packing at 9 | Decoding |
|---|---|---|---|---|---|---|
| S2 textures (KTX2) | 13.75 | 0.14 | 0.14 | 0.13 | 215 MB/s | 3,555 MB/s |
| S1 texture arrays (cooked KTX2) | 4.46 | 0.16 | 0.21 | 0.20 | 138 MB/s | 2,174 MB/s |
| S2 texture arrays (cooked KTX2) | 3.13 | 0.26 | 0.19 | 0.16 | 109 MB/s | 2,043 MB/s |
| S1 textures (KTX2) | 1.41 | 0.24 | 0.25 | 0.23 | 128 MB/s | 2,035 MB/s |
| S1 and S2 records (JSON) | 9.26 | 0.05 | 0.04–0.05 | 0.03–0.04 | 280–300 MB/s | 6,738–7,485 MB/s |
| S2 meshes (GLB) | 3.45 | 0.21 | 0.18 | 0.16 | 135 MB/s | 2,120 MB/s |
| S1 meshes (GLB) | 0.85 | 0.21 | 0.24 | 0.22 | 103 MB/s | 1,501 MB/s |
| S1 and S2 clips (GLB) | 5.30 | 0.22–0.35 | 0.21–0.37 | 0.20–0.36 | 112–141 MB/s | 1,725–2,267 MB/s |
| Scenes (`.fscene`) | 0.72 | 0.04 | 0.03 | 0.02 | 315–351 MB/s | 8,296–9,514 MB/s |
| Programs (GLSL sources) | 1.59 | 0.23–0.33 | 0.25–0.35 | 0.23–0.34 | 58–79 MB/s | 917–1,348 MB/s |
| Enlighten and probes (`.bin`) | 1.04 | 0.40–0.52 | 0.41–0.50 | 0.38–0.47 | 69–74 MB/s | 1,226–1,240 MB/s |
| Audio (Ogg, mp3) | 6.35 | 0.95–0.99 | 0.98–1.00 | 0.98–1.00 | | stored |
| PNG images | 4.03 | 0.97–0.98 | 1.00 | 1.00 | | stored |
| Shader bundles (`.gz`) | 3.46 | 0.99 | 1.00 | 1.00 | | stored |
| Geometry pools (`.glb.gz`) | 3.08 | 0.90–0.97 | 0.83–1.00 | 0.83–1.00 | 162 MB/s | 2,356 MB/s |

The deflate column is the first design's sample on the Mac. The decoded BC blocks of S2's textures pack to an eighth.
The JSON records pack to a twenty-fifth. zstd decodes the textures, meshes and clips at 1.5 to 3.6 GB/s a core, where
Dart's zlib inflated them at 0.85 to 1.3 GB/s on the Mac.

| Policy | S1 | S2 | All |
|---|---|---|---|
| Folder (the workstation's copy) | 24.0 GB | 40.1 GB | 64.2 GB |
| zstd 1, stored where it saves under 10 % | 9.6 GB | 15.4 GB | 24.9 GB |
| zstd 3, the same | 9.1 GB | 15.0 GB | 24.1 GB |
| zstd 9, the same | 8.9 GB | 14.6 GB | 23.5 GB |
| Deflate 6, the same (the Mac's folder) | 9.3 GB | 16.0 GB | 25.3 GB |

Level 9 is the packer's level. Levels 6 to 12 packed the large kinds within 1 % of each other on equal samples of
40 MB (the S2 textures 0.108, 0.106 and 0.106). Level 15 packed at most 3 % smaller at a fifth of level 9's speed.
Decoding does not depend on the level. Level 9 packs at 100 to 300 MB/s a core: the compressed kinds, about 47 GB,
are about 5 minutes of one core's work, under a minute on the workstation's 8 cores.

The pools are gzip files of their own at a low level: zstd packs S1's pools to 0.83 of their gzip size. Pools
written plain and compressed by the archive would leave one layer of compression. That is a change of the cook's
output, left for later.

## Making archives

The slicer, the cook, take, update and remake write an overlay in either form, chosen with `--into=archive` (the
default) or `--into=folder`. A folder is written as today. Into an archive, they write the overlay's archive directly.
The archive writer of the package takes entries from any isolate of the tool, compresses them on a pool of threads and
appends each one as it is ready. Its order is then the order of the slicer's work, not of first need.

The order of first need comes from the schedule, which the cook makes from the sliced data (the preload packages and
the slice's outputs). The cook writes `cooked.zip` alone; S1's plain programs, which `cook --programs` writes into the
episode's `shaders/`, go into the data archive. The cook's write is a rewrite of the archive: the entries that it keeps
are copied raw
(`raw_copy_file`, no decoding and no compression), its new records are compressed and the whole archive is written in
the order of first need from the schedule that the same run cooked or that the archive holds. An episode is
sliced into an archive in the slicer's order, then cooked into an archive in need order. The rewrite of
an episode reads and writes its 0.1 to 3 GB once, with no compression of the kept entries.

A step that runs an outside tool on files keeps a staging folder for that tool alone: impellerc reads GLSL and writes
shader bundles and Metal libraries in a temporary folder, whose outputs the step adds to the archive. No other step
of an archive's making writes a folder.

## The tools

Every tool keeps its command line. `--into=archive|folder` is new on slice, cook, take, update and remake, with the
archive as its default. A cook, take or balance of an existing overlay keeps its form unless `--into` is given.
`mcsm game pack`, `mcsm game unpack` and `mcsm game mark` are new.

- **slice** writes `<out>/slices/<name>/<name>.zip` with its manifest and its outputs as entries, or the folder of
  today with `--into=folder`.
- **cook** reads the overlay through the lookup. On a packed overlay it writes the archive again as above, with the
  cooked records in it and the entries in need order. On a folder overlay it writes files as today.
- **take** makes an episode's overlay from a slice of either form. Into an archive, the entries whose content differs
  from the season's (the size and CRC compared first, the bytes when those match) are copied raw into the episode's new
  archive, beside a new `metadata.yml`. The new overlay is swapped in whole.
- **balance** moves versions between a season and its episodes by raw copies: the season's archive is written again
  with the versions most of its episodes hold. Each episode's archive is written without the versions the season took.
  Every episode reads the same bytes before and after, as today's check proves.
- **update** and **remake** work through slice, cook, take and balance. `update --check` reads `metadata.yml` and the
  times. For a packed overlay the times come from the index, in two-second steps.
- **mark** (`mcsm game mark <episode>… --at=<commit> --step=<text>`) adds a provenance step to `metadata.yml` and
  touches no file. It replaces the coordinator's `game-mark.sh` round trip of `copy` and `take`.
- **unpack** writes the archives' entries as loose files (all of them or the paths given). Unpacked whole, it
  deletes the archives. The overlay is then a folder overlay.
- **pack** writes `<overlay>.zip.new` and `cooked.zip.new` from the archives' entries and the loose files: a loose
  file replaces the entry at its path, a removed path is left out, an entry that stays is copied raw. It orders the
  entries by first need, renames each new archive over the old one and deletes the folded loose files. An archive whose
  entries all stay, in the same order, is not written again. A folder overlay is packed whole the same way. It
  folds edits back. It also converts an overlay from a folder to an archive, today's live folders first. `--check` reads
  every entry through the index, checks its CRC and compares its bytes with those of its source file.
- **copy** writes an episode's whole view into a new folder for a tool that writes files: on a packed stack that is
  an extraction, 11.9 GB and 99,575 files for Ep201. A tool that only reads uses the stack in place.
- **check** reads every file through the lookup, packed or not.
- **mods** checks the repository's mods as today. A packed mod is checked by its archive's paths.

A rewrite renames the new archive over the old one. On macOS and Linux a running player keeps reading the old file.
On Windows the rename fails while a player has the archive open. The tool then stops and gives that reason.

## Editing

All assets stay editable, as the goals ask. A packed file is one whole entry of a standard zip at its usual path.

- To edit one file, `mcsm game unpack ep201 meshes/obj_x.glb` writes it loose into `ep201/`, where it is read over
  the archive's. Editing a loose file needs no tool.
- To edit an overlay at large, `mcsm game unpack ep201` turns it into a folder overlay. `mcsm game pack ep201` packs
  it again.
- A mod holds its own files and is not packed.
- The About page lists a packed overlay with its count of loose files.

## Checks

- The package's tests write archives with the crate, read them back and open them with Python 3.14's `zipfile`
  as an independent reader.
- The reader's tests read a small overlay in both forms and compare every file's bytes, listing and time.
- `mcsm game pack --check` on every overlay of the live folder after it is packed.
- The gate's D1 runs on the treehouse packed. D1 stays byte-identical to the folder form. Route fingerprints and
  plan digests stay the same over both forms.
- One corpus run at the end of the work, on the packed folder.
- The live folders on the Mac and the workstation are packed once the reader and the tools are in place. The gate and
  D1 then test the packed form by default. The reader's tests keep the folder form covered.

## Steps

1. `prismarine_archive` in prismarine: the crates behind a Dart binding, the index, entry reads and ranges, reads in
   runs, the writer that takes entries from any isolate, raw copies, the rewrite in a given order and the times.
   Check: archives open and test in Python's `zipfile`; an index of 196,004 entries; the native library built for
   the six targets.
2. `mcsm_paths`: packed layers in `SliceOverlays`, `GameFile`, listings, `sliceFile` failing on packed layers.
   Check: the reader's tests in both forms.
3. Every caller moved to `GameFile`, the mixer's native reads by range, `mappedFile` by range. Check: the gate on
   the folder form, fingerprints and D1 unchanged.
4. `game pack`, `unpack` and `mark`, the order of first need. Check: the treehouse and Ep201 packed in a copy, D1 and
   a route replay byte-identical against the folder form; `pack --check`.
5. The slicer and the cook write either form, the archive by default. Check: the treehouse and Ep201 sliced and cooked
   into archives in a staging folder, every entry equal to today's folder outputs of the same commit.
6. take, balance, update, remake, copy and check on both forms. Check: `update` on a packed copy after a change that
   makes an episode stale; balance reads the same bytes before and after.
7. Measure the player on both machines. On the workstation with the page cache dropped (`cache.py drop`), Ep201 from
   a new game, folder against packed: the first switch's hold and the bytes read. On the Mac, the same start and the
   footprint over the Ep205 route. The streaming design's holds stay within their spread.
8. Pack the live folders, then the gate and D1. The corpus runs once at the end.

## Not measured

- The player on archives: the numbers above are of the reads alone, by a Rust tool and a Dart benchmark.
- Ep201's whole schedule on the spinning disk. A set read out of a season's archive of 14.6 GB, where the runs
  are farther apart than in a set's own zip.
- Cold folder metadata: on both machines the copies' folder entries stayed cached.
- zstd's decoding on the Mac's cores. The decoding of a set on several threads.
- Windows, where every file opened costs more (the file system's filters, the virus scanner), the gain is expected to
  be larger.
- Mappings with read-ahead advice (`madvise`).
- The time to pack the whole folder and to rewrite `s2`'s archive on each machine.
- Zip tools other than Python's `zipfile`, `unzip` and `bsdtar` on zstd entries (7-Zip, Windows' Explorer).

[crypak]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/15010579
[levelcache]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/6193444
[reslists]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/524328
