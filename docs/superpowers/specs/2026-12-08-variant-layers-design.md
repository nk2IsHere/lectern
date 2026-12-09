# Variant layers: the design

Each option of an episode's variants becomes an equal layer over a shared base overlay. `ep101`, the base, holds what
every option of the slice's variants shares, and `ep101_male` and `ep101_female` lie on it and hold only what is their
own. The default option is then no longer the slice itself, which makes the variants of the
[data-driven design](2026-12-08-data-driven-0.4.0.md) generic: a mod's variant adds layers in the same form. Slicing
stays per option. The owner's decisions are at the end; the order of work is in the last section.

## Layout

| Overlay | `dependencies` | Holds | `manifest.json` |
| --- | --- | --- | --- |
| `s1` | none | the season's files that the balance moves into it | no |
| `ep101` | `[s1]` | the files whose bytes are the same in every option's view of the episode and not the season's | no |
| `ep101_male` | `[ep101]` | the files of the male Jesse's view that differ from the female Jesse's or that she lacks | yes |
| `ep101_female` | `[ep101]` | the same for the female Jesse | yes |

An option's layer is playable: it holds the manifest, `assets.json`, the slice report and every record of its own
making, which differ by option (the profile's options and enabled sets). The base has no boot of its own and the
catalog does not list it. `SliceOverlays` reads a layer's files, then the base's, then the season's, and a playable
overlay already reads of its dependencies only the files that its asset list names, so a layer two deep needs no new
reader. The overlay names come from the option's `overlay` field: the default option gets one too, `{slice}_male`.

## Measurements

The live game folder of the Mac, read only on 2026-12-08: for each path of the views of `ep102` and `ep102_female`
(and of S2's Ep202), the file that each view reads, compared by the CRC-32 and the size that the packed archives
record. A file that both views read from their own overlays with the same bytes goes to the base. A file that one view
reads from its own overlay and the other reads otherwise goes to that option's layer. The sizes are the entries'
uncompressed sizes; the archives hold them compressed with zstd. The folder is balanced: the files that most episodes
share are in the seasons already.

| Episode | Today: episode + female | Base | Male layer | Female layer | Layered total |
| --- | --- | --- | --- | --- | --- |
| Ep102 files | 243 + 291 = 534 MB | 221 MB | 22 MB | 70 MB | 313 MB, 59 % |
| Ep102 `cooked/` | 948 + 949 = 1,897 MB | 900 MB | 49 MB | 49 MB | 997 MB, 53 % |
| Ep202 files | 325 + 431 = 756 MB | 292 MB | 33 MB | 139 MB | 464 MB, 61 % |
| Ep202 `cooked/` | 1,294 + 1,294 = 2,589 MB | 1,256 MB | 39 MB | 39 MB | 1,333 MB, 51 % |

An episode with both Jesses holds a little over half of what it holds today. The cooked records are 95 % the same for
both Jesses: the scene pools, texture arrays and programs follow the meshes and textures, which the two Jesses mostly
share. Most of a female layer's files are the files that the female Jesse's view reads where the male Jesse's view
reads the season's.

## 1. Making the base

The tool slices and cooks each option as today and puts each one in place as a layer whole on the season. The
split then runs on these packed overlays at the end of the update (section 4): for each path of the union of the options' views, the bytes of each view (the CRC-32 and the size, the bytes where
both match and the files are small) decide. A path that every option reads with the same bytes, and that the season
does not hold with those bytes, goes into the base. Any other path goes into each option's layer that reads it, with
that option's bytes. The split reads the archives' central directories and copies the moved entries between archives,
without compressing them again where the zip library allows it. `cooked/` splits by the same rule into the base's and the layers'
`cooked.zip`.

The base's `metadata.yml` records the options that it was split from (`options: [male, female]`), and each layer's
`base:` records the content id of the base as it records the season's today.

## 2. An optional option left out

With the female Jesse off, the tool slices the male Jesse alone. The base then holds every file of the male Jesse's
view but the option's own records, and `ep101_male` holds the manifest and the asset list alone, a few MB. The base's
`options:` lists `male`.

When the player adds the female Jesse later, `game update` finds `ep101_female` missing, folds the episode back
(section 4), slices her into staging with the male layer's textures to reuse, and splits the episode again at the end
of the run without slicing the male Jesse. `game update --remove-options=female` deletes each episode's female layer
and nothing else: the base keeps the files that she shared, the male layer stays as it is and the base's `options:`
keeps the record of the options that it was split from. The default option is not removed.

## 3. Cooked caches and the session

The cook runs per option view before the split, as today, so each record is the one that the option plays with. The
split then puts identical records into the base. A cooked file goes where its bytes say, as the other files do: the
measured Ep102 and Ep202 keep 95 % of their cooked bytes in the base, and each layer holds the scene pools, arrays,
programs and records that differ for its Jesse.

The session opens the option's layer. The catalog lists the playable layers and groups them by episode set as it
groups `ep101` and `ep101_female` today; an entry's `overlays` map each option to its layer. `overlayFit` and
`overlayProblem` walk the dependencies and reach the base. A base is not playable: `--slice=ep101`, a route or a
debug save that names `ep101` is refused with a message that gives the layers to use, `ep101_male` and
`ep101_female`. The migration rewrites what it can reach that names an episode's base, and the repository's routes,
tests, scripts and docs name the layers.

A base is an overlay that the tools made (`format:`), with no boot of its own. The reader of a stack takes such an
overlay as a dependency only, never as a mod on top of the overlays that share its season.

## 4. The update: folded while it writes, split at rest

At rest every packed episode with options is split. A run of `game update` that writes a season's episodes (a
migration, a missing episode or layer, a balance) first folds the split episodes of that season back: each layer takes
every file of the base that it does not hold, lies on the season again and gets its base record anew, and the base is
deleted (`foldLayers`). The run then plans again and does its work on folded episodes, which are the overlays of
the layout before layers under the layers' names. Every step of the tools before layers works unchanged on them: the
slicer, the cook, the remakes, the migrations, the foreign rebuild and the balance, which counts each option's layer as
an episode as it counted `ep101` and `ep101_female` before. At the end of the run each episode that is not split is
split (`splitLayers`), the base made beside the layers and put in place before any layer gives up its files. A run
that the update starts (`--keep-folded`) leaves the split to the update. A run that stops leaves folded episodes,
which play as they are, and the next update splits them. Cooking stale records alone needs no fold: the planner's
checks read a layer's own files through its base (`staleRecords`), `migrationTargets` finds a layer's season through
its base, and the balance refuses an episode that lies on a base.

