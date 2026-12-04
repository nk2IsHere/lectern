# The player made production grade

## Goal

The last items of the goal "Production grade" in [goals](../../memory/goals.md) belong together. A player of the
game downloads one release for macOS, Windows or Linux, points it at their own installs of Season One and Season Two
and gets a game, with a first-run setup that is easy to follow. Later releases update the player and bring the
existing game folder forward without slicing it all again. This design covers the player's name and description,
the setup inside the player, the release bundles, the updater and the migrations of the game folder. The plan is in
[the production plan](2026-12-03-production-plan.md).

Decided before this design (decisions.md): the main menu is the in-app launcher with the saves and the settings, in
S2's look; one game folder `converted/game/<overlay>/` holds the seasons and episodes as overlays with their
`metadata.yml`, packed into `<overlay>.zip` and `cooked.zip` by default with loose files over them; mods come in two
tiers; `prismarine build` makes the player; only the owner names and publishes engine releases. Player releases are
published by the owner too: the repository holds the packaging and the scripts that build the bundles and the owner
publishes them with the private tools.

The parts that need no product decision, the format version of an overlay and the migration registry with its
runner, are built with this design ("Migrations", below). The owner decided the product questions on 2026-12-03
("Decisions", at the end); the rest follows the plan.

## The player today

- The app is `apps/mcsm_player`, built by `prismarine build` or `prismarine run`. Its macOS product name is
  `mcsm_player`, its bundle id `dev.mcsm.mcsmPlayer`, its pubspec version 0.1.0. The macOS release app is 44 MB:
  the engine framework 23 MB, the AOT snapshot 15 MB, the native libraries 6 MB.
- The game folder is made by `mcsm game update`, the player's `game` asset step, from installs in `s1/` and `s2/`
  beside the repository or in `$MCSM_INSTALLS`. It runs from a checkout: the tool is compiled to a kernel file and
  run by the SDK's `dart`. The S2 shader stage needs the patched engine's `impellerc` and Metal libraries need
  Apple's Metal compiler. The script views need a JDK for unluac and the symbol cook draws names from those views.
  A release carries no Java: the decompile step is ported (below, "Script views without Java").
- Making the whole game took 8.5 hours on the workstation's Ryzen 7 5800X in a container (the player-as-app spec,
  D4), most of it S2's shader bundles. S1 alone took 80 minutes there. The game folder holds 17.1 GB for S1 and
  45.6 GB for S2 as files, about 25 GB packed.
