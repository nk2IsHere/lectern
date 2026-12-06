# One engine for both seasons: plan

The design is in [the one engine design](2026-12-04-one-engine-design.md); its inventory gives each row's number
(P, R, U, PL, X). Each step below fits one agent's brief and ends with its check. The steps of a letter run in order.
Letter A changes no behaviour and no data; B changes S1's behaviour only where a census or the oracle proves it; C
changes S1's data with its migrations; E closes the effort. The owner took the design's three decisions as
recommended (2026-12-04): S1's UI stays its own data drawn in S2's look
(1), a rule that no S1 data reaches takes S2's path (2) and the season tables stay compiled Dart (3). The shader set's steps run beside these: C1 and C2 touch the
texture readers and the slicer's S1 switches, not the materials, the programs or the pass sets.

Every step that changes what S1 plays or draws ends with the D1 reference and the S1 dump routes' fingerprints
against `main`, with an expected note for each fingerprint it means to move. One corpus run follows the last step.
Size: S is one agent's brief, M two, L several.

## A: the season in one place

**A1. The season read once.** `sliceSeasonName(slice)` moves from the player's `season_store.dart` into `mcsm_paths`
(the manifest's head, the same reading) and the cook's `_season` of `cook_command.dart` calls it (P16, PL1). The bare
season tests of the player become fields: `GameSeason.menuTextScript` (`Menu.lua`, `MenuUtils.lua`) for
`menu_service.dart` (PL2) and `GameSeason.sharedStore` for `season_store.dart` (PL3). Check: the analyzer; the tests
of `mcsm_paths`, `mcsm_game` (`season_test.dart`) and the player's `season_store_test.dart`. No sim, look or data
code changes and D1 and the fingerprints stay as they are by construction. Size: S.

**A2. Rules in the right table.** `EngineRules.numbersAsVectors` replaces the Lua profile tests of
`api/math.dart:22` and `:78`, through `LuaObjects.numbersAsVectors` that the math bindings set (R3). Every caller of
the joint mixers runs inside the chore engine's evaluation, which now sets the exact slerp itself, and
`exactJointSlerp` leaves the presets (R6). `GameProfile.episodeCount` gives the setup's counts (PL4). R9 stays a
season field. Check: the unit tests of `mcsm_chore`, `mcsm_game`'s math and season tests, `telltale`'s profile test
and the player's setup analysed. No value of either season changes and D1 and the fingerprints stay as they are by
construction. Size: S.

## B: the rules proven or removed

**B1. The census.** `packages/mcsm_game/tool/rule_census.dart` answers each census question of the design's rules
table and each of R2's 19 names, per episode of both seasons: data features from the typed JSON records, Lua calls
from the scripts' constants and call sites, dynamic cases from a counter at each rule's read site behind a session
flag, over each S1 episode's dump route headless. Check: the tool's own tests on synthetic records; each feature
found in S2's data where the rule's trace found it (the treasure room, Ep202 Ride C, Ep203's hallway); the result as
a table in the design, with the first route moment for each reached case. Size: M.

**B2. The rules no S1 data reaches.** Each rule whose census is none for every S1 episode becomes S2's one path: the
field and the false branch go and the formats doc gets the census as the fact for S1 (owner decision 2). Check: the
S1 dump routes' fingerprints and D1 unchanged; the S2 dump routes' fingerprints unchanged; the alloc lint's counts
do not grow. Size: S.

**B3. The oracle list, chores and walking.** For each reached rule of the chore engine and the walk (the ported and
not-traced ones of `chore/` and `game/walk/`), one GameApp.exe question at the census's moment through the Wine
oracle; for each answer a fact in `docs/formats/telltale/` and either the rule removed (the exes agree) or GameApp.exe's
side tagged. Check: per rule the oracle's log beside the port's at that moment; the S1 dump routes' fingerprints,
each moved one in the expected note with its oracle fact; the S1 episode check of each moved episode. Size: L.

**B4. The oracle list, sound, text and dialogs.** As B3 for the bridge's rules, `textShrinksToFit` and
`voicelessLinesSilent`.
Check: as B3, with the FMOD oracle where a rule decides a channel's start. Size: M.

**B5. The bindings both exes have.** For each of R2's 19 names that S1's scripts call: GameApp.exe's function traced
(the exe or the oracle) against Minecraft2.exe's; a name that behaves the same binds for both and loses its
`tracedIn`; one that differs gets its S1 binding with its tag. Names S1's scripts do not call keep `tracedIn` with
the census as the reason. Check: `unbound_census.dart` over the S1 dump routes before and after; the S1 fingerprints,
each moved one in the expected note. Size: M.

## C: S1's data in S2's form

**C1. Texture descriptions in the KTX2.** Every S1 sidecar's values are in its KTX2 (5,771 of 5,771 over the
treehouse and Ep101 to Ep108, `$MCSM_DATA/evidence/oneengine/ktx_vs_json.txt`). The sidecar was still a switch: the
runner handed every texture of a draw not in pulled form to `Assets.loadTextures`, which loaded it through the PNG
path only when its `.json` existed. After D1 that path already uploaded S1's BC1 and BC3 levels as stored from the
KTX2 beside the PNG, the other formats as RGBA8 texels, with the sidecar's `mipFiles` + 1 levels, which equals the
KTX2's level count (both count the levels the texture holds). Done: `sliceTextureInfo` reads the KTX2 alone; the
runner reads S1's textures as stored through the KTX2 path, the PNG path keeping the font pages until C2; the S1
material classification and Lua's mesh texture name read the KTX2's values; the slicer and `mcsm convert` write no
S1 `.json`; the registry's kind `rewrite` with its first rewriter `dropTextureSidecars`, folded into format 2's S1
step after the materials and before the programs, a season's before its balance, a packed overlay's archive written
again without the files and `assets.json` without their names (a test of both forms, `game_rewrite_test.dart`).
Checked: D1 identical to the reference 9dc8a6d6 (frames, events, audio, fingerprint) on clones of the treehouse, Ep101,
its female overlay and `s1` migrated with this tree, with a clone of S2 beside them for the UI mod's art and sounds;
the headless Ep101 route A to 1,200 s, two rounds each under the measure lock, game.total p50 0.98 and 0.96 ms before
against 0.98 and 0.99 after, 62.4 and 61.6 s wall against 64.9 and 63.0; the migration on the clones (5,771
descriptions dropped in `s1`, 333 in Ep101, 340 in its female overlay, 95 in the treehouse; 28 to 26 MB, 412 to 387
MB, 447 to 423 MB; `game check --files` reads 198,422 files with none damaged). C2 replaced the step's refresh by a
remake of S1's episodes; the season keeps the rewriter. Size: M.

**C2. S1's slice parity.** The `SliceSeason` switches `preloadPackages`, `preloadPackageRecords` and `overlays` go and
the font pages and the particle maps' formats are written for both seasons (P10 to P13). First a scratch slice of
each S1 episode into an agent's folder and its difference against the live episode, file by file; then the
migration its result calls for: `refresh` with the parts `preload`, `overlays` and `fonts`, or one `remake` of S1's
episodes with `--accept-changes` for the listed additions. S1's text draws read the page textures (the look's
`Assets`). Check: the difference list in the design; `mcsm game check`; D1 (taken again only for an invisible
rounding); the S1 dump routes; plan replays at the S1 corpus moments; the S1 episode check of each episode; the
migration on copies first. Size: L.

