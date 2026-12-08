# Overlays from another computer: plan

The steps of the [design](2026-12-08-overlay-import-design.md), each with its check.

1. **Fits.** `mcsm_paths`: `OverlayFit.foreign`, the readers of `contents:`, `base:` and `metal:`, the base check in
   `overlayProblem` and `gameFormat` 3. Unit tests of the fit on small folders.
2. **Records.** `tools/mcsm/lib/src/game/game_base.dart`: the content id, the records of an overlay and of a season
   with its dependents, the Metal record. `metadataText` and its writers keep the new keys. `buildGameFolder`,
   `mergeEpisode`, the balance and the migration runner write them. The migration 2 to 3 (mark). Tests: a built
   folder is not foreign, a balance leaves no episode foreign, a season changed outside the tools makes its episodes
   foreign.
3. **Rebuild.** `game_rebase.dart`: the search for the recorded files, the merge against this season, the check, the
   swap and the recovery of a stopped swap; `game update` and `--check` list and rebuild foreign overlays, a remake
   where files are missing. Tests: an overlay made over a balanced season copied into an unbalanced one is foreign,
   rebased, and reads what a fresh take reads; a stop between the renames is put back.
4. **Metal.** `metal_libraries.dart`: on a Mac with the compiler, an overlay with `metal: false` gets its libraries.
   Check: a Linux-made S2 overlay's bundles after the step against the Mac's own make, byte for byte.
5. **Import.** `mcsm game import`. Tests on small folders; a whole folder and single overlays on the workstation.
6. **Player.** The card's note, the Update Game Folder row and its progress lines, the setup's step and estimates.
   Pictures from the data tests at full size.
7. **Proof.** On copies of game folders on the workstation and the Mac: old code reads wrong bytes, new code detects
   and rebuilds; a Linux-made S2 overlay on a Mac; a whole folder; a stop during a rebuild; `mcsm game check --files`,
   byte comparisons of each path's view and a short play.
8. **Docs.** pipeline.md and player.md.
