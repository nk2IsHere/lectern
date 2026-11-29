# The player as a prismarine app

Status: spec, 2026-11-25; D1 landed (prismarine 81d7c6e), D2's command landed and the treehouse remade with it
(D1 identical, nothing stale). Track D of the [prismarine project plan](2026-11-24-prismarine-project-plan.md), after
track C's [game tree](2026-11-25-game-tree.md). The coordinator does the work itself.

## Where it starts

- `apps/mcsm_player/prismarine.yaml` names the engine release and the Flutter version, and has one asset step, the
  snapshot shadow.
- The [game folder](2026-11-25-game-tree.md) is live: each season and episode an overlay in `converted/game/`, each
  episode's `metadata.yml` listing the steps that made it, each with its commit (`provenance:`).
- Making an episode is three commands run by hand: `mcsm slice <install> --episode=… --views` into a staging folder,
  `mcsm cook --programs`, `mcsm game take`. Each episode's `provenance:` records them.
- A prismarine asset step is a command, an output folder and input paths whose bytes make its stamp. The game's
  inputs are the installs (13 GB for S1, more for S2): hashing them on every `prismarine run` would cost a minute or
  more, and mcsm already knows per part what is stale.

## The shape

**prismarine, two keys of an asset step**, generic for any app:

- `current: [command]`: run first; exit 0 means the output is current and the step is skipped. A step with it keeps
  no stamp of its own: its command decides, as mcsm's game folder does by episode. Without it, the stamp works as today.
- Progress lines: a line of the step's output that starts `progress: <done>/<total> <what>` is shown as the step's
  progress on the terminal (one line, rewritten), and in a log as it is. Other output passes through as now.
- A step that runs for hours must be safe to stop: prismarine runs it again from the start next time, and the step's
  own command skips what it finished. Nothing more is needed from prismarine.

**mcsm, `mcsm game`**, in `tools/mcsm`:

- `mcsm game [--season=s1|s2] [--episode=…] [--check]`: for each episode whose install is present (the installs as
  `mcsm_paths` finds them), stale or missing (a commit since the last its `provenance:` names changed the slicer code), it slices the
  episode into a staging folder, cooks its programs and puts it in the game folder over its season, `provenance:` the
  commit; one episode at a time, each put in whole or not at all, so a stop loses at most the episode in work.
- `--check` exits 0 when every installed episode is current, 1 otherwise, and prints what is stale.
- It prints `progress:` lines: the episode, then the slicer's own steps.

**The player's `prismarine.yaml`** gets the step:

```yaml
assets:
  game:
    run: [dart, run, mcsm_tool:mcsm, game]
    current: [dart, run, mcsm_tool:mcsm, game, --check]
    out: ../../data/converted
    out-env: MCSM_DATA
```

so `prismarine run --app=apps/mcsm_player` on a computer with the installs makes the game tree, cooks and starts the
game, and after a slicer change remakes only the stale episodes.

## Steps

1. **D1, prismarine's keys.** `current` and the progress lines in `prismarine_cook` and `prismarine_cli`, with tests,
   and the cook page of prismarine's docs. Landed through prismarine's gate; mcsm's pin moves to it.
2. **D2, `mcsm game remake`.** The command over the game folder, `--check` first. An episode without a `provenance:`
   commit reads stale; each is made current by a remake at main that is checked before it is taken: sliced whole into staging, its programs cooked, and taken in only when every file of the live slice comes
   out byte-identical (the remake only adds; its listings `manifest.json`, `symbols.json` and `audit.json` aside).
   A slice whose files differ stays as it is, with the difference recorded. The command makes that check itself:
   it takes a remake in on its own only where it adds, and `--accept-changes` takes one that changes the live slice;
   `--installs` names the installs' folder for a run from a worktree. Its first whole run remade the treehouse in 78
   seconds (D1 identical).
3. **D3, the step.** The player's `prismarine.yaml` gets the `game` step (2026-11-26: `mcsm game update`, after a step
   `mcsm` that compiles the tool to a kernel file; the update also cooks an episode's agents, symbols and branch table
   again when their records changed, skips remakes an overlay's `hold:` holds, S2's for now, and balances the seasons
   of the remakes it takes). Done (2026-11-26): the first run on the Mac, `prismarine cook --assets`, found the nine S1
   slices stale after the manifest's slicer changes, remade each at main (each only added, so each was taken in) and
   cooked the records of all 15 episodes, in 48 minutes under an 8 GB cap (2.8 GB peak); the next run skips the step in
   1.3 s. S1 needed no balancing: an add-only remake changes no version its season holds.
