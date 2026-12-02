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
gives bytes or a byte range of a game path. This design is that reader's archive side. It replaces that spec's
assumption that meshes and textures are stored uncompressed: the measurements below compress them.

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

An overlay stays a folder of the game folder with its `metadata.yml`. A packed overlay holds its files in one archive
in that folder, `<overlay>/<overlay>.zip`, at the paths the files have in a folder overlay:

```
converted/game/
  s2/          metadata.yml, s2.zip
  ep201/       metadata.yml, ep201.zip, meshes/obj_x.glb (a loose file, read over the archive's)
  ep202/       metadata.yml and its files (a folder overlay)
  ui.yml       a pointer to mods/ui/, a folder overlay
```

- `metadata.yml` stays outside the archive. Tools that record a step (`take`, `mark`) rewrite only that file. The
  About page and `game update --check` read it as today.
- Loose files in a packed overlay's folder are read over the archive's entries at the same path. An edit, a fix or
  a new file is a loose file. `mcsm game pack` folds them into the archive.
- Packed and folder overlays mix freely in one stack: a folder mod over a packed episode over a packed season.
- Mods stay folders. The repository's mods (`mods/ui`, `mods/hdr`) are in git as our own files. The reader accepts a
  packed mod in the same form as any overlay, for the runtime mods that a player adds later.
- One archive per overlay. A season's archive is large (`s2` about 10 GB packed) and needs zip64, which APFS, NTFS,
  ext4 and exFAT hold; FAT32 does not hold a file over 4 GB. A split into parts is left out until a target needs it.

CryEngine reads paks the same way ([CryPak][crypak]). Its paks are zip files. A loose file is preferred over a pak's
in development. A patch pak added later is preferred over older ones. Its shipped builds prefer the pak against
cheating. The port is offline with mods as overlays. Loose files win in every build here.
CryEngine's per-level cache paks, one per asset type (`cgf.pak`, `dds0.pak`, `xml.pak` …) built from recorded
resource lists, were dropped from packaged builds in 3.6.7: they were made for optical discs
([LevelCache][levelcache], [resource lists][reslists]).
Archives per kind are left out here for the same reason: a scene's meshes, textures and records are read together.

## The archive format

The archive is a standard zip file ([APPNOTE](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT)) that
every zip tool opens.

- **Compression per entry.** The packer deflates each file at level 6 and keeps the deflated form when it saves at
  least 10 %. Otherwise the entry is stored. By the measurements below this stores Ogg and mp3 audio, PNG images and
  the `.gz` pools and bundles. It deflates KTX2 textures, GLB meshes and clips, JSON records, scenes, GLSL and
  Enlighten data. No table of kinds is kept. Two kinds are always stored: audio, which the mixer streams by range, and
  the entries that the reader maps (below).
- **zip64** for every archive: `s1` has 196,004 entries, over zip's 65,535. `s2` is over 4 GB.
- **Alignment.** The data of every stored entry starts at a multiple of 64 bytes, for typed views of any element
  size. The local header's extra field carries the padding, as Android's `zipalign` does. Zip tools skip an extra
  field they do not know. A mapping starts at the page below an entry's data.
- **Times.** Each entry keeps its file's modification time in the extended timestamp field (`0x5455`, seconds). The
  cook's staleness check reads the times from the index.
- **Names** are UTF-8 paths with `/`, unique without case. The packer refuses two paths that differ only in case, as
  Telltale's names ignore case.
- **Order.** The packer writes the entries in the order of first need (below). The central directory is at the end,
  as in every zip.
- **Deflate, not zstd.** Zip's method 93 (zstd) packs our files about as small as deflate (24.6 GB against 25.3 GB
  for the whole folder) and decodes about 1.2 to 1.8 times faster. It would need a native zstd library. Older zip tools cannot
  open its entries. `dart:io` inflates deflate in the Dart SDK's own zlib at 0.85–2.1 GB/s a core.

