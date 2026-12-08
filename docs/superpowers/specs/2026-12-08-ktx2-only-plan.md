# Textures as KTX2 alone: plan

The steps of the [design](2026-12-08-ktx2-only-design.md), each with its check.

1. **Conversion.** `mcsm_convert`: `textureKtx2File` and the fonts' pages as KTX2 files, the PNG writers gone; the
   mesh converters and the glTF material writer give each image the KTX2 form; the slicer, `mcsm convert` and `mcsm
   setup ui` write the KTX2 files alone; the schedule lists the font pages as textures. Tests: the converters' unit
   tests, the slicer's and the schedule's.
2. **Readers.** `ktx2LevelRgba8` for every format the slicer writes; `overlayTextureFile` and `sliceTextureFile` of
   `mcsm_paths`; `decodeTextureImage` of `mcsm_ui`; the UI kit, its fonts, the play screens, the cursor, the episode
   art, the look's checks, S1's SMAA lookups, the particles and the Lua's texture names. The setup's look records
   `textures: ktx2`. Tests: a PNG and a KTX2 file of every colour and alpha pair decode to the same pixels; the guard
   test that reads every package's code.
3. **Migration.** Format 4 and the rewriter `ktx2Images`. Tests: an overlay of either form, a stop and a rerun, the
   plan of each season.
4. **Proof.** On the live folder, each texture PNG and font page PNG against its KTX2 file's texels. Ep102 and Ep202
   sliced by the tool before and after, timed on the Mac, and on the workstation for one; the slices before rewritten
   and compared file by file with the slices after. A migrated clone of the live data folder: the migration's time,
   the folder's size, `mcsm game check --files`, D1 against its reference, the menus of both seasons' looks and the
   episode art before and after at full size, and a short play of the fresh Ep102 and Ep202 slices.
5. **Docs.** The decision, pipeline.md, look.md and player.md.