4. **D4, a fresh computer.** On the workstation, in a folder of its own, `prismarine run` with only the installs:
   the tree is made whole, cooked and the player starts. Its D1 and the S2 digests match the Mac's.
   The first run (2026-11-26) was a clean Ubuntu container with building.md's packages and Rust (the player's Linux
   build image), its home, data folder and checkouts empty, the installs mounted. It found:
   - `prismarine cook` ran the asset steps before fetching the engine, so the game step found no impellerc; now the
     cook fetches the engine first and asset steps get `PRISMARINE_IMPELLERC` (prismarine `4b08d62`).
   - rustup outside the home folder is a doctor problem with its fix (the image's), as building.md says.
   - Without Java the slices had no script views (unluac), and the cooked symbols missed their names; the asset step
     `unluac` now builds the jar from its pinned source, and a JDK joins the computer's requirements.
   - The gzip header of a shader bundle or a pool held the host's OS byte, so the same bundle differed between Linux
     and macOS; prismarine now writes it as unknown (`357a4af`).
   - Linux makes Metal bundles as source (no Metal compiler), the Mac as compiled libraries; both draw on a Mac.
   With those, S1 made whole from the installs on Linux (14.6 GB in the season, 2.5 GB in its episodes) held every
   file each episode reads as the Mac's, but the views, the symbols drawn from them, the asset lists naming the views
   and the bundles. The Vulkan bundles' contents are byte-identical. The second run (`fresh2`, with the JDK image, main at
   82aebd51) made the whole game from the installs in 8.5 hours (its asset steps; the Linux player then built in a
   minute and a half). Its S2 equals the Mac's file for file through the lookup (`compare_game.dart`: the treasure
   room and Ep201 to Ep205, 55,000 to 124,000 files each, none on one side only) but for the programs' build
   logs and 19 symbol names spelled with other case (`choices`, `Choices`): the symbol cook read the scripts in the
   file system's order, so the first spelling differed between Linux and macOS; it reads them sorted now. The set
   predates our program set (P1).
   The third run (2026-11-29, main at cbcbc6a8 in the same image) made S1 whole again from the installs, its season
   and episodes deleted first (`mcsm game update --season=s1`, 80 minutes), and compared it with the Mac's game folder
   copied beside it. It found three faults, now fixed:
   - A make cooked its scenes before its records, so every scene's stamp lacked `cooked/agents.json` and the next
     cook would have cooked all of them again; a make cooks the records first now.
   - Two of Ep103's scenes name `obj_TNTSuper` where the file is `obj_TNTsuper.glb`: Linux keeps case, so the cook
     left the super TNT out of Soren's valley and portal room. A name that differs from its file only in case now
     finds it on Linux (`sliceFileByCase`), as Telltale's names ignore case; S2 has one such name too
     (`obj_bannerJesseConBig`).
   - The cook then named the TNT's primitive by its file's spelling; it names S1's primitives by the GLB as the scene
     asks for it now, as the builder does.
   With those, all nine S1 episodes (22,015 to 50,511 files each) equal the Mac's file for file through the lookup,
   none on one side only, but for the Metal bundles (source on Linux, as above) and the programs' build logs. Not
   checked on that computer: the player's D1 (Vulkan against Metal differs in low bits by design) and S2 at
   cbcbc6a8.

## Checks

- prismarine's gate for D1; mcsm's gate and D1 for D2 and D3.
- An episode remade with no code change reads through the lookup byte-identical to before (`mcsm game remake`'s own
  comparison).

## Open

- S1's slices remade at main (2026-11-25, `remake-verify` in the coordinator's folder: slice, cook, compare, take):
  the treehouse and Ep101, 102, 104, 105 and 107 only add (clips, meshes, textures; Ep101 4 meshes and 82 clips) and
  are taken in, stamped; Ep106 and Ep108 follow (below). Ep101's clip audit then names 87 of its 235 gaps runtime-only (agents the game makes while it
  runs), and its audit test says so. Three were held, each a change of the slicer's to review before it was taken:
  - Ep106 and Ep108 leave out `skM0_idle_creeperStandA` on the bat's skeleton, a binding of the old rule for
    Lua-picked clips (`via lua-agent:skM0_bat.skl`) that `486e2a19d` replaced by the clip's best-covered skeleton: a
    wrong file gone: both remade and taken in, those two files allowed to go.
  - Ep103 lost `obj_TNTSuper`'s mesh node in Soren's valley and portal room: the walk reached the mesh first as
    `obj_TNTsuper` and wrote it under that spelling, while the agent names `obj_TNTSuper.d3dmesh`, and the scene
    matched the two by case. The manifest now names the file written, matched without case (`67a6d42d`), and Ep103
    was remade with it and taken in: its two scenes hold the same nodes in another order, the mesh the same bytes.
- S2's slices won't remake as adds-only: their programs refresh bundled new shards after each effect's last, which
  a whole slice bundles otherwise. Their remake is checked by plan digests and captures instead.
- The treasure room remade at main (2026-11-25, under `dart run`: 23 minutes to slice, 11 to cook; a compiled `mcsm`
  stopped in the shader stage until `f51ae332`) differs from the live slice of 2026-11-08 throughout: 1,218 meshes,
  particles, audio and the shaders, and its plan digests on the 2026-11-04 route (`runs/20261104-075436`, 5–45 s;
  `evidence/onebuilder/s2tr-live.txt`, `s2tr-remake.txt`) all differ. S2's slices take a remake only after captures
  against Minecraft2.exe say which of those differences are the slicer's fixes. The owner chose that path (2026-11-25): capture sets of remake, live slice and exe, the treasure room first.
  Done (2026-11-26): set A1 captured from the live slice and from a remake, scored against the exe's frames with the
  subtitle band masked. Wherever a shot aligns with the exe's (34 of 90 frames; past the chore's end the shots drift),
  the remake is as close or closer: a mean error of 2.02 levels against the live slice's 2.98, at 32.3 s 0.50 against
  5.15. The live slice drew the floor unlit where the exe and the remake light it (`$MCSM_DATA/evidence/s2remake`).
  S2 was then made whole at `1c8d0003` on the workstation (the six slices side by side, 0 failed; 29.3 GB in the
  season, 10.6 GB in its episodes, from 43 GB) and replaced the live S2, whose `hold:` went with it; its treasure
  room scores 2.02 as the remake did.

- A stale part is remade by slicing the whole episode, then taking only what changed: the slicer has no per-part
  entry yet. Per-part slicing is the next speed step once `game` runs.
- The GUI for the command comes with the launcher of the production goals.