**C3. The voice lookup.** The flow host asks `SliceIndex.hasVoice` (P8). Check: the unit tests; the S1 and S2
fingerprints unchanged. Size: S.

## E: the end

**E1. The season required.** Every reader of the season goes through `sliceSeasonName`; a manifest without a season
is refused with its fix (R12); `defaultSeason` of `mcsm_paths` and `GameProfile` remain only for the tools' own
defaults of an install. The snapshot layout (R11) goes into the next `gameSnapshotVersion` bump that another change
needs, written into that change's brief. Check: the tests of the readers; `game check`; the corpus's chunk snapshots
taken again with that bump. Size: S.
Done: `sliceSeasonName` refuses a folder without a manifest and a manifest without a season, each with its fix;
`SliceIndex`, `route_plan` and the player's catalog read the season through it, `GameSeason.byName` takes a name and
`GameProfile.defaultSeason` goes; `defaultSeason` of `mcsm_paths` stays the tools' default season of an install's
folders. Every live episode's manifest holds its season (the seasons have no manifest), so no overlay changes and
format 2 is unchanged. fix-shaders-next does not bump `gameSnapshotVersion` (15), so R11 stays written for the next
bump. Checked: the tests of `mcsm_paths`, `mcsm_chore`, `mcsm_game`, `mcsm_look`, `telltale`, `tools/mcsm` and the
player (the fixtures' manifests name their season).

**E2. The close.** The episode checks of both seasons, one corpus run for the whole effort with its expected note,
`code_shape`'s season-name count lowered to what stays, runtime.md "Seasons" and pipeline.md "Season handling"
rewritten to the result, goals.md's goal closed into decisions.md with the design's decisions. Check: the corpus
gate; the docs' link check. Size: M.
Done without the corpus and the episode checks, which the landing runs: `code_shape`'s season-name count is 93, the
names that stay (the season tables, the readers of each exe's formats, the S2 shader slicing that the shader set owns
and S2 data tests named by season), already the baseline; runtime.md "Seasons" and pipeline.md "Season handling"
rewritten; goals.md's goal folded into decisions.md "One engine" with the design's decisions.