The zip container is a few hundred lines of format code: the central directory, local headers, zip64 records, the
alignment and the copy of an entry's packed bytes from one archive to another. It goes into prismarine as a generic
package, with `dart:io`'s zlib for the compression. The tests open our archives with independent readers (Python's
`zipfile`, `unzip -t` and pub's `archive` package).

## The reader

### Mounting

`SliceOverlays` reads an overlay's folder once. A folder that holds `<name>.zip` is a packed layer. Its loose files
are found by one recursive listing of the folder, which holds only `metadata.yml`, the archive and a few edits when
packed. The layer then answers lookups from memory, with no `stat` per lookup. A folder overlay keeps today's
lookup by path. The episode view (`_EpisodeView`, what an episode holds of its season) applies to both forms.

The archive's index is read once per process from its central directory: the lower-cased path's 64-bit hash, the
entry's data offset, its packed and full sizes, its method and its time, 32 bytes an entry, sorted by hash. A lookup
is a binary search, as `_PathSet` does today. The names stay in one byte array for listings. A lookup without case
also serves Linux, where today a missed name lists the folder.

| Overlay | Entries | Central directory | Hash index | Names |
|---|---|---|---|---|
| `s1` | 196,004 | 21.5 MB | 6.3 MB | 10.1 MB |
| `s2` | 140,860 | 15.3 MB | 4.5 MB | 7.2 MB |
| `ep201` | 45,440 | 6.3 MB | 1.5 MB | 3.7 MB |

Ep201's stack needs about 17 MB for its two indices and names. The index of 13,313 entries parsed in 4–7 ms in Dart,
with each name decoded into a map; the hash form for `s1` is expected well under 100 ms.

### Files and ranges

`sliceFile` returns a path. Its 97 callers and the 58 callers of `sliceListing`, `sliceFolders` and `slicePaths`
open it with `File`. A path into an archive cannot be opened so. The lookup gains a file handle, `GameFile`, which
the folder and the archive forms both give:

- `bytes()` reads the whole file, inflating a deflated entry;
- `range(start, length)` reads a part, which a stored entry reads in place and a deflated one by inflating from its
  start (the mesh head reader reads only a GLB's first chunk);
- `length`, `exists` and its time;
- for a stored entry, the archive's path, the data offset and the length, which a native reader takes.

Listings give paths with their `GameFile`. Every caller moves to the handle in one step. `sliceFile` keeps working on
a folder overlay and fails loudly on a packed one, with the path asked for and the fix. A packed stack has no hidden
extraction.

Native readers take ranges. The audio mixer's voice folder (`soundDir`) and the stream feeder read a whole file by
path in Rust today (`std::fs::read`). They get the archive's path with the entry's offset and length and read that
range. Audio is always stored. `mappedFile` (the 45 MB manifests that the sim, the UI and the build isolate share) maps a
stored entry's range of the archive in place of the whole file.

### Workers

The index is built once per process into native memory (`dart:ffi`'s `malloc`, no native code of ours). Its address
goes to every isolate and to the streaming design's worker group, which read it in place as typed views; the index is
not copied per isolate group. Each isolate opens its own handle on each archive and reads with a position and a read
into its buffer. Dart's file API has no `pread`. A handle's position is per handle. A deflated entry is read
whole and inflated on the worker that reads it.

An entry that a consumer drops and reads again (`MeshStreams.dropBytes`) pays its inflate again. The run trace
counts these reads.

### Reads, not mappings

The reader reads entries into buffers and does not map the archives, apart from `mappedFile`'s entries. On the Mac a
cold read through a mapping took 5 to 15 times as long as reads into buffers (below): each fault reads a few pages.
The kernel's read-ahead for a mapping is short. Read-ahead advice (`madvise`, `F_RDADVISE` on macOS,
`posix_fadvise` on Linux) differs on each system and Windows has no match for it. The worker group reads the ranges
it needs itself, on all three systems alike.

### Read runs

A batch of needed entries (a scene's files from the schedule) is sorted by offset. Neighbours with gaps under 256 KB
are read in one read, which the worker then splits into its entries. The streaming design's memory budget limits how
far ahead the worker reads, not how it reads.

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

The workstation's game folder is on a spinning disk. Cold, Ep201's first switch held 16.9 s against 2.95 s warm,
reading 1.35 GB at about 100 reads a second
([perf](../../areas/perf.md) "Linux on a real display"). An archive turns
the small files into a few long reads in order. Deflate cuts the bytes to about a sixth: Ep201's scheduled 6.28 GB
are about 0.95 GB deflated.

On the Mac's SSD, two sets of Ep201 were copied out and each read with Dart in the schedule's order: the start set
(the recap's and the treasure room's scheduled files and cooked folders, 1,431 files, 481 MB) and the small set (all
13,313 scheduled files under 64 KB, 296 MB). Each was read from a folder, from a stored zip by position and read, from
the same zip through a mapping and from a zip of the entries in shuffled order. The copies were written with
`F_NOCACHE`, which leaves them out of the page cache: a 256 MB file written so read at 2.8 GB/s the first time and 8.7–11 GB/s
after. Times are of two runs each, in ms, while another agent loaded the Mac (load 10–15):

| Set | Folder cold · warm | Zip cold · warm | Zip mapped cold · warm | Zip shuffled cold |
|---|---|---|---|---|
| Start, 1,431 files, 481 MB | 332–427 · 109–156 | 153–155 · 86–102 | 1,080–2,346 · 110–128 | 462–746 |
| Small, 13,313 files, 296 MB | 1,640–2,382 · 343–561 | 101–119 · 87–105 | 555–748 · 48–59 | 2,053–2,274 |

- In order, the zip reads the small files 16 to 20 times as fast as the folder cold and 4 to 5 times warm. Each
  folder file costs an open, a read and a close; cold, each one waits for the SSD on its own.
- Shuffled, the zip is as slow cold as the folder. The gain comes from the order, not from one file.
- The folder's cold numbers are a lower bound: the copies' folder entries and metadata stayed cached.

## Size

Each kind was sampled at random over the live folder (up to 400 files and 80 MB a kind) and packed file by file, as
zip packs entries. Packed size as a share of the full size:

| Kind | GB | Deflate | zstd 3 | Inflate in Dart |
|---|---|---|---|---|
| S2 textures (KTX2) | 13.75 | 0.14 | 0.13 | 1,283 MB/s |
| S2 texture arrays (cooked KTX2) | 3.14 | 0.26 | 0.26 | |
| S1 texture arrays (cooked KTX2) | 4.46 | 0.16 | 0.17 | |
| S1 textures (KTX2) | 1.41 | 0.24 | 0.26 | |
| S1 and S2 records (JSON) | 9.26 | 0.05 | 0.04–0.05 | 2,127 MB/s |
| S2 meshes (GLB) | 3.45 | 0.21 | 0.18 | 846 MB/s |
| S1 meshes (GLB) | 0.85 | 0.21 | 0.25 | |
| S1 and S2 clips (GLB) | 5.30 | 0.22–0.35 | 0.21–0.35 | 953 MB/s |
| Scenes (`.fscene`) | 0.72 | 0.04 | 0.03 | |
| Programs (GLSL sources) | 1.78 | 0.23–0.33 | 0.25–0.35 | |
| Enlighten and probes (`.bin`) | 1.04 | 0.40–0.52 | 0.41–0.53 | |
| Audio (Ogg, mp3) | 6.35 | 0.95–0.99 | 0.95–1.00 | stored |
| PNG images | 4.03 | 0.97–0.98 | 0.98–0.99 | stored |
| Shader bundles (`.gz`) | 4.05 | 0.99 | 1.00 | stored |
| Geometry pools (`.glb.gz`) | 3.08 | 0.90–0.97 | 0.78–0.98 | stored |

The decoded BC blocks of S2's textures pack to a seventh. The JSON records pack to a twentieth.

| Policy | S1 | S2 | All |
|---|---|---|---|
| Folder | 24.0 GB | 41.0 GB | 65.0 GB |
| Deflate, stored where it saves under 10 % | 9.3 GB | 16.0 GB | 25.3 GB |
| zstd level 3 for every entry | 8.8 GB | 15.8 GB | 24.6 GB |
| Deflate with textures and arrays stored | 14.2 GB | 30.2 GB | 44.4 GB |

Packing at level 6 runs at 48–220 MB/s a core (meshes slowest, records fastest). The whole folder is about 47 GB to
deflate, a few minutes on the Mac's cores.

The pools are gzip files of their own at a low level: zstd packs S1's pools to 0.78 of their gzip size. Pools
written plain and deflated by the archive would leave one layer of compression. That is a change of the cook's
output, left for later.

## The tools

`mcsm game pack <overlay>… [--check]` and `mcsm game unpack <overlay>… [<path>…]` are new. Every other tool keeps
its command line.

- **pack** writes `<overlay>.zip.new` from the archive's entries and the loose files: a loose file replaces the entry
  at its path, a removed path is left out. An entry that stays is copied in its packed form, with no inflate and
  no deflate. It orders the entries by first need, renames the new archive over the old one and deletes the folded
  loose files. A folder overlay is packed whole the same way. `--check` reads every entry through the index, checks
  its CRC and compares its bytes with those of its source file.
- **unpack** writes the archive's entries as loose files (all of them or the paths given). Unpacked whole, it
  deletes the archive. The overlay is then a folder overlay.
- **take** writes the new overlay as a folder, as today, then packs it when the overlay it replaces was packed.
- **balance** moves versions between a season and its episodes. A season's new versions are loose files over its
  archive. An episode's removed version is a removal from its archive (an episode's archive is 0.1–1.5 GB packed).
  The season's pack folds its loose files at the end of `update`. Every episode reads the same bytes before and
  after, as today's check proves.
- **update** and **remake** work through take and balance. `update --check` reads `metadata.yml` and the times. For
  a packed overlay the times come from the index; the cooked records' staleness compares entry times in seconds.
- **mark** (`mcsm game mark <episode>… --at=<commit> --step=<text>`) adds a provenance step to `metadata.yml` and
  touches no file. It replaces the coordinator's `game-mark.sh` round trip of `copy` and `take`, which would unpack
  and pack each episode.
- **copy** writes an episode's whole view into a new folder for a tool that writes files: on a packed stack that is
  an extraction, 11.9 GB and 99,575 files for Ep201. A tool that only reads uses the stack in place.
- **check** reads every file through the lookup, packed or not.
- **mods** checks the repository's mods as today. A packed mod is checked by its archive's paths.

A pack renames the new archive over the old one. On macOS and Linux a running player keeps reading the old file. On
Windows the rename fails while a player has the archive open. The tool then stops and gives that reason.

## Editing

All assets stay editable, as the goals ask. A packed file is one whole entry of a standard zip at its usual path. Any
zip tool opens it.

- To edit one file, `mcsm game unpack ep201 meshes/obj_x.glb` writes it loose into `ep201/`, where it is read over
  the archive's. Editing a loose file needs no tool.
- To edit an overlay at large, `mcsm game unpack ep201` turns it into a folder overlay. `mcsm game pack ep201` packs
  it again.
- A mod holds its own files and is not packed.
- The About page lists a packed overlay with its count of loose files.

## Checks

- The reader's tests read a small overlay in both forms and compare every file's bytes, listing and time.
- `mcsm game pack --check` on every overlay of the live folder after it is packed.
- The gate's D1 runs on the treehouse packed. D1 stays byte-identical to the folder form. Route fingerprints and
  plan digests stay the same over both forms.
- One corpus run at the end of the work, on the packed folder.
- The live folders on the Mac and the workstation are packed once the reader and the tools are in place. The gate and
  D1 then test the packed form by default. The reader's tests keep the folder form covered.

## Steps

1. The zip package in prismarine: reading the central directory into the hash index in native memory, entry reads
   and ranges, the writer with deflate, alignment, zip64, times and raw entry copies. Check: archives open and test
   in Python's `zipfile`, `unzip -t` and pub's `archive`; an index of 196,004 entries.
2. `mcsm_paths`: packed layers in `SliceOverlays`, `GameFile`, listings, `sliceFile` failing on packed layers.
   Check: the reader's tests in both forms.
3. Every caller moved to `GameFile`, the mixer's native reads by range, `mappedFile` by range. Check: the gate on
   the folder form, fingerprints and D1 unchanged.
4. `mcsm game pack` and `unpack`, the order of first need. Check: the treehouse and Ep201 packed in a copy, D1 and a
   route replay byte-identical against the folder form; `pack --check`.
5. The tools on packed overlays: take, balance, update, remake, mark, copy, check. Check: `update` on a packed copy
   after a change that makes an episode stale; balance reads the same bytes before and after.
6. Measure on both machines. On the workstation with the page cache dropped (`cache.py drop`), Ep201 from a new game,
   folder against packed: the first switch's hold and the bytes read. On the Mac, the same start and the footprint over
   the Ep205 route. The streaming design's holds stay within their spread.
7. Pack the live folders, then the gate and D1. The corpus runs once at the end.

## Not measured

- The spinning disk itself: the main case, measured in step 6. The Mac's SSD numbers above show the effect of order
  and of the count of files, not the disk's seeks.
- Cold folder metadata on macOS: the copies' folder entries stayed cached.
- Windows, where every file opened costs more (the file system's filters, the virus scanner), the gain is expected to
  be larger.
- The player on archives: the numbers above are a Dart benchmark of the reads alone.
- zstd in Dart: the SDK has no zstd, the numbers are from Python's binding of the C library.
- Mappings with read-ahead advice (`madvise`).
- The time to pack the whole folder and to rewrite `s2`'s archive on each machine.

## Decisions for the owner

- **The container.** Zip with stored and deflated entries; zip with zstd; or a pack format of our own (an index file
  and one data file). Recommendation: zip with deflate. Every zip tool opens it and the Dart SDK inflates it. zstd
  saves 3 % more.
- **Compression of textures and meshes.** Deflate every entry that saves at least 10 % (65 GB to 25 GB, cold reads
  of a sixth of the bytes, an inflate of about 1.3 GB/s a worker core), or store textures and meshes for reads in
  place and mappings (65 GB to 44 GB). Recommendation: deflate. The streaming design's line that stores them changes
  with this decision.
- **One archive per overlay**, per season with its episodes in one file, or per kind as CryEngine's old level caches.
  Recommendation: per overlay. The overlay stays the unit that tools take, remake and turn off.
- **The layout.** The overlay's folder holds `metadata.yml`, `<overlay>.zip` and loose files read over the archive;
  or one zip per overlay in the game folder with `metadata.yml` inside. Recommendation: the folder. A provenance step
  then rewrites one small file. A loose file is the way to edit.
- **The extension.** `.zip` or `.pak`. Recommendation: `.zip`, which a person's system opens with a double click.
- **Loose files over the archive in every build**, or the archive first in shipped builds as CryEngine does against
  cheating. Recommendation: loose files first in every build. The game is offline.
- **Mods.** Folders, with the packed form accepted by the reader; a single zip that a player drops in comes with the
  runtime mods. Recommendation: as stated.
- **The live folders packed** on the Mac and the workstation after step 6, with the gate and D1 on the packed form.
  Agents' copies become extractions (Ep201's whole view is 11.9 GB). Recommendation: pack them.
- **Our own zip code in prismarine** with `dart:io`'s zlib, or pub's `archive` package as the container. Our rules
  take infrastructure from established libraries. `archive` decodes its directory into objects and has no aligned
  writing, no raw entry copy and no index in native memory. Recommendation: our own container code of a few hundred
  lines with the compression from `dart:io`. The tests use `archive` and Python's `zipfile` as independent readers.

[crypak]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/15010579
[levelcache]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/6193444
[reslists]: https://www.cryengine.com/docs/static/engines/cryengine-3/categories/1638401/pages/524328