Folding keeps the balance and every writer of episodes as they are, against a balance and a remake that know bases
and layers. Its cost is space and time while a run writes: a season folded holds what it held before layers, about
2.8 GB more for S1 and 1.8 GB more for S2 on the Mac's folder, and each fold and split rewrites the episode's
archives. An update that only cooks or adds Metal libraries does not fold. Episodes of folder overlays
(`--into=folder`) stay folded, as the split copies packed entries.

A layer's `base:` holds the ids of its episode's base and of the season, the base's the season's id, so a layer or a
base copied from another computer onto other bytes is foreign. `--reuse` gives the female slice the male layer's
textures as today, as the episode is folded while she is sliced.

## 5. The migration of existing folders

Format 6's step, of the kind `split`, breaks the players of format 5 and slices nothing. The update marks each overlay
and splits each episode at the end of the run, as section 4 splits a folded episode:

- an episode with both Jesses: the split of section 1 on the two overlays as they stand, from their archives; `ep101`
  becomes the base, its own files that the female Jesse's view does not share go into a new `ep101_male`, and
  `ep101_female` keeps its own files and lies on `ep101`;
- an episode with the male Jesse alone: `ep101` keeps its files as the base and a new `ep101_male` takes the manifest
  and the asset list;
- the seasons stay as they are;
- the player's data that names an episode's base moves to its default layer: the `slice` of the routes' headers and
  of the debug saves under `$MCSM_DATA/runs/` (`moveRunSlices`). The game's own saves name episode sets, not
  overlays, and the setup's record of a conversion names episodes by their slice, so both stay as they are.
  Evidence folders and the corpus keep their routes as they were recorded: the corpus's runner plays an episode's
  base by its default layer, and a replay of evidence gives `--slice` with the layer.

The check of a migrated folder compares each layer's view path by path with the view before, plays D1 and asks the
player for a base by name. On an APFS clone of the Mac's folder the update migrated and split all 13 episodes in
about a minute: every view of the 28 playable overlays the same path by path, D1 identical to its reference, the
episodes of S1 from 6.1 GB to 3.4 GB and of S2 from 3.9 GB to 2.1 GB, the folder from 21.0 GB to 16.4 GB, and at
most 0.4 GB more than the folder before while it ran. The female Jesse's layers hold 0.41 GB of S1 and 0.23 GB of S2.

## 6. Time and space of a first conversion

Slicing and cooking stay per option, and a first conversion makes folded episodes, balances them and splits them at
its end, so its time and its peak stay those of today and the split adds 2 to 4 s an episode. The folder at rest
holds about 55 % of an episode with both Jesses. The setup's estimates (`estimates.yml`) give the female Jesse's
balanced bytes as what her layers add.

## The owner's decisions

1. The default option gets a layer of its own, `ep101_male`, and the base `ep101` keeps the episode's name.
2. A bare `ep101` is refused as a playable slice, with a message that gives the layers. The migration rewrites the
   player's data that names it, and the repository's routes, tests, scripts and docs (D1, the routes, the corpus,
   `d1_check`, the gate scripts) name the layers.
3. The migration is a rewrite at the next format that breaks older players, with no slicing, in 0.4.0's one
   migration.
4. Removing an optional option deletes its layer alone; the default layer stays as it is, which costs only space.

## Order of work

1. The readers: a base that the tools made is never a mod on top of other stacks; a layer's season through its
   base; a test over a folder with a base and two layers.
2. The split (`splitLayers`): the classification of section 1 over the episode's archives, the copy of entries
   without compressing them again, the layers' and the base's `metadata.yml` and the cooked base records; a check
   that compares each option's view before and after, path by path, with the bytes. Proven on a copy of the live
   folder (an APFS clone), with D1 unchanged and the sizes measured.
3. The declarations and the tool: every option has an `overlay`, `{slice}_male` on the default; the slice's name is
   the base; `game update` folds before it writes and splits at its end (section 4); the migration step of section 5
   at the next format; `migrationTargets`, the records' staleness and the base records walk a layer's chain.
4. The player: the catalog lists the layers, `resolveSlice` refuses a base, the setup's estimates per layer.
5. The names: the routes, tests, scripts and docs of the repository move to the layers, and the migration moves the
   runs' records.

## Open items

- A foreign layer or base, one copied from another computer onto other bytes, is rebuilt by the rebuild of the
  layout before layers on its folded episode; no test copies a split episode between folders yet.
- The Remove button of Settings, Game opens the setup's options and does not pass `--remove-options` to the tool.
- The fold of a whole season while an update writes it holds about 2.8 GB more for S1 and 1.8 GB for S2; the setup's
  space check before an update counts the fold's space only through its estimates.
