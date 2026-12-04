# The player made production grade: plan

The design is in [the production design](2026-12-03-production-design.md). Each step below fits one agent and ends
with its check. The steps of a letter run in order; the letters run side by side where their inputs allow. Step M1
needs no owner decision and is done with the design. The owner decided the design's product questions on 2026-12-03
(the design's "Decisions"); the setup's pages follow the mockups in `$MCSM_DATA/evidence/prod/mockups/`.

## M: migrations

**M1. The format version and the registry (done with the design).** `gameFormat` and `overlayFormat` in
`mcsm_paths`; `format` in the slicer's manifest; `format:` in each `metadata.yml` that `build`, `take`, `remake` and
`update` write; the registry, the plan of an overlay and the runner in `tools/mcsm/lib/src/game/game_migrations.dart`
and `game_migrate.dart`; `game update` runs the migrations and `--check` lists them; `mcsm game migrations [--json]`.
Check: the tests of `tools/mcsm` and `mcsm_paths` on synthetic overlays (the chain, the cook version pin, the folded
plans, each kind with a fake slicer, a run again after a crash, `--check`).

**M2. The player reads the format.** The main menu's catalog reads each overlay's `format`, `migrating` and
`compatible`. An overlay below the player's format, one with `migrating:` and one of a newer incompatible format each
get their own line on the Episodes page in place of Play, with the way to fix it (Settings, Game). Check: widget tests
of the three cases over synthetic game folders; an unattended run on a copy of the treehouse with each key set.

**M3. Refreshes of packed overlays and the female overlays.** A refresh on a packed episode without unpacking it
whole: the parts' files written loose into a copy of only the touched folders, then folded into the episode's
archive by `take`. The female overlays get their slice arguments from their episode's with `--jesse=female`;
`metadata.yml` records an overlay's slice arguments (`slice:`) when the tools make it. Check: a refresh of
`textures` on a packed copy of the treehouse reads every file through the lookup as an unpacked refresh does; the
runner's tests on a synthetic female overlay.

**M4. The commit rule as a reminder.** `game update` stops remaking on slicer commits; `--check` prints the commits
since an overlay's last step with "register a migration if its output changed" and exits 0 on them alone. The
player's `game` asset step then runs only for a missing season, pending migrations and stale records. Check: the
update's tests; `prismarine run` on the live folder after a pin bump makes nothing.

**M5. `compatible`.** Each migration's `breaks`, the runner writing `compatible:`, the registry's test that a mark
does not break. Check: the runner's tests; M2's case of a newer compatible folder plays.

## S: the setup

**S1. Finding and checking the installs.** A pure-Dart library (`packages/mcsm_setup`) with the store searches of
the design (Steam's library folders, GOG's registry and folders, Heroic, Lutris, Wine prefixes, CrossOver bottles,
`$MCSM_INSTALLS`) and the checks in their order, each with its own message. The table of traced builds in
`GameProfile` from the installs we have. Registry reads on Windows through `win32_registry`. Check: tests on fake
folder trees and fake registry values for each store and each failed check; a run on the Mac's, the workstation's
and the Windows build VM's installs.

**S2. The setup's look from the installs.** The UI kit's files read straight from the S2 install into `setup/ui/`
of the data folder; S1's font and the UI mod's textures without S2; the system font before any install. Check: the
kit loads from each of the three and a shot of the Games tab in each look, looked at full size.

**S3. The setup's pages.** The Game Setup screen with its four tabs and the Settings tab Game, on
`UiSettingsScreen`, from the approved mockups. Check: widget tests per tab and state at 1280 by 720 and 1920 by
1048, shots looked at full size beside the mockups.

**S4. The making from the player.** The player starts the `mcsm` tool as a child process with the setup's choices,
reads its `progress:` lines into the Conversion tab, writes `setup.json`, pauses and stops the tool, checks the space
before each episode and gives each known failure its message. Check: tests with a fake tool that prints progress,
fails in each known way and crashes; an unattended run that makes the treehouse from the Mac's installs into a
scratch data folder.

**S5. Paths of a release.** The data folder per OS, `settings.json` with the game folder's path, the tools found
beside the player's executable (`Contents/Helpers/` on macOS, `tools/` elsewhere) before a checkout's. Check: tests
of the path rules on each OS; the player started from a copied bundle finds its tools.

**S6. A season playable from its first episode.** `mcsm game update` makes a season episode by episode: the first
made episode builds the season, each later one is taken and the season balanced. Staging is packed and a staged
slice whose cook finished keeps `made.ok` for a resume. Check: S1 made this way from the installs on the workstation
equals a whole make file for file through the lookup (`compare_game.dart`); a make stopped in its third episode
resumes without slicing the first two again.

**S7. The checks of the made folder.** The Ready tab's fast checks and the full `mcsm game check` behind its button.
Check: tests on a synthetic folder with each fault; the live folder's copy passes.

## R: releases

**R1. The name.** Lectern in the window title, the macOS product name, the Windows resources and the About page; the
bundle id `tools.kot.nik.lectern` on macOS and as the Linux application id; the description of the design in each
place that shows one; the old macOS preferences and Linux settings read once and copied.
Check: a build per OS shows the name; a player of the old id keeps its options.

**R2. The tools in the bundle (after J4).** `dart build cli` of `tools/mcsm` with its native assets, impellerc of the
engine with its `shader_lib/`, the mods and the shader sources that the tools read, each copied in by the release
script of its OS in `tools/release/`; `McsmRelease` and `mcsmRoot` of `mcsm_paths` find them from the running
program; `mcsm game update` runs without a checkout. Sizes measured and written into the design. Check: the bundled
`mcsm` slices the treehouse from the installs on each OS, byte-identical to a checkout's slice.
Status: done on Windows and macOS: the bundled tool, run from outside the checkout, and the checkout's tool made the
treehouse with 22,105 files each, all equal but the two `build.log` files, which record impellerc's path. On
Windows the treasure room, with S2's shader stage and 18,412 bundled shaders, has 53,115 files each, equal in the same
way. On macOS the x64 tool, built with an x64 Dart SDK under Rosetta, ran `game update --check` under Rosetta on a
clone of the live game folder and read an archive. On Linux the treehouse is equal in the same way.

**R3. The bundles.** The `.dmg` on the Mac (universal), the zip on the Windows PC, the AppImage and tarball in the
workstation's container, each with its SHA-256, from a gated commit of `main`. Check: each bundle starts on a
computer without a checkout, the Flutter SDK or Rust.
Status: the `.dmg`, the zip, the tarball and the AppImage built from the branch and started from copies outside the
checkout with no SDK on `PATH`: each found its tools and the game folder's mods (`hdr`, `ui`) and drew the main menu
(Metal; Vulkan in session 0 on Windows and on a headless GNOME Shell on Linux). `game update --check` of the bundled
tool called the game folder current (a copy of the live one, the workstation's shared one). The Linux bundles were
built in the container of `tool/linux/Dockerfile` (Ubuntu 24.04) and need glibc 2.38 or newer. Release 0.1.0: the
`.dmg`, the tarball and the AppImage were built from the gated `main` (4b47b4f5b) with the release scripts' commits
and checked the same way, the setup over an empty data folder too; the Windows zip waits for the workstation under
Windows. On a copy with the download's quarantine `spctl` rejects the ad hoc signature and `syspolicy_check` calls the
missing notarization fatal. An Intel Mac, a computer that never had the SDKs or Rust, the Gatekeeper dialog on screen
and SmartScreen on a downloaded copy are open.
CI: `.github/workflows/release.yml` builds every bundle from a pushed tag `v<version>` on GitHub's runners (macOS
universal, Linux and Windows for x64 and arm64) on the engine of `prismarine.yaml`, checks each with
`tools/release/check.sh` and makes a draft release with `SHA256SUMS`; the owner signs `release.json` with
`release-json.sh --fetch --upload` and publishes. The macOS job's steps ran on the Mac and the Linux x64 job's in the
container of `tool/linux/Dockerfile`: the bundles were built from the branch and each check passed, the player
reaching the setup's main menu on Metal and on Vulkan with Mesa's llvmpipe under headless mutter, the bundled tool
starting natively and under Rosetta. The workflow has not run on GitHub. The engine archives of prismarine5 for
linux-arm64 and windows-arm64 hold no impellerc, and their jobs stop at the engine step until an engine release packs
an impellerc for arm64.

**R3b. The README for players.** Once the first bundles are released, the README's Getting started splits in two:
For players (download the bundle of your OS, open it, the setup does the rest) and For developers (today's steps:
prismarine, the build, `game update`) (the owner, 2026-12-03). Check: check_links; the README rendered as GitHub shows it.
Status: done (2026-12-04), after 0.1.0 was published: For players links the latest release and its notes.

**R4. A fresh computer per OS.** The owner runs it, on Windows and Linux on the workstation and on this Mac, once the production work is done; Intel Macs are checked under Rosetta only (the owner, 2026-12-03). From the bundle alone: the setup finds the installs, makes the whole game and the
D1 reference matches (Vulkan against Metal within its tolerance). Check: the D1 compare and the season's digests
against the Mac's game folder.

**R5. Metal without Xcode.** Ep201's first scenes on a Mac whose Metal bundles are source: the first use of each
program measured. Check: frame times of the first minute against compiled libraries; above a visible hitch, the
setup's offer of Apple's Metal toolchain.

## J: script views without Java

**J1. The symbols from the bytecode.** The symbol cook takes the scripts' string literals from the constants of the
Lua 5.2 bytecode, read by `packages/telltale`'s loader, in place of the views' quoted strings. Small: one reader of
the constant tables and the cook's change. Check: `cooked/symbols.json` of every episode of both seasons
byte-identical to the live one (a cook into copies of the records only).

**J2. The decompiler's reader and its control flow.** A Dart decompiler in `packages/telltale` for the Lua 5.2 that
the shipped scripts use: the function tree, the registers and the blocks of the control flow (loops, branches, gotos
and breaks), after unluac's `parse` and `decompile` packages (MIT, about 1,500 and 6,200 lines of Java). Large: the
largest step of the plan, it may split into two agents at the boundary of the blocks. Check: the block trees of every
script of both seasons against unluac's, through a debug dump that the port and a patched unluac both print.

**J3. The decompiler's expressions and text.** Expressions, assignments, tables, closures, upvalues and varargs, then
the text in unluac's layout. Check: every script of both seasons decompiled by both. Equal texts, or each difference
listed with its reason and the port's view compiled back by `prismarine_lua_native` to bytecode equal to the
shipped one; the cooked symbols unchanged.

**J4. Java gone.** The slicer writes the views with the port; the `unluac` asset step, `tool/build_unluac.dart` and
the JDK in building.md, doctor and the Linux image go. Check: a slice of the treehouse and of Ep201 equal to the
live ones file for file (the views by J3's list); `prismarine run` on a computer without a JDK.

## U: the updater

**U0. The repository made public.** The mcsm repository becomes public before the first release for testers (the
owner, 2026-12-03): history and docs checked for private material (`privacy_check --strict` over the whole tree),
then the owner switches it. The updater reads the public releases without a token. Check: an unauthenticated read of
the latest release and one asset.
Status: `privacy_check --strict` is clean over the tree. The history holds private material that only a rewrite
removes (the owner's call): the Windows VMs' password in two commits of October, the machines' host names, home
paths and storage mount in older docs and scripts, and Claude's co-author lines in about 700 commit messages. The
unauthenticated read waits for the owner's switch.

**U1. `release.json` and its signature.** The private release script writes it from the registry
(`mcsm game migrations --json`) and the bundles and signs it with the owner's Ed25519 key; the player checks it with
the public key through an established library (the Dart package `cryptography` or the Rust crate `ed25519-dalek`
behind `prismarine_cargo`). Check: tests with a test key: a good file, a changed byte, a wrong key.
Status: done with `cryptography` (pure Dart, the same code in the player, the tool and the tests). The tests cover a
good file, a changed byte, a wrong key, a missing signature and RFC 8032's first test. The key is in the private
repository's `secrets/release.env`, its script in `release/release-json.sh`.

**U2. The check and the download.** The daily check, the main page's line, the Game tab's rows with the download's
progress, Update from File. Check: tests against a local HTTP server: a newer, an equal and an older version, no
network, a slow server, a bundle whose SHA-256 differs.
Status: done; `mcsm_update`'s and the app's tests cover each case and the rows' shots were looked at in each state.

**U3. The swap.** `mcsm self-update` on each OS: wait for the player, move the old bundle to `versions/`, move the new
one in, start it; Go Back to <version>. Check: on each OS, an update from a bundle of the version before and a go
back; on macOS, the quarantine attribute of the downloaded app checked.
Status: `packages/mcsm_update/tool/update_check.sh` (macOS and Linux) and `update_check.ps1` (Windows) install the
older bundle, serve the newer release on 127.0.0.1 and drive the update and the go back through the main menu. Done
on macOS with two bundles of the branch, 0.1.0 and 0.1.1: the app downloaded by the player has no quarantine
attribute, `spctl` rejects its ad hoc signature and macOS starts it without a question. Done on Linux from the tarball and from the AppImage, built in the
workstation's container, on a headless GNOME Shell. Windows waits for the workstation under Windows.

**U4. An update with migrations.** The release before and this one on each OS, a game folder made by the one before,
the update applied: the migrations run with progress and the game plays. Check: D1 on the migrated folder.
Status: waits for two real releases. The check: install the release before on each OS and make its game folder, sign
the new release's `release.json` with `release-json.sh`, run `update_check.sh` or `update_check.ps1` against its
folder (a published release needs no local server: the older player finds it by itself), then open Settings, Game, run Update Game Folder
and take D1 on the migrated folder.
