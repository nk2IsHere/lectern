# Textures as KTX2 alone

## Goal

The slicer writes each texture twice: `textures/<stem>.ktx2` with the texels as the game stored them, and PNGs of
every level and layer (`<stem>.png`, `<stem>.mip<k>.png`, `<stem>.layer<k>[.mip<j>].png`) decoded on the CPU and
written at zlib level 9. The 3D renderer reads only the KTX2 files, and the PNGs take 4.2 GB of the 25 GB game folder
beside 5.0 GB of KTX2. Their decode and encode were most of an S2 slice's texture phase, 416 s of Ep202's 700 s on
the Mac before the workers. Release 0.3.0 drops them: the conversion writes no texture PNG, every reader takes the
KTX2 file, and a migration removes the PNGs from existing game folders. Editing textures comes later and is not part
of this design.

## The glTF image

A glTF image of a converted mesh or material file has the form

```json
{"uri": "../textures/<stem>.ktx2", "mimeType": "image/ktx2"}
```

and a texture names it in its core `source`, with no extension. The choice and its reasons:

- `KHR_texture_basisu` holds KTX2 files whose payload is Basis Universal (ETC1S or UASTC). Our KTX2 files hold the
  game's BC1 and BC3 blocks and its raw formats (RGBA8, BGRA8, R8, RG8, A8, RGBA16F, R32UI). The extension would
  claim a payload that the files do not have, and a reader that trusts it would fail on them.
- No Khronos or multi-vendor extension covers block-compressed KTX2. `MSFT_texture_dds` covers BC formats in DDS
  files, not in KTX2.
- An extension of our own, as `MCSM_texture_ktx2`, would carry nothing that the image's `mimeType` does not already
  say, and the readers of the port ignore it.
- prismarine's own prepared glTFs (`gltf_prepare_textures.dart`) already name `textures/<i>.ktx2` with `mimeType:
  image/ktx2` in the core `source`. Both of prismarine's glTF forms then agree.

The cost is that the core specification allows only `image/png` and `image/jpeg`: a glTF validator reports the
images, and standard glTF tools may not open them. The owner accepts it for now. An S1 material's `extras.textures`
names its other maps by the same relative path, `../textures/<stem>.ktx2`.

## The conversion

- `mcsm_convert` writes a texture as its KTX2 file alone (`textureKtx2File`). The file's bytes stay as they were,
  `telltale.mipFiles` included: the value counts the shipped levels below the base. A slice of `--only=logic` writes
  the same bytes as a whole slice, where S2's files had no `mipFiles` before.
- A font is its glyph table `fonts/<name>.json` and its pages as textures `textures/<name>_page<i>.ktx2`, in both
  seasons. The pages as PNGs in `fonts/<name>/` go.
- The mesh converters and the glTF material writer give each image the form above. `mcsm convert`, the setup's look
  (`mcsm setup ui`) and the slicer write the same forms.
- The decode of the stored texels to RGBA8 and the PNG encode leave the slicer. The decode stays for the readers
  that need RGBA8 (below) and for the A4R4G4B4 font pages, whose KTX2 file holds them expanded to RGBA8.
- The preload schedule lists a font's page textures and no longer the files of `fonts/<name>/`.

## The readers

Every reader of a converted texture reads its KTX2 file. The renderer already did. The others:

| Reader | Reads now |
| --- | --- |
| The UI kit (`mcsm_ui` `UiAssets`) and the play screens' textures (`PlayAssets`) | level 0 of the KTX2 file as a `ui.Image` |
| The UI kit's fonts | the pages `textures/<name>_page<i>.ktx2` |
| The session's cursor (`session_apply.dart`) | the KTX2 file as a `ui.Image` |
| S1's SMAA lookups (`look_post_plan.dart`) | the KTX2 file's RGBA8 texels |
| The look's checks for a texture (`look_textures.dart`, `look_shadow_keep.dart`) | the KTX2 file's presence |
| The particles' sprite texture (`mcsm_particles`, `particle_draws.dart`) | its stem, without `.png` |
| A mesh's texture name for Lua (`engine_misc.dart`), the glTF readers of the look and the UI mod | the stem of the image's URI, of either extension |

A `ui.Image` is made from the level's RGBA8 texels (`ktx2LevelRgba8`), premultiplied by alpha as Flutter's PNG
decoder premultiplies them (`(c · a + 127) / 255`), and handed to `decodeImageFromPixels` as premultiplied RGBA8.
The picture is the same as the PNG's: a test decodes a PNG of every colour and alpha pair both ways and compares the
pixels, and a data test compares each converted PNG of the live folder with its KTX2 file's texels.

`ktx2LevelRgba8` covers every format that the slicer writes, RG8, RGBA16F and R32UI included, with the PNGs' rules.

Our own art in the mods (`mods/ui/*/textures`: S1's episode art, the pads' glyphs, our kit) stays PNG. One function
of `mcsm_paths` finds a texture's picture in an overlay: its KTX2 file, else a mod's PNG of the same stem. The UI kit,
the episode art and the play screens read through it. A test of `tools/mcsm` reads the code of every package and app
and fails on a path to a texture PNG or a PNG decode outside that function and the image decode of `mcsm_ui`.

The setup's look (`setup/ui` of the data folder) records `textures: ktx2` in its `ui.json`. A look without it, made
by an older player, is made again from its install.

## The migration

Format 4. The step from 3 is a rewrite of every overlay of both seasons by the rewriter `ktx2Images`, which:

- removes each texture PNG whose KTX2 file the overlay holds, and each font page PNG whose page texture the overlay
  reads;
- writes again each glTF file (`meshes/`, `rigs/` and `materials/`) that names a `../textures/<stem>.png`, with the
  image form above, its JSON encoded as the slicer encodes it (compact in a GLB, with an indent of one space in a
  `.gltf`), and every other byte as it was;
- removes the PNGs from the episode's `assets.json`;
- records in each `cooked/<scene>/cooked.json` the hash of each glTF input as the rewrite leaves it, where the record
  held the hash of the file before, so a scene that was current stays current. The episode's inputs in its season
  are hashed as the season's rewrite will leave them, which depends on their bytes alone;
- cooks the episode's preload schedule again (`cookSchedule`).

A packed overlay's archives are written again as the balance writes them: each to `<zip>.pack`, every entry read back
against its source, then renamed over the archive. The changed files go in as loose files first and are folded in
that pack. A stop leaves the overlay with its `migrating:` journal, and the next update runs the rewriter again from
the files as they stand. The rewriter's result does not depend on whether it ran before.

The migration runner takes each season after its episodes and then writes the season's `contents:` and each
episode's `base:` and `cooked/base.json` again from the files as they stand (`writeSeasonRecords`), so the import's
records describe the new files.

`breaks: true`: a player of format 3 reads its UI textures and font pages from the PNGs and would draw the plain
stand-ins of every texture of the menus and the in-play screens.

The rewrite gives the files that the new slicer writes: a slice of Ep102 and of Ep202 by the tool before, rewritten,
is compared file by file with the same slice by the tool after.

## Rulings

- The KTX2 files keep their bytes, `telltale.mipFiles` included. The migration then touches no KTX2 file, no cooked
  texture array and no program, and D1 stays as it is.
- The migration writes the cooked records' hashes and the schedule in the same pack as the files. A recook of the
  schedule as a step of its own would write each episode's cooked archive a second time.
- `mcsm convert` writes KTX2 alone too. A converted PNG for a person to look at comes with the editing work.

## Open

- Editing a texture: a tool that writes a KTX2 file's level as a PNG and back, or a glTF form that standard tools open.