- The data folder is `$MCSM_DATA`, else `data/` of the repository. A release has no repository.
- An overlay's `metadata.yml` records its provenance: the steps that made it, each with the commit of its code.
  `mcsm game update --check` calls an episode stale when a commit since its last step touched the slicer's sources
  (`game_remake.dart`'s list). Commits that change no output make every episode stale: the live `ep101` carries 15
  steps that only say "current at <commit> without a remake" (pipeline.md, open items). A release has no git history
  to compare against.

## Name, title and description

The window title, the macOS product name, the Windows file description, the Linux application id and the About page
take one name. The repository, its packages, its commands and its variables stay `mcsm`. The app's own title holds
no trademark beyond the factual reference to the original game in its description. The icon stays the prismarine
warrior's head of decisions.md, a work of ours.

| Name | Reasons | Risks |
|---|---|---|
| Retold | Says what the project is: the same story again, on a new engine. Short, easy to say in any language. | A common word: other products use it. Needs a search of the US and EU trademark registers before use. |
| Lectern | The stand that holds a book while one reads it: a player of stories. A plain English noun. | Also a block of Minecraft, which may read as a claim of affiliation. |
| Prismarine Stories | Ties the app to its engine and to its icon, the prismarine warrior. | Blurs the app with the toolkit. Prismarine is also a block of Minecraft and the name of an unrelated open source project (PrismarineJS). |
| mcsm | Keeps the name that the repository, the commands and the docs use. No rename anywhere. | Reads as an abbreviation of the trademarked title. Lower case is unusual for an app's title. |

The name is Lectern (the owner, 2026-12-03). The window title is "Lectern". The description names the original game
once, as the fact a player needs to know what Lectern plays. It is the same in every place that shows one:

> Lectern plays both seasons of Minecraft: Story Mode from your own copies of the games, with a new engine for
> macOS, Windows and Linux. It comes without any game files. Its setup converts the files of your installed games on
> your computer. Lectern is a fan project. It is not made or approved by Mojang Studios, Microsoft or the makers of
> the original game.

The short form, for a release page, a window's tooltip, the Windows resources and the macOS app's information: "Plays
Minecraft: Story Mode from your own copies of the games, with a new engine." The About page's first row is Lectern
with the player's version, in place of the game's Build Version line, and the long form in its panel. Every text of
the setup and the About page follows the [writing rules](../../memory/writing.md) for a player: plain sentences,
everyday words, no terms of the tools (slice, cook, records, archives, format numbers); the owner approved them in
`$MCSM_DATA/evidence/setup/wording.md` and its sheet `mockups/wording_v2.png`.

The bundle id is `tools.kot.nik.lectern` (the owner, 2026-12-03): the macOS bundle identifier and the Linux
application id. The change from `dev.mcsm.mcsmPlayer` moves the macOS preferences and the Linux application id: the
player reads the old places once and copies them.

## The setup

### Part of the player

The setup is part of the player, not a separate app. The main menu is the launcher, the saves and the settings. The
setup is one more page of it:

- A first start without a game folder opens the setup in place of the main page.
- The main menu's Settings gets a tab Game with the same rows afterwards: the installs, the game folder, a check of
  the folder, a season added later, the female Jesse overlays and the updates.
- The heavy work runs in a child process, the release's `mcsm` tool, as it runs today from `prismarine run`. A crash
  of the slicer or a memory cap ends that process and not the player. The player reads its `progress:` lines and its
  log. A separate app would add a second window, a second build and a second update for the same rows.

The setup's screens use the settings screen of `mcsm_ui` (`UiSettingsScreen`): the breadcrumb Game Setup, a tab per
step, rows on the left, the panel on the right with the focused row's description and example and the hint line at
the bottom. Keys, mouse and pads work as on every other page of the menu.

### The look before a game exists

The UI kit reads S2's fonts, textures and sounds from the game folder, which a first start lacks. Once an install is
found and checked, the setup has the `mcsm` tool read the files of the install's main menu into `setup/ui/` of the data
folder (`mcsm setup ui <install> --audio`), each in the form the slicer gives it:

| Install | Fonts and textures | Sounds | Time on the Mac |
|---|---|---|---|
| S2 | Its fonts, the menu skin's textures, the pads' glyphs and Episode 1's key art (2.4 MB) | The banks of the project's and the menu's bank maps: Master Bank, Common with the menu's music and UI sounds, Menu (389 MB) | 18 s |
| S1 alone | Mojang Bitmap in three sizes, which stands in for each S2 font by its size; the UI mod's own textures (`mods/ui/s2`, our works) and plain stand-ins for the skin | S1's banks of the same maps: Master Bank, Common, Common Streaming, Menu, Menu Streaming (120 MB), with S1's events of the same UI sounds and S1's menu music | 8 s |

The files are the season's own, byte for byte. Each bank's folder records the SHA-256 of the bank and of the strings
bank that named its events (`source.json`), and the slicer takes a folder whose record matches in place of converting
the bank again: S2's Common bank is converted once, not again for each episode. Once the game folder holds the
season, the setup deletes the look's sounds and the menu plays the season's copy; the fonts and textures stay. The
mockups show the setup in S2's look.

Before any install is found, the setup draws with a kit of our own, as a release holds no game art (the owner,
2026-12-03): the panels, rows, buttons, dropdown, checkbox, slider, tab bar and hint keys drawn by us in the flat style
of S2's menus, made and not traced from any game texture, by `apps/mcsm_player/tool/made_kit/make_kit.py` into
`mods/ui/made/textures/` (the UI mod's `made:`), which writes each picture
under the name and size of the kit's texture it stands in for; a pixel font under the SIL Open Font License
(Monocraft, `apps/mcsm_player/assets/fonts/` with its licence in `assets/notices/`), credited in Credits, Licences; our logo and our own art of `mods/ui` behind it.
The setup has no sound in this state. Once an install is found, the setup reads the real kit from it as above and the
look switches.

With only S1 installed (decision 4), the main menu behind the Flutter pages is S1's own 3D main menu scene, live in
the renderer with its music, as S1's menu is in the shipped game, in place of S2's key art and music: the live
backdrop's session of S1's first episode runs with its audio on, so S1's `Menu_Main.lua` shows `adv_keyArt101.scene`
with its camera chore `ui_keyArt101.chore` and its `Menu_Main_Start` adds `ui_bgMusic_menuMain.scene`, which plays
`event:/Music/101/mus_ivorLight_MainMenu`; the kit stays
S1's font with the UI mod's own textures. Once S2 is converted, the menu takes S2's look. With both seasons converted,
Settings, Display has a row Main Menu Look (Season Two by default, or Season One with S1's scene, music and font),
which applies at once and is kept with the player's options; with one season it shows that season and cannot change.

### Flow

The setup has four tabs. Every tab can be shown. A row that needs an earlier tab's step is disabled with the
reason in its panel, such as Continue before any install passes its checks.

1. **Games.** One row per season. The setup searches the places of the stores at its start (below) and shows each
   season's install with its store, its path and the result of its checks. Each row has Choose Folder (the system's
   folder picker) and, where several installs are found, a list to pick from. A season without an install shows
   "Not found" and stays optional: one season is enough to play.
2. **Game folder.** The place of the game folder (default: the data folder), with the free space of its disk and the
   space needed, during the conversion and after. Rows: the folder, its form (Packed; Files only with Enable Developer
   Options), the seasons to convert (both by default), female Jesse (on by default, with the space and time it adds)
   and Parallel Tasks, the number of slicer jobs (by default from the computer's cores and free memory).
3. **Conversion.** A first row for the menu's sounds of the setup's look ("The look before a game exists"), done
   before the episodes start, then one row per episode with its state and its steps: read from your game files, story and scenes
   converted, graphics prepared, saved to the game folder, checked (the slice, the records' cook, the programs' cook,
   the packing and the check). The focused row's panel says the step in words with its own progress, such as
   "Preparing the graphics: 2,968 of 4,829 done."; Show Log has the tool's lines. Rows at the top show the progress
   of the whole conversion, the time spent and the estimated time left. Buttons: Pause (ends the tool after the step
   in work), Stop and Show Log. The menu's main page opens with Continue and Episodes once a season's first episode is
   ready, while the rest goes on being converted.
4. **Ready.** The checks of the made folder (below) and one row per season with its episodes and its size, then Play.

### Finding the installs

The slicer reads the Windows build of each game: the archives in `Archives/` and the exe, whose symbol table, Lua
registration table and Enlighten bases the slicer takes (`exeBytes` of `slice_job.dart`). The setup looks for a
folder that holds `GameApp.exe` (S1) or `Minecraft2.exe` (S2) beside `Archives/`:

- Steam: every library folder that `steamapps/libraryfolders.vdf` lists, under `steamapps/common/`. The Steam folder
  is `C:\Program Files (x86)\Steam` or the registry's `SteamPath` on Windows, `~/.steam/steam` and
  `~/.local/share/Steam` on Linux (Proton's Windows builds), `~/Library/Application Support/Steam` on macOS.
- GOG: the registry's `HKLM\SOFTWARE\WOW6432Node\GOG.com\Games` on Windows, the default `C:\GOG Games` and
  `C:\Program Files (x86)\GOG Galaxy\Games`; on Linux the default prefixes of Heroic and Lutris.
- Wine and CrossOver: `drive_c` of the default Wine prefix and of each CrossOver bottle on macOS and Linux, searched
  with the Steam and GOG paths inside them.
- The folders `s1/` and `s2/` beside a checkout and `$MCSM_INSTALLS`, as today.
- Any folder the player chooses.

Each candidate is checked in this order and the first check that fails gives the row its message:

| Check | Message on failure |
|---|---|
| The folder holds the exe of a season | "This folder does not contain Minecraft: Story Mode. Choose the folder that holds GameApp.exe (Season One) or Minecraft2.exe (Season Two)." |
| The exe is the Windows build (a PE file) | "This is the Mac version of the game. Lectern needs the Windows version. Install it with the Windows download of Steam or GOG, then choose its folder." |
| `Archives/` holds the archives the season's boot names | "<n> of the game's <m> files are missing, such as <name>. Use your store's option to verify or repair the game files, then search again." |
| The exe's SHA-256 is one of the builds the slicer is traced on | "Lectern does not know this version of the game, but it found everything it needs in it." (a warning, below) |
| The slicer's exe probes find the registration table, the symbol table and the Enlighten bases | "Lectern cannot use this version of the game. Install the game from Steam or GOG, then search again." The probe that found nothing goes to the log. |
| Each archive opens and its index decrypts (`mcsm verify`, the indexes only) | "The game file <archive> is damaged. Use your store's option to verify or repair the game files, then search again." |

The builds the slicer is traced on are a table in `GameProfile`: a season, a store, the exe's SHA-256 and the
traced version, from the installs we have. A build outside the table that passes the probes is used with the
warning. A store whose build differs from ours joins the table once an episode made from it plays through its
corpus route.

### Space

Before the making starts, the Game folder tab compares the free space of the folder's disk with the peak need: the
packed result of each season chosen, the staging of the largest episode in work, the shard cache, the setup's
sounds (0.4 GB from S2, 0.12 GB from S1 alone, until their season is made) and 2 GB to spare.
The numbers come from a table of measured sizes per season and form, updated by the release script from the last
made folder. The conversion checks the space again before each episode.

The first numbers, from the measured folders, are below. A female overlay is about 1.5 to 2.4 GB of files an episode
(Ep101's 1.5 GB with its programs), packed at the game's ratio (64.2 GB of files to 24.9 GB of archives) to about
0.8 GB. The female overlays are on by default, which makes the default need about 35 GB:

| Choice | Game folder, packed | Peak while making |
|---|---|---|
| S1 and S2, male Jesse | about 25 GB | about 40 GB |
| S1 and S2, both Jesses (default) | about 35 GB | about 50 GB |
| S1 alone, both Jesses | about 13 GB | about 20 GB |
| S2 alone, both Jesses | about 22 GB | about 37 GB |

A female overlay is a whole slice and cook of its episode. Its shader shards are mostly the male episode's, which the
shard cache gives without a compile. The shards were most of the 8.5 hours of the whole game on the workstation.
The female overlays then add between a third and the whole of the male episodes' time, to be measured in plan step
R4. The Game folder tab shows the estimate for the computer from the release's table of step times. Below the need,
the conversion pauses with "The disk of <folder> has <n> GB free, and the next episode needs <m> GB. Free some space,
then choose Continue." Staging goes on the game folder's disk. A rename then puts a made episode in place.

### Microsoft Defender

On Windows, Microsoft Defender scans each file that the making writes and each start of impellerc. On the workstation
under Windows it was the busiest process while S2's shaders bundled. An exclusion of the game folder needs an elevated
PowerShell. It stays the user's choice. The Game folder tab on Windows shows it as an optional hint with the command,
with the data folder filled in, such as:

```powershell
Add-MpPreference -ExclusionPath "D:\Games\mcsm-data"
```

The hint gives the gain once it is measured on a made season with and without the exclusion.

### Resume after a crash

The making is a list of episode steps, each one put in place whole or not at all, as `mcsm game update` does today.
The setup writes its choices and the list to `setup.json` in the data folder. A start that finds `setup.json`
unfinished opens the Conversion tab with Resume. The episode that was in work starts again from its slice. A staged
slice whose cook finished is kept and taken without slicing it again: the stage writes `made.ok` beside it after its
last cook.

### Checks of the made folder

The Ready tab runs the fast checks: each episode's overlay reads through the lookup (its manifest, its asset list,
its cooked records), each cooked scene has the current cook version, the format of every overlay is the player's,
and a headless open of each season's first scene runs a few seconds of the sim with no error. `mcsm game check`,
which reads every file, is a row with its own button: it takes minutes.

### Errors in plain words

Each failure gets its own message, given where the code knows the cause, with the step and the fix ([writing
rules](../../memory/writing.md) "Error messages and log lines"). Examples:

- "Episode 3 stopped. The disk is full. Free <n> GB on <disk>, then choose Continue."
- "Episode 3 stopped. The computer ran out of memory. Close other programs or set Parallel Tasks to 2, then choose
  Continue."
- "Season Two, Episode 1 could not be converted. A part of Lectern did not start (<reason>). Install Lectern again."
- "Season Two is no longer where it was installed. Choose its folder again on the Games tab."

A failure the code does not know shows the tool's last lines and Show Log, which opens the log in the system's
viewer. Logs go to `logs/setup-<date>.log` of the data folder.

## Releases

### Contents

A release is one bundle per target with the player, its engine and the tools the setup runs. It holds no game data.

| Part | Source | Size on macOS (universal) | Size on Windows (x64) | Size on Linux (x64) |
|---|---|---|---|---|
| The player and its engine | `prismarine build <os> --release` on the release of `prismarine.yaml` | 90 MB: the engine 46, the AOT snapshot 31, the native libraries 13 | 59 MB: the engine 20.5, the AOT snapshot 15.6, ICU 10.4, the native libraries 6, the C++ runtime 0.8 | 73 MB: the engine 17, the AOT snapshot 16, ICU 11, the native libraries 28 |
| The `mcsm` tool | `dart build cli` of `tools/mcsm`, with its native library (the archive library) | 26.6 MB, one for each CPU | 12.7 MB | 17 MB |
| impellerc | the engine's host build, with its `shader_lib/` | 23 MB | 5.7 MB | 8.6 MB |
| The mods | `mods/ui` and `mods/hdr` without their Dart packages, which are compiled into the player | 9.6 MB | 9.4 MB | 9.8 MB |
| Shader sources and notices | the effects of `mcsm_convert`, the shaders of `mcsm_look_scene`, the packages' notices | 1 MB | 0.5 MB | 1.1 MB |
| Licences | the player's licence page, the engine's and each package's | – | – | – |

Measured on prismarine4 (2026-12-03): the macOS app is 151 MB in a 68 MB `.dmg`, the Windows
folder 82 MB in a 40 MB zip, the Linux folder 108 MB in a 45 MB tarball and a 41 MB AppImage. The Dart SDK compiles no macOS x64 program on an arm64 Mac, and lipo does not join two
Dart programs into one file. The macOS app holds the tool of each CPU and a launcher that starts the one of the Mac's
CPU. The script builds the x64 tool with the `dart` of an x64 SDK of the same version under Rosetta (`$DART_X64`).
The Linux bundles need glibc 2.38 or newer, that of the container's Ubuntu 24.04. Linux and Windows have a bundle
for arm64 too, built on GitHub's arm64 runners.

- **macOS:** `Lectern.app` with the tools in `Contents/Helpers/`, in a `.dmg`. Without a Developer ID, the app has an
  ad hoc signature and macOS refuses it on first open until the player allows it in System Settings, Privacy &
  Security. Notarization needs the Apple Developer Program. It comes before a public release.
- **Windows:** a zip of the folder with `Lectern.exe`, the engine's DLLs, `data/` and `tools/`. Unpacked anywhere; no
  installer and no administrator rights. Without a code signing certificate, SmartScreen warns on first start.
- **Linux:** an AppImage with the static runtime (no libfuse2 needed) and a tarball of the same folder. Built in the
  container of `tool/linux/Dockerfile`, Ubuntu 24.04 today; an older LTS that the engine builds on widens the glibc
  that it runs on.

The data folder of a release is `~/Library/Application Support/Lectern/` on macOS, `%LOCALAPPDATA%\Lectern\` on
Windows and `$XDG_DATA_HOME/lectern/` (by default `~/.local/share/lectern/`) on Linux. `$MCSM_DATA` still wins and a
checkout's `data/` still serves a developer's run. The game folder may be elsewhere: `settings.json` of the data
folder records its path.

Apple's Metal compiler is part of Xcode, which most players lack. Without it the setup writes S2's Metal bundles as
source, as Linux does today and the engine compiles each program at its first use. The plan measures that first use
on Ep201. A cost that shows in play makes the setup offer Apple's Metal toolchain download (`xcodebuild
-downloadComponent MetalToolchain`) on the Game folder tab.

### Building and the version

A release is built by the script of its OS in `tools/release/` (`macos.sh`, `windows.ps1`, `linux.sh`, described in
[player](../../areas/player.md) "Releases"): `prismarine build` for the target, the `mcsm` tool built by `dart build
cli` with its native library, impellerc of the engine with its `shader_lib/`, the mods and the shader sources that the
tools read copied into the bundle with `bundle.json`, the bundle packed and its SHA-256 written. The scripts hold no
secrets and no machine names. The key that signs `release.json` stays with the owner. The generic part, a
bundle of an app with extra files, is a candidate for a `prismarine package` command (decided case by case for that
command, decisions.md). Each release is built from a commit of `main` that passed the gate, with the engine release
of its `prismarine.yaml`. GitHub Actions builds every bundle from the pushed tag of the release on GitHub's runners,
arm64 included, into a draft release (`release.yml`, [player](../../areas/player.md) "Making a release"). The owner
signs `release.json` on the Mac and publishes the draft. A repository secret with the key lets CI sign too.

The player's version has the form `MAJOR.MINOR.PATCH` (0.x until the owner calls a release 1.0). MINOR grows with a
release that changes the game folder's format or adds a feature, PATCH with a fix that does not. The version is the
pubspec's `version:`, shown on the About page with the engine release and the game folder's format. The format of
the game folder is a separate whole number ("Migrations", below).

## The updater

### Source of truth

Each release has an asset `release.json`, signed:

```json
{
  "version": "0.4.0",
  "date": "2027-01-10",
  "engine": "engine-<revision>-prismarine5",
  "gameFormat": 7,
  "migrations": [{"from": 6, "to": 7, "kind": "recook", "cook": ["schedule"], "why": "..."}],
  "remakeBelow": 2,
  "notes": "...",
  "assets": {
    "macos-universal": {"file": "Lectern-0.4.0-macos.dmg", "size": 83000000, "sha256": "...", "url": "..."},
    "windows-x64": {"file": "Lectern-0.4.0-windows-x64.zip", "size": 61000000, "sha256": "...", "url": "..."},
    "linux-x64": {"file": "Lectern-0.4.0-linux-x64.AppImage", "size": 64000000, "sha256": "...", "url": "..."},
    "linux-x64-tarball": {"file": "Lectern-0.4.0-linux-x64.tar.gz", "size": 45000000, "sha256": "...", "url": "..."}
  },
  "signature": "<Ed25519 over the canonical JSON without this key>"
}
```

`migrations` and `remakeBelow` come from the registry of that release's code (`mcsm game migrations --json`) and the
player shows them before the download: "After the update, Lectern updates the converted game of 13 episodes.". The
release script signs the file with the owner's Ed25519 key, kept in the private repository's `secrets/`, which git
does not track. The player holds the public key and refuses a file whose signature fails. The signature covers the
file without its `signature` key as JSON with sorted keys and no white space. The player checks it with the Dart
package `cryptography`, pure Dart in the player, the tool and the tests alike. A Linux install from the tarball takes
the tarball, one from the AppImage the AppImage. Linux and Windows have the same keys for arm64 (`windows-arm64`,
`linux-arm64`, `linux-arm64-tarball`). An install takes the asset of its own CPU.

### Hosting

Releases are GitHub Releases of the mcsm repository, `nk2IsHere/lectern` (the owner, 2026-12-03), published by the
owner with the private tools. The repository becomes public as part of this production work (the owner, 2026-12-03),
so the first release that testers get is public: the updater reads `releases/latest/download/release.json` and the
assets' `url`s without a token or GitHub's API.

### Checks

The player asks for the latest release's `release.json` over HTTPS, once when the main menu opens and at most once a
day (the owner, 2026-12-03). The request carries no data of the player beyond the standard headers. No
network, a timeout or a refusal ends the check without a message. Settings, Game, Check for Updates turns the check
off (on by default). A newer version shows one line on the main page under the list ("Version 0.4.0
is available") and a row on the Game tab with Download.

### Applying an update

1. The player downloads the bundle into `updates/<version>/` of the data folder, with progress on the Game tab and
   checks its size and SHA-256 against the signed `release.json`.
2. Restart to Update starts the new bundle's own `mcsm self-update --into=<installed bundle>
   --keep=<data>/versions/<old version> --relaunch --wait=<pid>` and quits. The helper waits for the player's
   process to end, moves the installed bundle to `versions/` (one version kept), moves the new one in its place and
   starts it. On Windows a running exe cannot be replaced, which the wait covers; on Linux the AppImage is one file
   replaced by a rename.
3. The new player finds the game folder below its format and opens the Game tab's Update Game Folder, which runs
   `mcsm game update` with its migrations and shows their progress as the Conversion tab does. Play waits for it.

Files that our own code downloads carry no quarantine attribute on macOS, which the plan checks: an updated app then
opens without the first-start refusal.

### Rollback

Settings, Game, Go Back to <version> restores the bundle from `versions/`. The game folder does not go back: a
migration is forward only and the old overlays are deleted once the new ones are in place. An older player that
finds a folder of a newer format reads it when every migration in between keeps old readers working (`compatible`,
below) and otherwise offers to make the folder again from the installs.

### Offline

The player and the setup need no network. An update can come from a bundle downloaded elsewhere: the Game tab's
Update from File takes the bundle and its `release.json` and checks both as a download.

## Script views without Java

The slices carry each script's decompiled view beside its bytecode, made by unluac (Java, MIT licence, about 8,600
lines in 109 files at the pinned commit: 6,200 of them the decompiler, 1,500 the bytecode reader). The symbol cook
reads the string literals of the views and of the bytecode's constants. The owner chose to replace unluac
(2026-12-03): the decompile step the slicer needs is ported to Dart, in `packages/telltale` beside its Lua loader. The
JDK requirement and the `unluac` asset step go. The scripts of both seasons are Lua 5.2 bytecode (decisions.md).
The port covers 5.2 and the forms the shipped scripts use.

The port is checked against unluac: every script of both seasons is decompiled by both. The texts are equal, or a
difference is listed with its reason and the view compiles back to bytecode equal to the shipped one. The views'
literals feed the cooked symbols, which stay byte-identical. Plan steps J1 to J4 size it: the symbols from the
bytecode alone first, then the decompiler in three steps.

## Migrations

### The format version

Each overlay's `metadata.yml` records the format of its files as a whole number:

```yaml
# The format of its files: the game folder's format version of the tools that made it (written by the tools).
format: 1
```

`gameFormat` (in `mcsm_paths`) is the format that the current slicer and cook write. A tool that makes an overlay
whole writes it: the slicer puts `format` into the slice's manifest and `mcsm game build`, `take`, `remake` and
`update` carry it from the slice into the overlay's `metadata.yml` (the game folder's manifests leave the key out). A
refresh of a copy (`game copy`, a tool, `game take`) keeps the episode's format, as the copy's manifest has none. A
season takes the lowest format of its episodes. Only the migration runner moves an existing overlay's format forward.

An overlay without `format:` reads as format 0. The provenance commit would be the other choice and it is the worse
one: a release has no git history to place a commit in, a commit says nothing about output (the 15 "current without a
remake" steps of `ep101`) and a branch's commit is in no history at all. Format 1 is the format of the folder that
the code of this design writes and the migration 0 to 1 is a mark: every live folder is current against `main`, as
`game update --check` confirms by its commit rule and an episode that the rule finds stale is still remade by the
same update.

The commit rule stays for developers in a checkout. A release runs the migrations only. The plan's step M4 turns the
commit rule into a reminder in `--check` ("the slicer changed since <commit> and the format did not; register a
migration if its output changed"), which ends the marks after every pin bump.

### The registry

The registry is a list in `tools/mcsm/lib/src/game/game_migrations.dart`. Each migration has its `from` and `to`
formats (`to` is `from + 1`), its kind, the seasons it touches and a sentence that says what changed:

| Kind | Work | In place or beside |
|---|---|---|
| mark | Nothing. The files are already right. | In place: `metadata.yml` only |
| recook | Named cook steps again: `agents`, `symbols`, `branches`, `schedule` (records), `programs` (the programs, the scenes' pools and arrays) | In place: the cook writes loose files and folds them into `cooked.zip` |
| refresh | Named parts sliced again (`mcsm slice … --only=<part>`: `textures`, `shaders`, `preload`) and put over a copy of the episode, then the copy taken | Beside: `game copy`, the parts, `game take` |
| remake | The episode sliced and cooked whole, then put in place | Beside: staging, then the swap of `game take` |

A test checks that the list is one chain from 0 to `gameFormat` with no gap. A second test pins prismarine's
`cookVersion` (`prismarine_frame`) to the value the registry records for the current format: a pin bump that changes
the cook's format fails it until a recook migration is registered.

### The plan of an overlay

The runner reads an overlay's format and takes every migration from it to `gameFormat` that touches its season.
Each kind runs the current tools. The steps then fold into one:

- A remake anywhere in the chain makes the overlay current by itself: the plan is that remake alone.
- Otherwise the refreshes' parts are sliced once, in the order of their first migration, then the recooks' steps run
  once in the order of `makeSlice` (records, programs, schedule). Marks add nothing.
- A format below `remakeBelow` (the oldest format the registry still migrates) is a remake. A format above
  `gameFormat` stops the update: "ep201 was made by a newer version of the player (format 9, this one writes 7)."

### Running

`mcsm game update` runs the migrations before its other work. For each overlay with a plan, episodes before their
season:

1. It writes `migrating: <gameFormat>` into the overlay's `metadata.yml`. The player refuses an overlay with that
   key ("The update of Season Two, Episode 1 did not finish. Open Settings, Game and choose Update Game Folder.").
2. It runs the plan. A held remake (`hold:`) is skipped as remakes are today.
3. It writes `format: <gameFormat>`, removes `migrating:` and adds a provenance step: "migrated from format 3 to 7:
   recook (agents, schedule) (mcsm game update at <commit>)". The step has no `at:`: the commit rule of a checkout
   reads `at:` as the commit whose slicer made the episode's files, which a migration short of a remake does not
   change.

A season whose episodes took a refresh or a remake is balanced (`mcsm game balance`), then takes the lowest format of
its episodes. A crash leaves `migrating:` in place: the next update runs that overlay's plan again from its start.
Each kind can run twice: a cook writes its files anew and a refresh or a remake starts from a new copy or staging
folder.

`mcsm game update --check` lists each overlay's plan ("ep201: format 0 to 1, mark") with the stale episodes and
records of today and exits 1 when any is pending. `mcsm game migrations [--json]` prints the registry, which the
release script puts into `release.json`.

### Overlays it covers

Seasons and episodes, the female overlays included: an episode's slice arguments come from `gameSlices`, a female
overlay's from its episode's with `--jesse=female`. The repository's mods are ours and in git: they carry no format.

### compatible

A migration also says whether a player of the format before it still reads the result (`breaks: false` for a mark
and for records a reader ignores). The runner then writes `compatible: <n>`, the `to` of the last breaking migration,
into `metadata.yml`. A player reads an overlay when its own format is at least the overlay's `compatible`. The first
migrations are marks: `compatible` comes with the player's check in the plan.

## Checks

- The registry's tests: one chain, `cookVersion` pinned, the plans of each kind folded as above, a format above
  `gameFormat` refused, `remakeBelow` turned into a remake.
- The runner's tests on synthetic overlays with a fake slicer: a mark, a recook, a refresh and a remake each move the
  format and add the step; a crash between the journal and the end runs again; `--check` lists the plans and exits 1.
- The setup's widget tests per tab, with the shot helper at the menu's sizes, looked at full size.
- A fresh-computer run per OS from a release bundle: the setup finds the installs, makes the game and the D1
  reference matches (the player-as-app spec's D4, from a bundle in place of a checkout).
- An update from the release before on each OS: the bundle swapped, the migrations run, the game plays.

## Decisions

The owner decided these on 2026-12-03.

1. **The name** is Lectern.
2. **The bundle id** is `tools.kot.nik.lectern`.
3. **The setup is inside the player**, as the first-run page and Settings' Game tab, with the work in the `mcsm`
   child process.
4. **Players with only S1** get S1's font with the UI mod's own textures, the layout unchanged.
5. **Unknown builds of the game** are probed: one that passes the slicer's probes is used with a warning, one that
   fails them is refused.
6. **Female Jesse at setup** is offered and on by default, with its space and time on the Game folder tab.
7. **Signing:** unsigned bundles for testers; notarized and signed before a public release.
8. **The update check** is on by default, at most once a day and off in Settings.
9. **The releases' home** is GitHub Releases of the mcsm repository, which becomes public with this production work, so
   the updater needs no token ("Hosting").
10. **Java:** unluac is replaced by a port of its decompile step ("Script views without Java").
11. **The version scheme** is `0.MINOR.PATCH`, with the game folder's format as its own number.
12. **Linux** gets an AppImage and a tarball.
13. **A season is playable when its first episode is made**, the others added as they finish (plan step S6).
