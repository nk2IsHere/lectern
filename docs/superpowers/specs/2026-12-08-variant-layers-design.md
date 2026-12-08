# Variant layers: the design

Each option of an episode's choices becomes an equal layer over a shared base overlay. `ep101`, the base, holds what
every option of the slice's choices shares, and `ep101_male` and `ep101_female` lie on it and hold only what is their
own. The default option is then no longer the slice itself, which makes the variants of the
[data-driven design](2026-12-08-data-driven-0.4.0.md) generic: a mod's choice adds layers in the same form. Slicing
stays per option. This design is for the owner's decisions; nothing of it is built.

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

The tool slices each option as today, into staging, and cooks each one. The split then runs on the staged slices:
for each path of the union of the options' views, the bytes of each view (the CRC-32 and the size, the bytes where
both match and the files are small) decide. A path that every option reads with the same bytes, and that the season
does not hold with those bytes, goes into the base. Any other path goes into each option's layer that reads it, with
that option's bytes. The split reads the archives' central directories and copies the moved entries between archives,
without compressing them again where the zip library allows it. `cooked/` splits by the same rule into the base's and the layers'
`cooked.zip`.

The base's `metadata.yml` records the options that it was split from (`options: [male, female]`), and each layer's
`base:` records the content id of the base as it records the season's today.

## 2. An optional option left out

With the female Jesse off, the tool slices the male Jesse alone. The base then holds every file of the male Jesse's
view but the option's own records, and `ep101_male` holds the manifest and the records alone, a few MB. The base's
`options:` lists `male`.

When the player adds the female Jesse later in Settings, Game, the tool slices her into staging and splits again
without slicing the male Jesse: each base file that her view reads with other bytes or does not read moves from the
base into `ep101_male`, her own files go into `ep101_female`, and the base keeps the rest. The move is a rewrite of
the base's and the male layer's archives, put in place with the swap that remakes use today. Removing the female
Jesse reverses it: her layer goes and the male layer's files move back into the base, or stay, which costs only space.

## 3. Cooked caches and the session

The cook runs per option view before the split, as today, so each record is the one that the option plays with. The
split then puts identical records into the base. A cooked file goes where its bytes say, as the other files do: the
measured Ep102 and Ep202 keep 95 % of their cooked bytes in the base, and each layer holds the scene pools, arrays,
programs and records that differ for its Jesse.

The session opens the option's layer. The catalog lists the playable layers and groups them by episode set as it
groups `ep101` and `ep101_female` today; an entry's `overlays` map each option to its layer. `overlayFit` and
`overlayProblem` walk the dependencies and reach the base. A recorded route, a save's record and `--slice=ep101` name
the episode's overlay, which is now the base: `resolveSlice` takes a base to its default option's layer, so old
routes and saves open the same episode.

## 4. The balance, the fingerprints and the texture reuse

The season's balance counts a file once per episode: a file is in an episode when the episode's base or any of its
layers holds it. The balance moves into the season what most episodes hold, as today, from the bases and the layers
alike, and rewrites each overlay's `base:` records. A layer's `base:` holds the ids of its episode's base and of the
season, the base's the season's id; an import compares both, so a layer copied from another computer onto a base of
other bytes is foreign and is rebuilt.

`--reuse` today gives the female slice the male Jesse's textures where they are the same. With layers the female
slice reuses the base and the male layer, and the split finds the shared textures by their bytes in any case.

## 5. The migration of existing folders

A rewrite with no slicing, at the next format, which breaks the players of the format before (the layout changes):

- an episode with both Jesses: the split of section 1 on the two overlays as they stand, from their archives; `ep101`
  becomes the base, its own files that the female Jesse's view does not share go into a new `ep101_male`, and
  `ep101_female` keeps its own files and lies on `ep101`;
- an episode with the male Jesse alone: `ep101` keeps its files as the base and a new `ep101_male` takes the manifest
  and the records;
- the seasons are balanced again once their episodes are rewritten.

Measured above, the rewrite of an episode with both Jesses moves about 0.5 GB of entries for an S1 episode and 0.7 GB
for an S2 episode between archives, and writes the new `metadata.yml` files. The check of a rewritten folder plays
the D1 slice and compares each layer's view file by file with the view before the rewrite: every path, with the same
bytes.

## 6. Time and space of a first conversion

Slicing and cooking stay per option, so their time does not change. The split adds a pass over the staged archives'
directories and a copy of the moved entries, which is short against a slice. The balance has fewer copies to compare.

Space: an episode with both Jesses holds about 55 % of what it holds today, from the table above. Before the balance,
the staged slices are as large as today and the split shrinks them at once, so the peak of a conversion falls. The
setup's estimates (`estimates.yml`) take new measurements of a first conversion once it is built.

## Decisions for the owner

1. The default option gets a layer of its own, `ep101_male`, and the base `ep101` keeps the episode's name.
2. Old routes, saves and `--slice=ep101` open the default option's layer.
3. The migration is a rewrite at the next format that breaks older players, with no slicing.
4. Removing an optional option leaves the default layer as it is, which costs only space.
