# Player: the app, its launcher and its debug tools

## What it is

`apps/mcsm_player` is the Flutter app that plays the game in real time or captures a slice frame by frame. It hosts the
game session on its own isolate in real time, draws the renderer's picture with the UI mod's screens over it, plays
audio and reads the keyboard, the mouse and pads. A plain start opens the game-wide main menu in S2's look. The app also
carries the debug tools of play-tests: the F1 panel, F12 dumps, the F7 review, frame recording and exact recordings and
replays.

## Code

- `apps/mcsm_player/lib/src/app/`: `player_host.dart` (the menu, the loading cover and the run), `capture_mode.dart` and
  `capture_ui.dart`, `run_trace.dart`, `brightness.dart`, `developer_options.dart` and these folders.
  - `realtime/`: the real-time loop (`realtime_mode.dart`, `realtime_tick.dart`, `realtime_input.dart`), the debug
    actions, the developer page and `MCSM_FRAME_LOG`.
  - `session/`: the session, a host per open 3D scene, the renderer of both seasons (`render_host*.dart`) with its plan
    makers (`frame_plan_maker.dart` for S2, `look_plan_maker.dart` for S1), the build isolate and `switch_clock.dart`.
  - `launch/`: `args.dart`, the developer launcher, the launcher's settings, the graphics options and the audio output.
  - `menu/`: the main menu, its catalog of the game folder (`game_catalog.dart`), the season's texts, saves and prefs
    read by its own Lua (`menu_service.dart`), the pages, the `--menu-press` steps and the rows of the player's options
    that both the main menu and the settings in play show (`player_rows.dart`).
  - `setup/`: the first-run setup ([production design](../superpowers/specs/2026-12-03-production-design.md)): its
    state (`setup_data.dart`, `setup_controller.dart`), its four tabs and their texts (`setup_pages.dart`,
    `setup_texts.dart`), the first start's screen (`setup_screen.dart`), Settings, Game (`game_tab.dart`), the
    conversion (`setup_conversion.dart`, `setup_progress.dart`), the popup of a first episode that became playable
    (`ready_popup.dart`), the setup's look made from an install (`setup_look.dart`) and the `mcsm` tool that it runs
    (`tool_path.dart`). The main menu's panel of a conversion, its popup and the episode select's cards of the
    episodes in work are in `menu/conversion_status.dart`.
  - `update/`: the player's updates (`updater.dart`) and their rows and line (`update_rows.dart`), over
    `packages/mcsm_update` (the signed `release.json`, the check, the download, the bundle made from it and the swap
    that `mcsm self-update` runs).
  - `mods/`: the mods that the player added. `mods_rows.dart` makes the tab Mods and a mod's page, `menu_mods.dart`
    adds, switches, orders and removes them in the main menu, `play_mods.dart` changes their options in play,
    `mod_texture_queue.dart` and `mod_texture_job.dart` prepare their textures, `mod_notice.dart` keeps their errors
    and shows a mod that stopped and `mods_mark.dart` holds the mark of a session with mods.
  - `platform/`: the input map, the player's bindings (`bindings.dart`), the device touched last (`active_input.dart`),
    the game's cursor from the pointer's travel (`pointer_travel.dart`), the viewport and the window mode
    (`window_mode.dart`, `window_host.dart`).
  - `debug/`: the panel, the F12 dump, fast-forward, the F6 recorder, game info, saves, profiling, `issue_replay.dart`
    (the README's `play.sh` lines), `slice_replay.dart` (`--plan-replay`), `ui_key_script.dart` (`MCSM_UI_KEYS`) and
    `play_press_script.dart` (`MCSM_PLAY_PRESS`).
- `apps/mcsm_player/lib/src/sim/`: the sim isolate (`sim_host.dart`, `isolate_sim.dart`, `sim_client.dart`),
  `audio_preload.dart`, `pref_volumes.dart` and `snapshot_shadow.dart`. `lib/src/binding/` holds the review's and the
  recorder's camera and the overlay view.
- `apps/mcsm_player/lib/src/mods.dart`: `registerBuildMods` registers the build-time mods' game extensions in every
  isolate that makes sessions (the UI isolate, the sim isolate, the build isolate and the menu's worker sessions) and
  their screens with the UI layer. A build-time mod's Dart is in `mods/<name>/packages/`, a path dependency of the
  player.
- `mods/ui/packages/mcsm_ui_mod_screens`: the UI mod's screens. `lib/src/play/` holds the screens of play, the game's
  menus in play (`menu_screen.dart`, `popup_look.dart`) and the prompts (`prompt_*.dart`); `lib/src/present/` the
  presentation screen. `mods/ui/packages/mcsm_ui_mod` is the mod's part of the
  game ([runtime](runtime.md) "Extensions").
- `packages/mcsm_ui`: the game's UI in Flutter in S2's look. `lib/src/theme/` is the theme kit (S2's textures, bitmap
  fonts and sounds read at run time, nine-slices, the game's Text2 layout, focus and pad input), `lib/src/widgets/` the
  list widgets, header, legend and popup, `lib/src/menu/` the menu screens fed from plain data, `lib/src/settings/` the
  settings screen, `lib/src/game/` the UI layer (`UiLayer`, `UiScreens`, `UiPointerMaps`, `UiKeyMaps`) and
  `lib/src/mods/` the screens of the player's mods.
- `packages/mcsm_mod_screens`: the check of a mod's screen file (`checkModScreen`), the names of its widgets and their
  arguments, and rfw's text format. It is pure Dart, as the command line tool uses it too.
- `apps/mcsm_shadow`: the snapshot shadow process ([runtime](runtime.md)), built into
  `apps/mcsm_player/build/snapshot-shadow` by the asset step `shadow`. `packages/mcsm_slice_scene`: the shared slice
  loader.
- prismarine's `prismarine_scene`, `prismarine_jobs` (the worker pool), `prismarine_pad`, `prismarine_loop` (pacing,
  focus, the OS cursor, mouse look) and `prismarine_debug` (the frame history, the review, the profiler, the F1 panel's
  shell), described in prismarine's `docs/areas/`.
- Runners: `macos/` (Swift), `linux/` (GTK) and `windows/` (Win32); see [engine](engine.md). The macOS runner holds
  focus, cursor and mouse look on the channels `mcsm/window` and `mcsm/cursor` and the class `McsmMouseLook`. The Linux
  runner answers `wayland` on `mcsm/cursor` with the Wayland display and the window's surface for mouse look.
- `apps/mcsm_player/tool/`: the asset steps' builders (`build_*.dart`, `workspace.dart`), `d1_check.dart`
  ([testing](testing.md)), `episode_art/`, `pad_glyphs/`, `make_icon.py`, the trace scripts `switches.py`,
  `holdsplit.py` and `gc_frames.py` ([perf](perf.md)), `linux/Dockerfile` and `routes/`.

## How it works

### Building and running

`prismarine run --app=apps/mcsm_player` builds the player in place on the patched engine that its `prismarine.yaml` pins
and opens the main menu. Before the build it runs the asset steps of that file: `shadow` (the snapshot shadow), `mcsm`
(the tool with its native assets in `build/mcsm-tool/bundle/bin/mcsm`, which a packed game folder needs) and `game`.
The step `game` runs `mcsm game update`, which brings the game folder up to date from the installs that it finds
([pipeline](pipeline.md) "Finding the installs") and is skipped when `--check` finds nothing to do. The player's `pubspec.lock` is committed and the gate checks that a build
resolves the same. Linux and Windows build and run the same way; the Linux workstation builds in the container of
`tool/linux/Dockerfile`.

`prismarine run --app=apps/mcsm_player --no-build --timeout=<s> -- --background=on <args>` runs the last build
unattended and stops it after that time with exit code 124. An unattended window floats at 1 % opacity off the screen
except for one point, takes no focus or pointer and reads no pads. The gate exports `MCSM_BACKGROUND=1`, which makes its
runs unattended.

On Windows every path of the game folder and of a slice has forward slashes, as mcsm splits paths on `/`. The functions
of `mcsm_paths` take a path in any form, such as `F:\mcsm\data` or the `F:/mcsm/data/converted/game\ep201` that
`Directory.listSync` gives and bring it to that form with `slashed`, which keeps the drive letter; `listSlashed` lists a
folder with forward slashes. Text files keep LF line ends in a Windows checkout (`.gitattributes`) and the shader cook
reads our sources through `readText`, which gives LF for CRLF files.

### Releases

A release is one bundle per target with the player, the `mcsm` tool that makes the game folder, impellerc and the
compiler for mods of the engine, the libraries of our own compiled mods and the files that these read at run time. It
holds no game data. One script per OS in `tools/release/` builds it from the checkout on that OS for the CPU of that
computer and writes the bundle with its SHA-256 into `build/release/`. The bundle's name is `PRODUCT_NAME` of the macOS
runner's `AppInfo.xcconfig`, the one place that sets it. The version is the player's pubspec `version:`.

| OS | Script | Bundle |
|---|---|---|
| macOS | `tools/release/macos.sh` | `<Name>-<version>-macos.dmg` with the universal `<Name>.app`, an ad hoc signature only. The tool for x64 Macs needs `$DART_X64`, the `dart` of an x64 Dart SDK of the same version, which runs under Rosetta. Without it the tools are arm64 only |
| Windows | `tools\release\windows.ps1` | `<Name>-<version>-windows-<cpu>.zip` of the folder `<Name>\`, with the C++ runtime's DLLs, for `x64` or `arm64` |
| Linux | `tools/release/linux.sh`, on Ubuntu 24.04 as in the container of `tool/linux/Dockerfile` | `<Name>-<version>-linux-<cpu>.tar.gz` of the folder and `<Name>-<version>-linux-<cpu>.AppImage` of the same folder, made by appimagetool (`$APPIMAGETOOL`), for `x64` or `arm64` |

`tools/release/check.sh <bundle> [--player]` checks a bundle from a copy outside the checkout: its `.sha256` file, the
version in `Info.plist`, the exe's version resource or the AppImage's desktop entry, `bundle.json` against the
checkout's version, commit and engine, the bundled `mcsm` and impellerc started with only the system's folders on
`PATH`, the base game's declarations in the resources as the checkout has them and read by the bundled `mcsm` (`mcsm
game declarations`), one small effect compiled into a shader bundle by the bundled `mcsm` (`mcsm shaders check`, twice,
the second time from its cache of compiled entries), the libraries of the compiled mods (`mcsm mods shipped`) and, with
`--player`, the player's start over a data folder without a game, with its line of the declarations and the start of
the compiled mods without a compile, up to the setup's main menu. The game folder of that start has the pointers of
0.5.3, and Free Combat is on by the Mods page's file. A player or a tool that does not read the declarations stops at
its start.

#### Making a release

GitHub Actions builds the bundles of a release from a pushed tag (`.github/workflows/release.yml`). Set the new
version in `apps/mcsm_player/pubspec.yaml`, land it on `main`, then tag that commit with the release notes as the tag's
message and push the tag. `--cleanup=verbatim` keeps the notes' `##` headings, which git otherwise drops as comments:

```sh
git tag -a v0.2.1 --cleanup=verbatim -F <the notes file>
git push origin v0.2.1
```

After a release, add its data folder to `apps/mcsm_player/test/fixtures/` as `data_<version>`, written by the published
version and cut down to files without game data. `upgrade_test.dart`, `upgrade_data_test.dart` and
`upgrade_plan_test.dart` of `tools/mcsm` then hold every later version to it: each mod that comes with Lectern reaches a
player who updates, the options keep their names, the save is found and an older game folder has its migration.

The workflow stops at once when the tag is not `v` and the pubspec's version. Then one job per target builds and checks
its bundle on the patched engine of `prismarine.yaml`, which `tools/ci/prismarine.sh` fetches from prismarine's release:
`macos-universal` on an arm64 Mac with the x64 Dart SDK under Rosetta, `linux-x64` and `linux-arm64` on Ubuntu 24.04,
where the player starts in a headless mutter session on Mesa's Vulkan (`tools/ci/wayland.sh`), and `windows-x64` and
`windows-arm64`. A tag push always builds the arm64 targets; a run started by hand can leave them out. The Windows runners have no Vulkan driver. A failed start of the player there does not fail the job.
The last job writes `SHA256SUMS` and makes a draft release of the tag with every bundle and its `.sha256`. The notes are
the tag's message, or GitHub's list of the changes for a tag without one.

The draft waits for `release.json`. In a checkout of the tag on the Mac, the private repository's
`release/release-json.sh --bundles=<empty folder> --fetch --upload` downloads the draft's bundles with the GitHub CLI,
writes `release.json` from them and the registry of `mcsm game migrations --json`, signs it with the key of
`secrets/release.env` and uploads it to the draft. Then publish the draft on GitHub. Its script is
`packages/mcsm_update/tool/release_json.dart`, which reads the key from `LECTERN_RELEASE_KEY`.

With the key's seed as the repository secret `LECTERN_RELEASE_KEY`, the last job signs and uploads `release.json`
itself, with the registry of the Linux x64 bundle's own tool, and the draft only waits to be published. To build a tag
again, run the workflow `release` by hand with the tag. It replaces the bundles of the tag's draft and refuses a
published release. Turning off its `arm64` input leaves out the arm64 bundles of Linux and Windows.

`McsmRelease` of `mcsm_paths` finds the release that holds the running program, the player's or the tool's, by
the file `bundle.json` (version, commit, engine, target):

| Part | macOS | Windows and Linux |
|---|---|---|
| The player | `<Name>.app/Contents/MacOS/` | the folder itself |
| `bundle.json`, `mods/` and the shader sources | `Contents/Resources/` | `data/` |
| `mcsm`, `impellerc` with impeller's `shader_lib/`, `gen_snapshot` for mods that are programs and `platform_strong.dill`, which `mcsm mods build` reads | `Contents/Helpers/bin/` | `tools/bin/` |
| The libraries of our compiled mods, one for each CPU | `Contents/Resources/programs/` | `data/programs/` |
| The tool's native libraries | `Contents/Helpers/<cpu>/lib/` | `tools/lib/` |

The tool loads its libraries from `../lib/` beside its executable, which `dart build cli` sets: `bin/` and `lib/` stay
together. lipo does not join two Dart programs into one file. The macOS app holds the tool of each CPU in
`Contents/Helpers/arm64/` and `Contents/Helpers/x86_64/`, and `Contents/Helpers/bin/mcsm` is a launcher that starts the
one of the Mac's CPU. The resources keep their paths in the repository: the mods without the Dart packages of
`mods/ui`, which are compiled into the player, and without the sources of the programs, the effects of `mcsm_convert`
that the S2 shader stage reads, the shader sources of `mcsm_look_scene` that S1's program cook reads and the packages'
notices. `mcsmRoot()` is this folder in a release and the checkout otherwise. The game folder's mod pointers (`ui.yml`,
`path: mods/ui`) start from it, in a checkout and in a release alike, as does the setup's own kit in `mods/ui/made`.
The tool finds the release's impellerc after `$PRISMARINE_IMPELLERC`. `mcsm game update` runs from a release without a
checkout: the provenance takes the release's commit, a new folder gets pointers to the release's mods before its first
season, the installs come from the places of the install lookup except `s1/` and `s2/` beside a checkout and the
reminder of slicer commits is left out. A player started from a release logs the release, its tools and the game
folder's mods.

A release's data folder is the user's own: `~/Library/Application Support/Lectern` on macOS, `%LOCALAPPDATA%/Lectern`
on Windows and `$XDG_DATA_HOME/lectern`, by default `~/.local/share/lectern`, on Linux (`userDataDir` of
`mcsm_paths`). `$MCSM_DATA` still wins, a checkout's `data/` still serves a developer's run and a tool outside both
takes the user's folder too. `settings.json` of the data folder holds the installs that the setup chose and the game
folder's place, which `gameDir` reads when the setup put it elsewhere. A release's runs keep no snapshots unless
`--snapshots` asks for them and start no snapshot shadow.

The bundles are unsigned for testers. macOS refuses the app on its first start: `spctl --assess` rejects the ad hoc
signature and `syspolicy_check distribution` reports the missing notarization ticket as fatal. On macOS 14 and
earlier, open it with right-click, Open and confirm. On macOS 15 and later, open it once, then choose Open Anyway in
System Settings, Privacy & Security and confirm. `xattr -dr com.apple.quarantine <Name>.app` removes the download's
mark and the refusal with it. Windows SmartScreen warns on the first start of the unpacked `<Name>.exe`: choose More
info, then Run anyway. The AppImage needs `chmod +x` once.

A release's check starts each bundle from a copy outside the checkout with only the system's folders on `PATH` and
`MCSM_DATA` in the environment, as a release reads no `.env`. The player runs unattended with `--menu`, which opens the
main menu where `--background=on` alone would start Ep101, once over a data folder that links a made game folder and
once over an empty one, where the setup opens. `game update --check` of the bundled tool calls the game folder
current.

### Updates

A release of the player updates itself from the GitHub releases of `nk2IsHere/lectern`
([production design](../superpowers/specs/2026-12-03-production-design.md) "The updater"). Once a day, when the main
menu opens, it fetches the latest release's `release.json` (`releases/latest/download/release.json`, which
`MCSM_UPDATE_URL` replaces) and takes it only when its Ed25519 signature matches a key of `releaseKeys` in
`mcsm_update`. A failed check writes one log line and shows nothing. A player that runs from a checkout makes no
daily check, and its Download and Restart rows say to update with git. A newer version shows "Version 0.2.0 is
available" under the main page's buttons. The Game tab of Settings holds these rows after Version:

| Row | What it does |
|---|---|
| Check for Updates | The daily check, on by default, kept as the player's pref `Player - Check for Updates` (`0` turns it off). |
| Updates | Check Now. The panel gives the last check's time or the reason it failed. |
| Version 0.2.0 | Shown in place of Updates while a newer release is known. Download fetches the bundle for this computer with its progress, checks its size and SHA-256 against `release.json` and unpacks it. Restart to Update then swaps it in. Release Notes opens the release's page. The panel says how many episodes the update migrates. |
| Update from File | Takes a release's bundle and its `release.json` from the file picker, or one of them with the other beside it, and checks both as a download. |
| Previous Version | Go Back to the version kept in `versions/`. The game folder stays as it is. |

`release.json` holds `version`, `date`, `engine`, `gameFormat`, `remakeBelow` and `migrations` from `mcsm game
migrations --json`, `notes` (the release's page) and `assets` with `file`, `size`, `sha256` and `url` for each of
`macos-universal`, `windows-<cpu>`, `linux-<cpu>` (the AppImage) and `linux-<cpu>-tarball`, where `<cpu>` is `x64` or
`arm64`. A player takes the asset of its own OS and CPU. The signature covers the file without its `signature` key as
JSON with sorted keys and no white space, in UTF-8. `release_json.dart` writes and signs it as "Making a release"
describes.

The data folder holds `updates/check.json` (the last check and a newer release), `updates/<version>/` (its
`release.json` and the unpacked bundle), `updates/self-update.log` and `versions/<version>/`, which keeps one version.
Restart to Update copies the tools of the new bundle without impellerc into `updates/helper/`, starts its `mcsm
self-update --from=<new bundle> --into=<installed bundle> --keep=<data>/versions/<version> --wait=<pid>
--relaunch=<path>` and quits. The helper waits for the player to end, moves the installed bundle into `versions/`,
moves the new one in and starts it. A failed move puts the installed bundle back and starts it again. The installed
bundle is the `.app` on macOS, the folder on Windows and the AppImage in `$APPIMAGE` or the folder on Linux. An
AppImage keeps its file name across the swap. On macOS the start goes through `open` with the player's `MCSM_`
variables. The quarantine attribute is removed from the unpacked app: `spctl` rejects its ad hoc signature, but
macOS starts it without a question. A player that runs from a disk image, from a copy that macOS moved to a random
folder or from a folder without write access shows the reason on the rows and keeps itself. A data folder or game
folder in Desktop, Documents or Downloads makes macOS ask once for its access when the swapped-in app starts.

### Starting

A plain start without `--slice` opens the main menu. `--launcher`, or `--slice` without `--menu`, opens the developer
launcher on that slice: New game with the choice sets random, A or B, Continue, the store's game saves, recent debug
saves, the shipped debug menu and the input device. The F1 panel's way back returns to whichever of the two the run
opened. Both keep the player's own settings in `$MCSM_DATA/launcher.json`: the input device, Button Prompts, the
bindings, the brightness, the developer option, the audio output, the graphics options and the window mode.

S2's graphics options (`launch/graphics_options.dart`) are the game's own prefs that S2's Options menu sets too (ambient
occlusion, depth of field, bokeh) and four of the player's own: "Render - HBAO Work Size", the ambient occlusion at
full or half size, "Render - Scale", the 3D view worked out at 100, 85, 75, 67 or 50 % of its size in both seasons,
"Render - Shadow Edges", S1's shadow edges by the smooth filter (Smooth, the default) or by the exe's rotated taps
(Original, 1) ([look](look.md) "Passes"), and "Render - Distant Textures", the world's textures in the distance as in
the game (Original, 0) or with their pattern (Detailed, 1, the default with a look). The renderer reads `prefs.prop` from the replicas each frame. The menu's or
the launcher's choices and `--render-pref` go over the prefs for the run. The F1 panel writes the game's prefs, which a
route keeps as host changes and a change shows from the next frame. A default left unset is the exe's or follows the
view's size (`RenderPrefs.atHeight`): the ambient occlusion is worked out at half size from 1,800 lines up
([perf](perf.md)).

### Command-line options

The player's options follow `--` after `prismarine run --app=apps/mcsm_player`; `args.dart` holds the full usage line. A
bad command line exits with code 64.

| option | effect |
|---|---|
| `--slice=<dir>` | The slice or overlay to play; without it a route's header gives the slice and any other run plays Ep101. Required outside the repository. |
| `--scene=<name>` | The first scene; the slice folder's name by default. |
| `--launcher`, `--menu` | Opens the developer launcher, or the main menu even with `--slice`. |
| `--start=episode\|continue\|treehouse` | A new game, the store's latest save, or the treehouse seed. |
| `--choices=random\|A\|B\|save` | A later episode's earlier choices: random (default), the shipped `generatedLog10<n>A/B.estore` or the slot's event log. |
| `--jesse=<n>` | A new game's Player Choice, 1 to 6 in S1 and 1 to 12 in S2, female looks first. |
| `--load=<debug save>` | A debug save's run, fast-forwarded along its route. |
| `--saves=<dir>\|off` | The user store; `$MCSM_DATA/saves/default` in real time, in memory for a capture and `off`. |
| `--input-device=auto\|kbm\|pad[:<name or number>]` | Any device as the exe, keyboard and mouse in cursor mode, or one controller in pad mode. |
| `--pad=on\|off` | Reads the host's pads; off for an unattended run. |
| `--autopilot=on\|off\|pad` | The autopilot of QTEs and struggles ([runtime](runtime.md)), `pad` on the pad. |
| `--audio=on\|off\|mute` | `mute` renders and paces the audio at volume 0. An unattended real-time run is silent unless asked; a capture renders its `audio.wav` either way. |
| `--mixer=native\|dart` | The native mixer (default) or the Dart engine ([audio](audio.md)). |
| `--sim=`, `--plan-build=isolate\|inline` | The sim and S2's frame plan on their own isolates (real time) or on the UI isolate (a capture). |
| `--mods=on\|off` | The mods that the player added. On by default only in a start without `--start`, `--load`, `--start-at`, `--route`, `--input`, `--capture` and `--background=on`. |
| `--snapshots=on\|off\|read\|write` | Read: `--start-at` starts from the latest snapshot. Write: snapshots in `<run>/snapshots` at scene opens and every 180 s. A capture only reads. |
| `--preload=on\|off`, `--prewarm=on\|off` | Audio decoded ahead and scenes made ready before their switch; a capture does neither. |
| `--render-quality=<1-9>` | S1's Render Quality without changing the prefs ([post](../formats/telltale/visual/post.md) "Render Quality"). |
| `--render-pref=<key>=<value>`, `--render-scale=<0.25-1>` | An S2 render pref by its key, repeatable; the scale sets `Render - Scale`. |
| `--pace=auto\|display\|<2-4>`, `--gc*`, `--new-gen` | Frame pacing and the Dart VM's collections ([perf](perf.md)). |
| `--panel=on` | The F1 panel starts open. |
| `--menu-press=<id>,…` | Presses the main menu's buttons (below). |
| `--route=<route.jsonl\|script.json>`, `--input=<script.json>` | Replays a recording or plays an input script. |
| `--routes=<dir>` | The launcher's routes; the repository's `tool/routes` by default. |
| `--start-at=t:<s>\|chore:<name>\|line:<id>\|scene:<name>` | Fast-forwards to the target first. `next:choice` is the next choice or free play, `next:scene` also the next 3D scene, `next:cut` also the next cut of the camera. `next:+<s>` goes on by that time or to an open choice. |
| `--until=<s>` | Stops the run at that time. |
| `--seed=<n>` | The `time()` seed; a replay keeps its header's. 0 is refused. |
| `--camera=<ex,ey,ez>:<tx,ty,tz>:<fovY>` | A debug camera in the Telltale frame. |
| `--capture=<dir> --at=<t>,…` | Capture mode ("Capture mode" below). `--at` needs `--capture`. |
| `--size=<w>x<h>` | A capture's size, 1280x720 by default. |
| `--background=on\|off` | An unattended run. `MCSM_BACKGROUND=1` turns it on and `--background=off` overrides that. |
| `--window=<w>x<h>` | An unattended window's size in points, 480x270 by default and 1920x1080 with `--shot-at`. The runners read it. |
| `--dump-at=<t>` | Writes an F12-like dump with state and route but no screenshot at the frame that reaches t. Its `state.json` holds each extension's state under its id, the UI mod's model under `ui`. |
| `--shot-at=<t>,…` | Writes the F12 dump with its screenshot of the 3D view and the UI layer at the first t and the screenshot of the frame that reaches each t as `shots/<time>.png` under the run. The shots are encoded one after another and a run with `--until` ends once they are written. |
| `--shot-scale=<n>\|display\|frame` | The shots' pixels per logical pixel, 1 by default. `display` takes the window's own pixel ratio, which gives the 3D view at the size it renders in a live run. `frame` gives it at the size of a replayed route's window, which the frame renders at. |
| `--record-frames=<t>[:<s>],…` | Starts the F6 recorder at each game time, for 2 s by default. |
| `--history=<s>`, `--review-at=<t>[:save]` | The F7 review's seconds (3) and a review opened at t that with `:save` saves the frame 10 back. |
| `--free-camera=<x,y,z,qx,qy,qz,qw>` | A capture from the free camera's place, as the README of a report names it. |
| `--catch=on`, `--profile=<dir>` | The glitch catcher and the profiler ("Debug tools" below). |
| `--diagnostics=on\|off` | The run's record for diagnosis ("Recordings and replays" below). On in a developer's run and in a run with `--shot-at`, `--record-frames`, `--review-at`, `--dump-at` or `--catch=on`, in a run of the main menu only with Enable Developer Options. |

`--menu-press` presses the main menu's buttons by id, a second apart once its texts are read (`MCSM_MENU_PRESS_MS` sets
the time) and saves each page's picture before its press under `runs/menu-<stamp>/` (`MCSM_MENU_SHOTS=<n>` saves every
n-th only, 0 none). `wait` presses nothing and `wait:<ms>` waits that long more. `enter`, `delete` and `delete2` are
Enter, Delete and Shift with Delete on the focused control. `back` goes back a page. `up` and `down` move the focus and
`left` and `right` change the focused value as the arrow keys do. `page`, `home` and `end` scroll a credits roll.
`unclean` asks about the mods after a run that ended by itself, which a run with presses does not do on its own. On the
episode select a card's id such as `ep205` selects that card, `action` presses its button, `more` opens its More
Options and `debug:<script>[:<n>]` starts the selected episode in a new playthrough as the n-th button of its shipped
debug menu with that script does. On the settings a tab's id (`controls`, `audio`, `display`, `graphics`, `gameplay`)
shows that tab and a row's id presses that row. `device:pad` and `device:keys` show those glyphs as a touch does and
`prompts:<style>` (`xbox`, `playStation`, `nintendo` or `auto`) sets Button Prompts. `pad+:<guid>:<name>` and
`pad-:<name>` plug in and unplug a pad of that SDL GUID and name, which becomes the pad in use. `move:<x>:<y>` in
reference pixels of the menu's view, `click`, `wheel:<dy>` and `pan:<dx>:<dy>` work a mouse and a trackpad of the run's
own through the binding (`menu_pointer_presses.dart`). These events have the mouse kind: the default kind is touch,
which turns the focus manager to touch and hides every hover look. A press acts on the last focus in the tree, as an
unattended window that loses its activation parks Flutter's focus outside the tree. With `--audio=mute` the menu's
sounds are rendered silently.

| variable | effect |
|---|---|
| `MCSM_CAPTURE_DT=<s>` | A capture's step, 1/60 s by default. |
| `MCSM_MENU_BACKDROP=on\|off` | `on` opens the main menu's live backdrop whatever the memory; `off` keeps the still key art. |
| `MCSM_FRAME_LOG=<file>` | A line per display frame's tick with the menu's and the UI's events (`menu shown`, `ui key`, `ui hurry`) and `mem` lines once a second. |
| `MCSM_FRAME_LOG_PROGRAMS=1` | With `MCSM_FRAME_LOG`, writes the programs that each recorded draw and dispatch took to `<log>.programs.json` every 600 frames and when a renderer closes. The cooked forms of the pulled draws count apart and each mesh draw of a pulled pass that took its own programs counts with the runner's reason. |
| `MCSM_RENDER_PACE=off` | Records every plan as it arrives in place of one a 60 Hz frame. |
| `MCSM_PROMPT_BINDINGS=launcher` | A capture or a replay shows the launcher's Button Prompts and bindings in its prompts. |
| `MCSM_TOOL=<n>` | Opens the n-th tool of the mods beside the game, such as the look's editor. `--shot-at` writes it as `<time>-tool.png` beside each shot. |
| `MCSM_UI_KEYS=<t>:<key>,…` | Presses the UI's own keys of a screen in play at game times, through the player's key map. |
| `MCSM_PLAY_PRESS=<t>:<step>,…` | Works a mouse and keys of the run's own in play at game times: `move:<x>:<y>` in reference pixels of the game's screen, `click`, `key:<escape\|enter\|up\|down\|left\|right>`, `hold` and `release` (the left button kept down, which makes a `move` a drag). Each step plays as in a focused window a few milliseconds after a frame, as a real mouse's events come between frames. `device:pad` and `device:keys` show those glyphs as a touch does and the game receives nothing. `pad:<button>[:<seconds>]` holds a button of the run's own pad (`MCSM_PLAY_PAD`) for 0.12 s or the seconds given: `a`, `b`, `x`, `y`, `lb`, `rb`, `back`, `start`, `ls`, `rs`, `up`, `down`, `left`, `right`, `lt` or `rt`. `pad:lstick:<x>:<y>:<seconds>` and `pad:rstick:…` push a stick, y up. Each session of the run takes the steps at its own game times, the main menu's backdrop none. |
| `MCSM_PLAY_PAD=playstation\|xbox\|nintendo\|<guid>:<name>` | A pad of the run's own in place of the host's pads, also in an unattended run: a DualSense, an Xbox Series pad, a Switch Pro pad or the SDL GUID and name given. The glyphs take its maker's style, the menus and the game receive its buttons and the steps `pad:` of `MCSM_PLAY_PRESS` press them. A replay keeps the route's pad and shows the pad's style once `device:pad` shows its glyphs. |
| `MCSM_MENU_RUNS=<n>` | The times that the main menu takes the presses of `--menu-press`, 1 by default. The menu takes them again each time it opens after a session that it started. With `MCSM_PLAY_PRESS` steps that pause and choose Main Menu, one run repeats the menu, the episode and the pause n times. |
| `PRISMARINE_HEAP_SNAPSHOT`, `PRISMARINE_MEM_LOG` | Heap snapshots and the memory census ("Recordings and replays" below). |

### The setup's look

Before the game folder exists, the setup draws in a look made from an install (`setup/setup_look.dart`). After its
search the setup makes the menu's files of each usable install whose season the game folder does not hold, both at
once, each with `mcsm setup ui <install> --audio --menu` into `setup/ui/s<n>/` of the data folder (`makeMenuFiles`,
[design](../superpowers/specs/2026-12-08-menu-first-design.md)). A folder whose `ui.json` records the same install,
`textures: ktx2` and the current `menu` version is kept, and a look of an older player is made again. The setup's look is
S2's folder when it is made, else S1's (`setupLookDir`). A season's folder holds the menu's textures (`menuTextures`:
the kit's, the pads' glyphs and the menu's art), its fonts, the menu's sound banks and the records that a session reads
the menu's texts, saves and prefs from: the Menu boot's scripts and props, `ui_menu.dlog` as a flow and its language
database, written by the slicer's own phases in its menu mode (`writeMenuSlice`). S2's folder is 447 MB and takes about
12 s on the Mac, S1's 146 MB and about 6 s; the sound banks are 389 and 123 MB of them. S1's folder holds Mojang Bitmap
in three sizes, which stands in for each S2 font by its size (`fonts` of S1's `menu.yml`, `UiAssets.fontFallback`), and S1's look
draws the skin's plain stand-ins; the pads' glyphs come from the UI mod's `mods/ui/s2`. Before any install is found the setup draws with our own
kit, as a release holds no game art: the pictures that `tool/made_kit/make_kit.py` draws into `mods/ui/made/textures/`
under the names and sizes of the kit's textures, our S1 episode art as the backdrop (the last look's `still`) and Monocraft (SIL
Open Font License, `assets/fonts/`, its notice in Credits, Licences), which `UiAssets.textFamily` sizes by the line
height of the S2 font it stands in for. This kit has no sound. S1's look takes our kit's textures in place of the
skin's stand-ins. `loadSetupLook` loads the assets and `setupLookAudio` the sounds, which play S1's events of the same UI sounds
and S1's menu music in S1's look (`sounds` and `music` of the look's `menu.yml`), at the game's volume prefs. The look loads again once the
search has made it, and its sounds go on playing when they are those of the same look. A start of the player deletes the folder of each season
whose first episode the game folder holds (`pruneMenuFiles`), and the menu then reads that season. The setup's Play
gives its sounds to the main menu. S2's look of the menu plays on through the setup's output of S2's look, its music not started
again. Any other pair closes the setup's output at once and the menu opens its own.

`mcsmToolPath` finds the `mcsm` tool: `$MCSM_TOOL`, then the release's (`McsmRelease.tool`,
`Contents/Helpers/bin/mcsm` of the macOS app and `tools/bin/` elsewhere), then a checkout's
`apps/mcsm_player/build/mcsm-tool/bundle/bin/`.

### The setup's pages

A start whose game folder holds no episode opens the Game Setup in place of the main menu (`FirstRunSetup`), in the
setup's look over its backdrop, dimmed as the mockups show it. It searches the stores' places for both seasons and
checks each install on a worker isolate (`searchInstalls`). A season takes its first usable install, else its first
found. Once an install passes, the setup makes its look from it and loads it. The first start and Settings, Game share
one setup (`SetupController.shared`). A conversion goes on while the main menu shows: the tool points a new game folder
to the mods before it makes the first season, and the menu's kit takes the player's own UI mod (`menuMods`) while the
folder points to no mod with our kit, such as a folder that an older tool left unfinished. The main menu shows a game
folder with an episode, or a conversion that has begun and has the menu's files of one of its seasons
(`SetupController.earlySeasons`, below). Any other folder with nothing to play turns the menu into the first start's
setup (`PlayerHost._folderChanged`), such as a new place that Settings, Game chose, whose conversion reads the new place
at its start. A second season that becomes playable and changes the menu's look loads that look's kit and backdrop.

The tabs follow the approved mockups and texts (`$MCSM_DATA/evidence/setup/mockups/wording_v2.png`,
`v3_4a_sounds_converting.png`) and the shots of the states beyond them that the owner approved
(`$MCSM_DATA/evidence/setup2/beyond_mockups.png`). Games has a row per season with its store, or the failed check's
short value, its checks in the panel and Choose Folder through the system's folder picker (`file_selector`). A season
of several installs is a dropdown of their stores with Choose Folder last. The checks list five rows, as the two
checks of the version (a traced build, the slicer's probes) show as one. Game Folder has the place, the free space of
its disk (`freeDiskBytes` of `mcsm_setup`), the space needed and the most used while converting ("Space and time
estimates" below), the seasons, female Jesse and Parallel Tasks. Auto passes no `--jobs` and the tool's own default
runs: one task per core but one and one per 2 GB of the memory room after 2 GB, which the row reads as the tool does
(half of the physical memory on macOS). Conversion has the progress, each overlay weighed by its season's
converting time, the time left, Converting Now, Main Menu (the menu's files), Master Volume and Music Volume ("Settings" below), a
season's row once it is converted or its episodes under its heading, then Pause or Continue with Show Log. Ready has
the fast checks, each season's size, Full Check and Play. Every tab can be shown. A row that needs an earlier step is
disabled with the reason in its panel.

The first start's setup shows a popup over the tab that shows once a season's first episode becomes playable, once
per season (`SetupController.takeReady`, `ready_popup.dart`): "Season One, Episode 1 is ready to play. The conversion
goes on while you play. The main menu shows how far it is.", or "The first episodes of Season One and Season Two are
ready…" when both are. Main Menu opens the main menu and Stay Here, or Escape, closes the popup over the tab and the
row that had the focus. The popup takes no press in its first half second, which a key held for the page would give
it. Its hint line gives Select and Stay Here in place of the page's. While a first episode can be played, or a
conversion runs whose season has its menu's files, the Conversion tab ends with a Play row whose Main Menu opens the
main menu. A conversion's record read at a start
(`restore`) marks its playable seasons as told.

Settings has a tab Game (`game_tab.dart`): the player's version, Installed Games, Game Folder and a row of each optional
option of `mods/base/variants.yml` with its label, Female Jesse for the base game. Installed Games and Game Folder open
the menu's page of the Game Setup at its tab (`setupMenuPage`, `GameMenuState.openSetup`). An option's row offers Add
while the catalog holds none of its episodes and Remove once it holds some, with the option's size from
`estimates.yml`. Add converts the chosen seasons with the option (`--options`) and opens the Conversion tab, or opens
the setup's choices when a season has no checked install. Remove asks first, then runs `mcsm game update
--remove-options=<option>`, which deletes the option's layers alone. While a conversion
runs, Game Folder shows Converting with its percent, and a conversion that paused or stopped gives it a Continue button.
Both open the Conversion tab. `--menu-press` drives the first start's setup too. Once the search is done it takes a step
a second (a tab's id, `search`, `start`, `pause`, `continue`, `wait:<ms>`) with a picture before each step and after the
last. `play` opens the main menu, which takes the steps after it and numbers its pictures from 100.

### The conversion

Convert the Game starts the `mcsm` tool as a child process (`setup_conversion.dart`): `mcsm game update
--out=<place>/converted/game --stop-with-stdin --ask-to-balance` with each chosen season's install (`--s1`, `--s2`),
`--season` for one season and `--options` with the options checked, such as `--options=female` for the female Jesse's
overlays (`--options=` for none). Its environment sets `MCSM_DATA` to the player's data
folder and `MCSM_SHADER_JOBS` to the Parallel Tasks. With `--stop-with-stdin` the tool ends once its standard input
closes, which happens when the player quits or crashes; a watch on an isolate of its own ends it within a second, also
in the slicer's long synchronous steps. Every line of the tool goes to `logs/setup-<date>.log` of the data folder, which
Show Log opens in the system's viewer.

On Windows a process that ends leaves the processes that it started running. The tool therefore puts itself in a job
object of its own at its start (`ProcessJob` in `mcsm_setup`), whose processes end once the tool ends: the runs that
`--jobs` and a balance start and the shader compiler `impellerc`. The setup holds the tool in a job of its own too and
Pause and Stop end that whole job.

The tool's `progress:` lines move each overlay through its four steps (`ToolProgress` in `setup_progress.dart`).
`slicing` reads the game files, `cooking` converts the story and scenes, `cooking programs`, the cook's `progress: cook
<slice> graphics <done>/<all>` before each scene and `cooking schedule` prepare the graphics, `putting in place`,
`packing` and `taking the staged slice` save the overlay. A season's `putting in place` and `packing` belong to the
first episode that makes it, and `<overlay>: made at <commit>` ends an overlay. A run of several overlays at once
(`--jobs`, `runTool` in `game_jobs.dart`) forwards each child's `progress:` lines with the parent's count, such as
`progress: 2/28 ep102 graphics 3/90`, its other lines as they are and its `game:` lines under its name, such as `ep102:
up to date at <commit>`. Every overlay with a step line is in work until its `made at` line, and `<overlay>: the slice
or its cook failed` stops it. `progress: <overlay> staged` puts an overlay whose slice waits in staging for its season
back to Waiting at the start of saving, 89 %. Its time from its slicing holds the wait and stays out of the pace. Lines
of a migration and the records cooked after the making move no made overlay. Each step's part of an overlay
(`stepStart`) starts below its share in the first conversion that the tests replay: the story at 50 %, the graphics at
57 % and saving at 89 %. In that conversion the slicing took 59 % of S1's overlays and 85 % of S2's, the story 8 % and 2
%, the graphics 22 % and 8 % and saving 11 % and 5 %. The time since an overlay's slicing covers the rest. A step that
starts above an overlay's own share drops its time left at once. No step checks an overlay after it is made, and the
panel lists no check. The tests read real runs of the tool in `test/app/setup/tool_lines/`: the owner's first conversion
of 2026-12-07, the workstation's first conversion of 2026-12-08, the lines that `runEach` forwards from children that
print a single run's lines, and a migration of S2 alone and several at once.

An episode's row stands for its own overlay and, with female Jesse, its female Jesse's overlay. Its value is the overlay
in work with its percent, such as Converting 40 % or Male Jesse done, female 30 %, and Male Jesse done, female waiting
between the two: a new season's female overlays come after its first episode. The panel lists each Jesse, then the steps
of the one in work with the percent of a counted step or the time of one without a count. The episode can be played once
its own overlay is made. The tool starts the new seasons' first episodes before any other overlay: in the workstation's
first conversion Ep101 and Ep201 started at once and Ep101 was made after 4.8 minutes and Ep201 after 12.1. The tasks
that they leave stage the next episodes' slices beside them, which wait as 89 % and are saved once their season is made.
Converting Now, below Time Left while the tool runs, lists every overlay in work with its percent, or its time in a step
without a count such as an S2 episode's slicing, which prints nothing for up to an hour. Its text gives the step and the
time spent in it for a single overlay. Progress shows a part begun as at least 1 % and gives the episodes made for each
Jesse. Time Left is described below. The page reads the time every 20 seconds while the tool runs.

Each season's balance is a step of the conversion (`ToolProgress.balances`, pipeline's "The game tools"). Convert the
Game passes `--ask-to-balance`. Once a season's overlays are made, the tool prints `<season>: ready to balance`. The
setup then checks the free space with the same rule as before an overlay, waits until no episode of the season plays
(`SetupController.inUse`, the running session's overlay and those beneath it) and answers `balance <season>`. From
then until the tool's `<season>: balanced` or its end the season's overlays are busy (`busyOverlays` of `mcsm_paths`,
`OverlayFit.busy`). The episode select shows their cards in grey with the words that Lectern is balancing the files of
the season, the backdrop of that season closes and the main menu loads its look again after the balance. The balance
writes the archives that the audio engine maps by path and place (`mapSoundRange`), and a session that read them
during it would play wrong sound. The balance's lines move its part (`balanceStepStart`): `reading` from 0, `placing`
from 31 %, `archives <done>/<all>` from 52 % to 65 %, `checking` from 65 % and `records` and `packing` from 76 %, the
mean of both seasons' balances in the workstation's first conversion. A season whose episodes are made shows
one row with the balance's state in place of its episodes: Waiting, Waits for Play while its episode plays, Balancing
with its percent, Paused, or Stopped with Continue, then Ready to play. Before that its list ends with a Balance row.
Converting Now shows the season while only its balance runs and lists it beside the overlays in work. Progress and
Time Left count each balance's minutes, and the conversion is finished once every season is balanced. A stop in a
balance says that the balance of the season stopped, with the case's words. A start that finds the conversion
unfinished takes a season as balanced when its episodes are done and its `metadata.yml` has no `unbalanced: true`.

Pause ends the tool when its next step starts and Stop ends it at once. Continue starts the tool again, which makes only
what is missing. Before each overlay's slicing the setup checks the free space of the game folder's disk against the
most that the rest of the conversion needs, less what the staging folder holds then, with the same rule as Space While
Converting. A disk with less stops the conversion with the words that the disk has <n> GB free and the rest of the
conversion needs <m> GB. A tool that ends on a failure gets the words of its case (a full disk, the memory, a part that
did not start, a moved install), else the episode's stop with the tool's last error line, such as `Bad state: ...` after
the VM's `Unhandled exception:`, or without one the words that the conversion tool ended with an error and that Show Log
has the details. A frame of a stack trace is not shown. `setup.json` in the data folder records the choices, each
episode's state, the time spent and the pace of the estimate. A start that finds it unfinished opens the Conversion tab
with Continue. `MCSM_SETUP_ONLY=<episode>,…` converts those episodes of their season without their female Jesse, for a
check. It takes episodes only, such as `ep101,ep102`, and refuses another overlay such as `adv_forestTreehouse`.

### Space and time estimates

Both estimates follow the order of `mcsm game update` (`setup_estimate.dart`, `runsOf`): the new seasons' first
episodes, then one run of the tool per episode, which makes the episode's overlay and then its options' overlays, such
as its female Jesse's, and each season's balance once its overlays are made. With more than one Parallel Task the first
episodes go side by side with both loose stagings at once. Each task that they leave stages an episode of a new season,
its slicing, story and graphics, 89 % of its overlay's minutes, and the episode's run saves it once its season is made.
The figures come from a first conversion of both seasons for both Jesses with 4 Parallel Tasks on the workstation (a
Ryzen 7 5800X of 16 threads, its data on a hard disk that no other job used) with the tool of 2026-12-08, its KTX2
textures and each balance in a run of its own. Its log is replayed in
`test/app/setup/tool_lines/workstation_conversion.log`. `$MCSM_DATA/evidence/speedbalance/full/` has the disk's use
every 5 seconds, the game and staging folders' sizes every 15 seconds and each overlay's size at each season's `ready to
balance` and `balanced` lines. The figures are records of `mods/base/estimates.yml`, a season's with its option for an
option's overlays (`optionEstimate`) and without one for its own figures (`seasonEstimate`); the setup takes the
seasons, their episodes and the options from the declarations (`setup_declared.dart`).

| Figure | S1 | S2 | Source |
|---|---|---|---|
| Made overlays before the balance, male Jesse with the season and its extra scene (`overlayBytes`) | 10.5 GB | 12.0 GB | the overlays' files at the `ready to balance` line |
| Made overlays before the balance, female Jesse | 9.9 GB | 10.9 GB | the same |
| The season after its balance, male Jesse with the season and its extra scene (`balancedBytes`) | 8.7 GB | 8.5 GB | an earlier balance with the male Jesse alone, scaled by the male part's change |
| The season after its balance and split, what the female Jesse's layers add | 0.44 GB | 0.25 GB | her layers' files on the Mac's folder split into bases and layers |
| Most bytes beside the folder during the balance (`balanceBytes`) | 5.2 GB | 6.6 GB | the game folder's size every 15 seconds, the same for either |
| Staging of one run beside its made overlay (`stagingBytes`) | 2.1 GB | 3.3 GB | Ep202 made alone held 4.45 GB for its 3.13 GB overlay, scaled to each season's largest overlay (1.46 and 2.31 GB) |
| Loose staging of a new season's first episode (`buildBytes`) | 3.0 GB | 10.1 GB | S2's staging after Ep101 was made; S1's earlier figure scaled by S2's change |
| Minutes of the first episode, side by side with the other season's (`firstMinutes`) | 4.8 | 12.6 | from its first slicing line to its `made at` |
| Minutes of a male Jesse's overlay in one of the runs (`overlayMinutes`) | 4.6 | 21.2 | the mean of the other episodes, from each overlay's first slicing line to its `made at` |
| Minutes of a female Jesse's overlay in one of the runs | 4.1 | 14.1 | the same |
| Minutes of the balance with both Jesses (`balanceMinutes`) | 18.6 | 7.6 | from its `balancing` line to its `balanced` line, S1's beside S2's runs |
| Minutes of the balance with the male Jesse | 12.7 | 3.2 | earlier balances of the male Jesse alone, scaled by the change of the balance with both |

The conversion took 85.2 minutes: 77.6 to the last overlay and 7.6 for S2's balance after it. S1's first episode
could be played after 4.8 minutes and S2's after 12.6. S1's last overlay was made after 30.6 minutes and S1 was
balanced after 49.2. The balanced game folder holds 11.9 GB for S1 and 10.3 GB for S2, as before. Of S1's balance the
reading took 0.2 minutes, the placing 9.8, the archives 3.2, the check 0.1 and the records of 11 of its 17 episodes
cooked again 5.3. S2's took 0.1, 2.5, 0.8, 0.1 and 4.0 with 9 of its 11 episodes' records. The tool now cooks the
records of every stale episode again and writes the season's archive without compressing its records again (the
spec's "Results of the balance"). The placing is mostly the season's new archive, written beside its old one and read
back. The peak of a balance is that archive beside the old one with the copies that Ep101 and Ep201 keep. The S2
overlays made beside S1's balance took 23 to 31 minutes on the hard disk that the season's archive shared. Those made
after it took 7 to 12.

Space Needed is the chosen seasons and Jesses after their balance. Space While Converting is the most that the rest of
the conversion uses (`spaceNeed`), 2.5 GB for the shader cache, the menu's sounds and a reserve included. The runs use
the overlays still to make with the larger of the staging of as many runs as Parallel Tasks, the largest first, and a
new season's loose staging beside the first episodes made before it. Beside the first episodes it adds the staging of as
many staged episodes as the tasks that the first episodes leave, the largest first, which no full conversion reaches:
with both seasons the overlays made later hold more. An S2 conversion of Ep201 and Ep202 alone with 4 tasks needs 3.3 GB
more than before. A season's balance uses the overlays made before it with its own peak beside them, less what the
balances before it saved, and the staging of the runs that go on beside it. Before a conversion it counts every overlay
and balance and once it has begun, only the ones that are not done. An overlay made over other files of its season
counts as one to make: the run rebuilds it, its `rebuilding` line shows the step "Saving to the game folder" and its
Metal libraries "Preparing the graphics". The figure is the most that it can take: a rebase takes far less than a make.
The check before each overlay and before each balance takes the same figure less the bytes in the staging folder
(`work/game/` of the data folder), as the runs in work already hold them. For the workstation's choices it gives 59 GB.
The game folder and the staging folder of that conversion held at most 40.1 GB, during S2's balance. At the end the disk
held 22.3 GB more than before it for a folder of 21.7 GB. From 45 to 68 minutes it held up to 26 GB more than the
folders, 61.2 GB more than before it: the S2 runs that had started before S1's balance kept S1's replaced archives open
until they ended. A run of the tool now closes the archives of its plan before its work, which no timed conversion has
run with yet (open items).

Time Left places the runs that are left on the tasks in the tool's order: the task that is free first takes the first
run that can start then, a season's runs once its first episode is made. A task that finds none stages an episode of a
new season while the stages left room, 89 % of its own overlay's minutes, and the episode's run takes the rest once its
season is made. A staged overlay has its last 11 % left. An overlay takes its minutes of the table times this computer's
pace. An overlay in work has left the larger part of its steps and of its time since its slicing, at most 95 % of it. A
slow step counts down and then holds. A season's balance starts when its last run ends, or after the balance before it,
and runs beside the next season's runs. With one task the balances follow the runs. The pace is the minutes that the
overlays made from their slicing took over their minutes of the table, started at 1 with the weight of one S2 overlay.
An overlay in work that has taken longer than its minutes at the pace counts as made at that moment, which raises the
pace while a slow overlay runs and not at once when it is made. The pace is kept in `setup.json` for a Continue. The
replay of the workstation's run shows 78 minutes at the start against 85.2 real ones, as that run started S1's later
episodes after Ep201 and the estimate follows the order that starts them after Ep101. Until S1 is balanced it stays
within 30 % of the real time left. While the S2 overlays made beside S1's balance run and after them it stays up to 16
minutes over that. No reading is more than a minute above the one before or more than 8 minutes below it. Before any
overlay is made, a conversion of both seasons for both Jesses shows 108 minutes for 3 tasks as on a Mac by default (112
in the order before) and 264 for one task.

### The checks of the made folder

The Ready tab runs the fast checks once a conversion finishes, again when its Checks row is pressed and when Settings,
Game opens it (`setup_checks.dart`, on worker isolates, each result shown as it comes). A season opens when each of
its episode overlays reads its manifest, its asset list and its four cooked records through the lookup. The files are
up to date when every cooked scene has the cook version of this player. The folder fits this player when every overlay
is of a format it reads and was made over the files beneath it. The first scenes play when a new game of each season's first episode runs five seconds of the
sim without an error. Each fault goes to the log with its overlay. The rows of the seasons show the size of each
season's overlays. Full Check runs `mcsm game check --files`, which reads every file of every overlay whole and with
it each archive entry's CRC, 68 s on the Mac for the whole game's 977,330 files and 87 GB once read, the fast checks
15 s.

### The update of the game folder

Settings, Game shows the game folder as up to date, as the conversion that runs or did not finish, or as Update Game
Folder while an overlay of it is of a format below the player's, has an unfinished migration, was made over other files
of its season, as an episode copied from another computer, or lacks the Metal libraries that this Mac's Metal compiler
makes (`overlaysToUpdate`, `setup_update.dart`; [pipeline](pipeline.md) "Overlays from another computer"). Update runs `mcsm game update --out=<game folder> --migrations-only` through the setup's
conversion machinery, which migrates and makes no missing season or episode. An overlay is in work from its `migration`
line to its `<overlay>: format <from> to <to> (<plan>)` line, or a season's without the plan (`UpdateProgress`). The
plan's line before the work, `<overlay>: format <from> to <to>, <plan>`, finishes nothing. A rebuild of an overlay made
over other files is in work from its `rebuilding` line to its `rebased over` line, or to its `made at` line where it is
made again from the install, and the Metal libraries from their `compiling Metal libraries` line to their `Metal
libraries added` line. Its `copying`, `slicing
<part>`, `rewriting` and the remake's lines move its part, also for several overlays at once. The row's list follows the
approved mockup: each season's episodes in runs of done and waiting, the episodes in work with their part done and the
final check. The row's value counts the episodes begun, such as Updating 2 of 13. A stop shows its words in the panel
and Update runs again. Once the tool ends, the main menu reads the game folder again (`SetupController.folderChanged`),
as it does after a conversion and when an episode becomes playable. Each such change drops the player's reads of the
folder's overlays (`forgetGameFolder`): the tool writes archives anew, such as an episode's cooked records at a
conversion's end, and a mapped read through the old archive's index got wrong bytes of the new file, which stopped the
menu's live backdrop and the episode's start until the next start of the player.

### The import of episodes

Settings, Game has an Import Episodes row below the game folder's row (`importRow`, `setup_import.dart`). Choose opens
the system's folder picker, which takes one or more folders: a game folder of another computer or folders of single
episodes. The player first finds the overlays as `mcsm game import` finds them (`planImport`, on a worker isolate): a
folder with a `metadata.yml` is one overlay, any other folder's overlays are its folders with a manifest, an overlay
that this game folder has stays as it is, and a season that this folder lacks comes in whole. The import starts only
when the game folder's disk has the room that it writes: each folder copied whole, each rebuilt overlay at the most of
its own size and an episode's size before a balance (`episodeBytesOf`), and the setup's spare 2.5 GB (`importNeed`).
Otherwise the row says how much is free and needed and does not start.

The import runs `mcsm game import --out=<game folder> --stop-with-stdin <folder>…` through the setup's tool runner
(`ConversionRun`) without `--replace`, and an episode that this computer has is not written. The tool takes the
overlays by name and prints `import <i>/<n> <overlay>`, then `<overlay> copying` or `<overlay> rebuilding` and, on a Mac
with the Metal compiler, `<overlay> compiling Metal libraries`, and ends each with `<overlay>: taken in`, `kept` or
`left out` ([pipeline](pipeline.md) "Overlays from another computer"). The row's value counts the episodes begun, such
as Importing 2 of 3. Its panel lists each episode with its part done, then the final check, in the Update Game Folder
row's form (`progressRows`), with a season's shared files and its extra scene where they come in. Each overlay of the
import is busy (`busyOverlays`) from the start until its `taken in` line: its card in the episode select says that
Lectern imports it. Once it is taken in, the main menu reads the game folder again and the episode is playable before
the rest are done. The other episodes stay playable, and the update, the conversion and the import do not run at once.

At the end the final check reads each overlay taken in as the episode select reads it (`overlayProblem`), and the
panel says how many episodes came in, which ones this computer already had and which were left out with the reason in
words, such as an episode of a newer format or one whose season is neither here nor in the chosen folder. A stop says
where the import was and the tool's reason in the setup's form, such as "The import stopped at Season Two, Episode 3
with the error ...", with Show Log beside it. The episodes taken in before it are kept: every overlay goes in place by
a rename and the next import or update clears what a stop left beside it. A player that quits ends the tool through
its standard input.

### The main menu

The main menu reads the game folder's seasons from the overlays' manifests (`game_catalog.dart`): each season's episodes
in order, then the scenes sliced on their own (S1's treehouse, S2's treasure room). An overlay's season, its episode
number, the label of a scene slice and its scope come from the declarations of the base game and the mods
([design](../superpowers/specs/2026-12-08-data-driven-0.4.0.md)). The menus show the play slices, and the check slices
and the overlays that no declaration gives only with Enable Developer Options. A scene slice with a declared start
script boots into it after the values of its start in `starts.yml` and its options' start values. It does not play an overlay, or an
overlay that it depends on, whose `format` is below the player's, whose migration is unfinished (`migrating`) or whose
`compatible` is above the player's format (`overlayFit` of `mcsm_paths`), nor an overlay made over other files of its
season (`OverlayFit.foreign`, "Episode 4 was converted on another computer."). Folders whose name holds a dot, such as
`ep202.next` of a remake or a rebuild in work, are not in the catalog. The episode select shows such a card in grey
with the fault and its fix in place of its action, such as "The update of Episode 1 did not finish." and "Open Settings,
Game and choose Update Game Folder." (`UiCarouselNote`) and its More Options locks its starts. The texts are the seasons' own: a
session that is thrown away runs the season's `Menu_Text` over its `ui_menu.dlog` on a worker isolate, about 1.5 s a
season (`menu_service.dart`) and reads each playthrough's finished episodes ("End Episode" in its event log).

The main page is one list at the left in the [menus' layout](../superpowers/specs/2026-11-30-menu-ux-design.md):
Continue (the newest save of either season), Episodes, Save Files, Your Choices, Settings and Exit Game. The game's logo
(S1's `ui_menu_title` at its mesh's aspect, read through the kit's S1 fallback overlay) stands above the list and
prismarine's, Telltale's and Mojang's logos stand in one row at the bottom right over a light shade (`UiShade.dim`). The
logos' sources and licences are in `apps/mcsm_player/assets/LOGOS.md`. A run that the menu started ends where the game
goes back to its own main menu (the pause menu's Main Menu, or S2's end of episode, which switches with
`SubProject_Switch` to `Menu_Main.lua`) and the player shows this menu again. The run's start carries `mainMenu`
(`GameSession.endAtMainMenu`), which a route keeps and a restored session sets again.

#### The main menu during a conversion

The main menu shows in its full look before any episode is converted. The seasons it shows are those with an episode
in the game folder and those of a conversion that has begun with their menu's files made ("The setup's look" above).
The kit of a look reads its season's overlay once the game folder holds the season's first episode, else the season's
menu's files (`menuKitRoot`), with the other season's overlay or files and the mods as its fallbacks. Its sounds come
from the first episode's banks, else from the menu's files, which play the menu's music in S1's look as well, as no
backdrop plays it without an episode. Each season's texts, saves and prefs come from its first episode, else from a
session over its menu's files, which the UI mod's texts of the season (`mods/ui/s1/menu_texts.yml`) complete. Once the
look's season's first episode arrives the kit loads again from it and opens the backdrop, the sounds that fit play on
and each season's texts are read again from its first episode. On the Mac, from an empty data folder with both installs, the setup's
search and the menu's files of S2 took 13.9 s, and the main menu showed in its full look 16.1 s after the start in S2's
look and 17.2 s in S1's, two of those seconds the unattended run's presses of Convert the Game and Main Menu
(`$MCSM_DATA/evidence/menufirst/`). Before, S1's look came with Ep101, 4.8 minutes into a first conversion on the
workstation, and S2's with Ep201 after 12.1 minutes.

While a conversion has begun and is not finished, the main page shows a panel at the right above the logo row
(`statusPanel` of `conversion_status.dart`). It reads the setup's `SetupController.shared`, the same state, tool lines
and estimates as the Conversion tab. It changes with them. Its heading is Converting the Game, Conversion Paused or
Conversion Stopped, beside the progress and, while the tool runs, the time left, such as "8 % · About 2 h left", over a
bar in the sliders' look that is grey while the tool does not run. Under the bar it lists each season's first episode
that is ready ("Ready to play") and each overlay and balance in work with its percent, the time in a step that prints
no count, Waits for Play or Paused, at most four lines with the last one counting the rest. F, a pad's Y and a click on
the panel open the Game Setup's Conversion tab. The hint line shows F Conversion. A season's first episode that
becomes playable while the main page shows, once the episode is in the menu's catalog, opens a popup once per season:
"Season Two, Episode 1 is ready to play. The rest of Season Two follows while you play." Its Episodes opens the episode
select at that episode and its OK closes it. On another page it waits until the main page shows again.

The episode select lists the conversion's episodes that the game folder does not hold yet in their places in story
order, with their cards in grey, the status "SEASON ONE · CONVERTING 58 %", "WAITING" or "PAUSED AT 58 %" and the note
that Lectern is converting the episode or converts it after the ones before it. The note's second line says that the
episode can be played when that is done. Such a note has no warning glyph and the menus' grey edge (`UiCarouselNote.warn`). Each card has its
episode's title, description and art, S2's key art from its menu's files and our art of S1's episodes. The select opens
on the newest save's episode, else on the first card that starts. The popups of the menu and of the setup show their
own hint line, Select and the button that Escape presses, in place of the page's (`uiPopupHints`).

#### The live backdrop and the loading screen

The main page, the list pages and the settings draw over the season's own main menu scene (S2's `adv_keyArt201`, S1's
`adv_keyArt101`) in a hidden session (`menu_backdrop.dart`). It opens after the menu's first frame on the first episode
of the season of the newest save, S2 without saves, booted as the title screen's Press Start boots the main menu
(`GameSession.bootMainMenu`: `SubProject_Switch("Menu", "Menu_Main.lua")`, which opens the key art and plays its camera
chore). It draws the scenery alone with the `ui_*` scenes hidden (`GameSession.sceneryOnly`), with no audio, store,
snapshots, recording or input. S2's first key art (`ui_carouselDisplay_imageEpisode1`) stands in until the session's
first picture and then fades out over 0.6 s. A page that covers the backdrop keeps the session mounted and paused and an
episode's start closes it. The backdrop adds 2.3 to 2.4 GB to the player's footprint on the Mac, 0.8 GB of it GPU
memory. It opens unless the OS says that memory is critically short (macOS's critical pressure level, Windows's
low-memory notification) or, on Linux and Windows, less than 2.5 GB is available under a cgroup's limit or the commit
limit; macOS's warning level opens it. Otherwise the still key art stays and the log says why (`menu backdrop: the still
key art stays (…)`).

The menu has the look of a season (`menu/menu_look.dart`), one for each declared season, whose fields the
`menu.yml` of its folder in the UI mod gives, such as `mods/ui/s1/menu.yml`. A mod's `menu.yml` of the season sets the fields it gives over
the UI mod's, and an unknown field is refused. The fields are the panel titles' heading `colour`, the stand-in fonts
`font`, `font_small` and `font_large`, the episode `cards` (`made` for our episode art with the fallbacks `card` and
`backdrop`, `display` for the season's display art), the main page's `still`, the menu `music`, the UI `sounds`'
events, `scene_backdrop` for a look whose menu scene shows behind every page and plays the music, `own_kit` for a look
over our own kit's textures, `kit` for the season that the menus and the setup take first and the row's
`description`. S2's is the default: S2's kit, its first key art as the still picture and its music. S1's is the look of a game folder with S1's episodes alone, or of the player's choice in
Settings, Display, Main Menu Look, a dropdown kept as `menuLook` in `launcher.json` and applied at once. It takes the
kit from S1's season with Mojang Bitmap in place of each S2 font by its size over our own kit's textures
(`mods/ui/made/`), our art of S1's first episode as the still picture and S1's UI sounds of the same names. Our kit
also holds the episode select's textures that S1 lacks: the button, the card's frame, the shade under the cards, the
glyph of More Options and the warning glyph. Its live
backdrop is S1's first episode with its audio on. S1's own `Menu_Main.lua` then plays its key art scene
`adv_keyArt101` with its camera chore `ui_keyArt101.chore`, a montage of camera cuts over the fair whose last shot
stays ([resdesc](../formats/telltale/resdesc.md)). Its `Menu_Main_Start` adds `ui_bgMusic_menuMain.scene`, which plays
the menu's music `event:/Music/101/mus_ivorLight_MainMenu`, as the shipped menu does. With one season's episodes the
row shows that season and takes no pick.

S2's loading screen (`ui_loadingScreen.overlay`, `ui_loadingScreenIcon.sprite`, 8 frames at 8 a second) shows while an
episode that the menu started loads and covers the menu's start and the way back to it until the menu's kit is up and
the backdrop's first picture has replaced the still art. It then fades out over 0.5 s (`PlayerHost._cover`). Without a
backdrop it lifts once the kit is up and it stays at most 30 s. While it shows it holds the keys and the pad;
`--menu-press` drives the menu under it. The log gives the time that it lifted (`main menu: shown with …`).

#### The episode select

Episodes is one episode select for both seasons, S2's carousel (`ui_carouselDisplay`, `Menu_Carousel.lua`). The cards
run in story order along the bottom: S1's eight, S1's treehouse, S2's five and S2's treasure room. The selected card's
key art fills the view with its title, season, description and button at the left. The places are the exe's at 16:9: its
UI is sized by the view's height and its aspect chore puts the texts and cards 8 units left of the centre. A narrower
view shows the key art whole across its width, fading to black below and keeps the cards and the legend at their 16:9
distance from the bottom. The row shows whole cards and moves a whole card at a time (`MoveToSelectedElement`) by left
and right, the arrows at its ends (`UiStripArrow`), the wheel, a trackpad's pan (which macOS sends as pan-zoom events)
and a touch drag (`UiStepScroll`). The mouse over a card shows the focus look without selecting it; a click selects it
and goes up to its button. A card without a button, such as an episode in work, keeps the focus itself. The selected
card's art slides in from the side the selection moved to, as S2's transition chore moves its two image agents. S2's art
shows the player's Jesse where the season has a picture per Jesse (`_jesse<n>` of episodes 1, 3 and 4 by Player Choice,
`UI_CarouselElementEpisode.lua` GetDisplayImage): the Jesse that More Options picked for a new playthrough, else the
Jesse of the season's current playthrough, else the season's default male Jesse (`artJesse`). A save's preview art takes
its own playthrough's Jesse. Episodes 2 and 5 have one picture for every Jesse, as in the exe. S1's art is of one Jesse,
the male Jesse of `ui_diorama`, as S1 ships no picture per Jesse.
The menus' pictures sample their mipmaps (`UiImage`, `FilterQuality.medium`), as a card draws its art at a third of its
texels or less and plain linear sampling aliased.

The button continues the season's current playthrough, the slot of its newest save, when that slot has a save of the
episode, else starts the episode there (Continue or Start, the shipped texts); a scene's button is Play. A Start that
would begin the season's first playthrough opens the episode's More Options with its Jesse row in focus, as both games
ask a new player for Jesse.

S1 has no picture per episode. `apps/mcsm_player/tool/episode_art/episode_art.py` makes S1's cards and key art from S1's
episode menu scene `ui_diorama` in S2's key art look, into `mods/ui/s1/textures/` (`episode_art_ep10<n>.png` at 3840 by
2160, `…_card.png` at 640 by 360), which the menu's kit reads through the S1 overlay. A 4K view at a pixel ratio of 2
draws the page and the card at these sizes. Without them S1 shows S2's Season One art (`ui_seasonPass_seasonOne*`). The
tool runs the player on S1's main menu with `MCSM_ART_SCENES=ui_diorama.scene`, walks the diorama to each episode as
S1's episode menu does, widens the camera's view where the characters need room (`Field of View Scale`), stops the
scene's time and shoots layer frames at 7680 by 4320, the route's window (`--shot-scale=frame`). An art run leaves
transparent what the shown scene does not draw, draws an agent whose `Render Color Write` is false as depth only and
magnifies the material textures by their nearest texel, which keeps each texel of the blocky textures sharp. The picture
is the set without the characters, darkened and pulled toward the scene's hue, a light outline of the characters'
silhouette, the characters with more colour and contrast, the props in front of them and a vignette, cropped to put the
characters right of the page's text and taken down to the page's size by the average of each pixel's area, which adds no
ringing. Nothing in the chain sharpens. The composition takes about 7 GB of memory. `--oxipng` compresses the pictures
losslessly.

#### Playthroughs, saves and Jesse

The legend's More Options, which Down from the cards or a pad's top button opens as in S2's `Menu_Episodes.lua`, lists
the episode's playthroughs: the store's save slots (`saveslot<n>.bundle`, each with its own saves and event log), among
them a slot with a Player Choice and no saves, such as one whose saves were all deleted, which keeps its Jesse, so that a
new playthrough takes the slot after it with the Jesse picked. It
offers Continue for each playthrough with a save of the episode, New Game in each playthrough, New Game in a new
playthrough, the new playthrough's Jesse and, for a later episode, the earlier episodes' choices: Mine (the
playthrough's event log), Random, Set A or Set B. The run's start carries its `slot`. A Debug tab, shown while the
developer option is on, lists the buttons of the episode's shipped debug menu (`debug_scenes.dart`) and starts one in a
new playthrough as the launcher does. The scene jumps of the look editor play in a slot of their own, `saveslot0.bundle`,
which the lists show last as Test Run ([look](look.md) "The way through the game").

S2's first episode imports the S1 choices of one of S1's playthroughs, S1's current one unless chosen, or Start Now's
premade save: its start's `choices` is `import:<n>:<S1 store>`, which the save file creator's Import of a local save
copies as "Local Save" ([new game](../formats/s2/new-game.md)). An episode that ends by starting the next one (the
game's Episode Select, `sliceEnded` with `Minecraft<nnn>`) opens that episode as a new game in the slot of the session
that ended, also when a game point, a scene jump or a checkpoint started that session (`menuRunIn`). S1's last
episode, when its run returns to the main menu with that episode finished, leads into S2's first in a new S2 playthrough
that imports the slot's choices (`playthrough.dart`). Any other end returns to the menu.

The Jesse row offers the season's Jesses as its character select does, female looks first: S1's three female and three
male looks (Player Choice 1 to 6) and S2's six and six (1 to 12), with the words of the game's `PlayerChoice_GetText`
and each Jesse's portrait (`jesse_choice.dart`). New Game in a new playthrough starts with the pick: the session sets
the start's `jesse` with the season's own `PlayerChoice_Set` before the episode, as the character select's Complete does
([runtime](runtime.md)). A playthrough keeps the Jesse of its slot (`Player Choice` of `metadata_slot.prop`). Both games
ask for Jesse once per playthrough: S1's Play when the slot has no Player Choice, S2's save file creator before Start
Now or Import. S1's Jesse does not carry over in the game; the menu's run from S1's last episode into S2's first takes
S1's Jesse with the same look number. An episode plays the layer of the playthrough's Jesse, `ep<n>_male` or
`ep<n>_female` over the episode's base `ep<n>` ([pipeline](pipeline.md) "The game folder",
[resdesc](../formats/telltale/resdesc.md) "Episode boot"). The catalog lists the layers, the male Jesse's as the
entry and the female Jesse's as the entry's overlay of that Jesse (`CatalogEntry.overlays`), and does not list a base,
which holds no boot. The next episode, the next season and a replay keep it and the next episode plays the male
overlay where the folder lacks the female one. A Jesse without an overlay for the episode is disabled in the dropdown
with the reason ("Female Jesse is not converted for this episode.").

At the end of an episode started from the menu, the menu shows and its popup Episode Complete names the next episode,
or S2's first after S1's last, with Next Episode and Main Menu (`next_episode_popup.dart`). Next Episode starts it as
the end of the episode gave it, in the same slot with its choices, or S2's new playthrough that imports S1's. The exes
go on to the main menu; the popup lets the player stop between episodes (the owner, 2026-12-13).

Save Files has a tab per season and lists each slot's saves (`SaveLoad_GetSaves` and each save's metadata) under a
heading per playthrough, newest first, with the save's preview in the panel; a press loads it. The panel lists the
player's mods that ran as the game made the save, from the store's `mods/`, without those that come with Lectern. A
season's list leaves
out the saves of an episode of the other season: S2's store, made from the store that both seasons once shared, holds
S1's saves of the shared slots. A preview is a 480 by 270 PNG of the 3D picture without the UI in the store's
`previews/`, taken after each `SaveGameToBundle` from the first painted picture that is not dark within 10 s
(`session/save_preview.dart`); the game's own save thumbnails are chapter art. A save without a preview at least as new
as its bundle shows the episode's art while a hidden session renders one (`menu/save_preview_render.dart`): Continue's
boot of that save read-only, without audio, in a 960 by 540 window, for at most 30 s of game time and 15 s of wall time,
one save at a time, about 10 s a save on the Mac. A render starts once its row has been shown 0.7 s, a newer ask
replaces it, leaving Save Files stops it and it does not start where the backdrop would not open for memory.

Save Files and More Options delete saves and playthroughs (`save_delete.dart`): Delete or a pad's Y deletes the save,
Shift with Delete or a pad's X its playthrough, or the panel's buttons. The last save of a playthrough takes the
playthrough with it, its Jesse and its record of choices, so that the next new game takes the empty slot and asks for
Jesse; its question says so. Each asks first with the game's
`popup_delete_header` and `popup_delete_message`, Cancel first and focused as the game's `UI_Confirm` orders them. OK
runs the season's own `SaveLoad_Delete(save, slot)` or `SaveLoad_DeleteSlot(slot)` with `EventLog_Delete` in a session
over the store that is thrown away, on a worker isolate, then removes the deleted resources' files and their entries in
`store.json` (`UserStore.remove`) and writes the bundles that they saved. New Game in a playthrough that has saves asks
with the game's `popup_restartepisode_header` and keeps the playthrough's saves of later episodes: the menu does not run
S2's `SaveLoad_RestartEpisode` (`Menu_Episodes_Restart`), which deletes them. Exit Game asks with the same popup, as
S2's `Menu_Main.lua` asks with `UI_Confirm`.

#### Your Choices and Credits

Your Choices is the menu's own record of each season's playthroughs (`choice_record.dart`): per episode the
consequential choices, those after which the game shows its "will remember that" notification, with the option taken and
the notification's text. The game shows that notification from a script node that calls `Notification_ShowChoice` with a
node of the episode's `ui_episode` dialog, placed after the option it answers and the slot's event log
(`_<slot>_id.estore`) holds each node that the dialogs ran ("Executing Dialog Node"). The record finds those nodes in
every episode's dialogs, walks back from each to its option (through a conditional's case to the conditional) and
matches the log. An episode played to its end more than once keeps its last finished run, a node logged without a "Begin
Episode" (a debug start) counts for the episode whose overlay holds its dialog and a choice made again keeps its last
option. The game's own Stats rows (`ChoiceStats.lua`) need `choice.prop`, which the game downloads from its server and
no install holds.

Credits has S2's About page, a tab per season, a tab of research and a tab of licences. About starts with Lectern and the player's own version, its panel the
player's description, in place of S2's Build Version line. Then it shows S2's `about_text` as the About page in play
fills it (Telltale Engine Version is the exe's `v27 - 03/2017`), then prismarine's
engine release and the game folder's overlays and mods. A season's tab rolls one episode's credits, picked by the arrows
at its top as each season's `Menu_Credits.lua` offers them, built as the season's credits scene builds them
(`credits_data.dart`): S1's `ui_credits<n>` dialog's `text_credits` under its `text_title` in Mojang Bitmap and S2's
`Department Credits Text` chains, each role in yellow over its names, then `text_legal` under `text_episodeTitle` in
GameplayBodySmall (`Credits.lua`, `PopulateCreditText`). The roll scrolls by itself and stops while the player moves it.
Research lists the outside research on the formats of Telltale and FMOD and the tools that studied the shipped games,
each row with its author, the part of the port it helped with and its page (`research.dart`). README.md's
Acknowledgements lists the same projects, which `research_test.dart` checks.
Licences lists Flutter's licence registry with the notices of the code that the packages vendor or port
(`apps/mcsm_player/assets/notices/`).

#### Settings

Settings is one screen of tabs (`UiSettingsScreen`): the way back as a breadcrumb at the top left (`UiBackBar`, on every
page of the menu), the tabs, the shown tab's rows down the left and a panel at the right with the focused row's example
and description, over the main menu's key art dimmed. A line at the bottom right gives the page's inputs
(`settings_hints.dart`). Values change at once. Sizes and margins are the theme's (`UiMetrics`, `UiSpace`) and the look
is S2's: its list button's stone, one focus look (a grey fill and the yellow frame), its slider and its stats tab
backing, with Minecraft's pixel checkbox and scrollbar.

A change takes effect and is saved at once. Restore and Apply are at the bottom left, level with the hint line
(`settings_changes.dart`). Restore sets back every setting changed since Settings opened or since the last Apply, on
every tab. Apply keeps the changes. Both are greyed while nothing changed. Back from Settings with changes asks
with the game's popup, Apply Changes, whose Apply and Restore answer as the buttons do and whose Escape stays on the
page ([pause-menu](../formats/telltale/pause-menu.md) "Apply and Restore"; the exes ask only for S1's toggles and S2's
resolution). Each tab ends with the row Reset to Defaults, which sets the tab's rows that have a default to it, counted
as changes that Restore undoes. The defaults are the game's own for its prefs, such as both volumes at 10 and Subtitle
Size Small [LOCAL S1 and S2 _project.lua, Assets.lua]. A player's option has the player's default. Down from the
last row goes to Restore while there are changes. The panel then lists them, such as "Subtitle Size: Small to Large".
The key bindings count as one setting.

Every glyph of the menus, in the main menu and in play, follows the device that the player touched last
(`UiActiveInput`): a pad's press or a stick past half its travel shows a pad's glyphs and a key, a click, the wheel or a
mouse move shows the keys. A pad's glyphs are Xbox, PlayStation or Nintendo (`UiPadStyle`), picked by Button Prompts in
Controls. Auto takes the style of the pad in use by Sony's or Nintendo's USB vendor id in its SDL GUID or by its name,
else Xbox (`menu/prompts_row.dart`). The Xbox face and shoulder buttons are S2's legend pictures; the other glyphs are
the UI mod's PNGs in `mods/ui/s2/textures/pad_*.png`, drawn from S2's pictures by `tool/pad_glyphs/pad_glyphs.py`.
Nintendo's face buttons go by position, B at the bottom and A at the right.

| tab | rows |
|---|---|
| Controls | The input device, Button Prompts, Mouse Sensitivity, the controls diagram and the remapping ("Controls" below). |
| Audio | Master, music, voice, effects and ambience volume, which scale the mixer's master bus and its top buses as the exes apply the prefs ([sound-runtime](../formats/telltale/sound-runtime.md) "The volume prefs"), live in the menu and in an episode; then the audio output. |
| Display | Subtitles and their size, the window mode, the brightness, the main menu's look and the HDR mod's rows. |
| Graphics | The graphics options, with Game Anti-Aliasing and Interface Anti-Aliasing after Shadow Edges. |
| Gameplay | Invert Y, the reticle's hint dots, Keep Action Selection and Enable Developer Options. |
| Mods | The mods that the player added ("The Mods page" below). |

The tabs hold the items of the game's settings pages with their labels and tooltips (both seasons' Menu_Options.lua) and
the player's own options (`settings_tabs.dart`). The game's prefs are written into both seasons' stores as their Options
menus write them (`PropertySet` on the prefs, then the store's save of `prefs.prop` without its index), a moment after
the last change. Keep Action Selection is the reticle option of the [quirk](../quirks/Q-ui-s2-reticle-verb-gap.md), stored
as `Reticle - Keep Selection In Verb Gaps` as Invert Y is; a pref that the prefs lack is created with its value's type.
The controls diagram is the season's own `ui_diagram` scene, which the menu's session adds, shows one diagram at a time
as Menu_Controls.lua does and mirrors.

The volumes are one value each for the menu, its setup and the episodes (`menu/menu_volumes.dart`).
The seasons' prefs hold them. The menu's sounds, S2's key art music, S1's menu scene in the live backdrop and the
setup's sounds all play at `MenuVolumes.shared`, from their start and at once when a slider moves. S1's backdrop gets
each change as a host pref of its session (`SessionVolumes`), which its own audio then applies as an episode's does.
Before the menu reads its seasons, the volumes come from the newest `prefs.prop` of the seasons' stores. The first
start's setup has the sliders of the master and the music in its Conversion tab. A value set there waits as `volumes` in `launcher.json`
until the menu has read its seasons. The menu then writes it into every season's prefs and removes it from
`launcher.json`. At that point the menu also gives a season whose prefs differ, such as a season converted later, the
newest value. The menu's page of the Game Setup shows the same rows over the menu's own prefs.

The audio output (`menu/audio_rows.dart`, `launch/audio_output.dart`) is three rows. Output Device offers System Default
or a device by its name without the adapter that Windows adds. Output Format offers Automatic with the device's own
layout, then Stereo, 5.1 Surround and 7.1 Surround where the device opens them. Upmix, off by default, shows while the
output plays 5.1 or 7.1. The choice applies at once to the menu's output and an episode's, is kept as `audioOutput` and
is set for every output when the player starts. A saved device that is gone shows with "(not connected)" while the
system default plays. A saved device of another audio system, such as an ALSA device on a Linux computer where
PulseAudio plays, shows as System Default and the system default plays. On Linux the list holds the PulseAudio
sinks by their descriptions, such as "Starship/Matisse HD Audio Controller Analog Stereo", and ALSA's default device
alone when no PulseAudio server answers. The list follows devices added and removed within two seconds, read on a
worker isolate without opening a device, and each output logs the device and format that it opened. The saved device
is set before the first output opens and plays from its first stream. A switch in Settings moves the sound within a
quarter of a second. A chosen sink that goes away plays the system default as not connected until a sink of its name is
back, which then plays again within a second (prismarine's `audio_out.md`).

The window mode (`platform/window_mode.dart`, `menu/window_mode_row.dart`) is Windowed, Borderless or Fullscreen,
Windowed by default. It is kept as `windowMode` in `launcher.json` with the last windowed place and size as
`windowBounds` and applies at the start and at once when it changes. Windowed is a framed window that opens where it was
left. Borderless has no title bar or frame and covers the screen without the fullscreen state of the OS. On macOS it
fills the screen while the menu bar and the Dock hide until the pointer reaches them, below the row of the notch on a
Mac that has one, on Windows it covers the window's monitor and on Linux it is a maximized window without its header
bar, which leaves GNOME Shell's top bar in view. Fullscreen is the OS's own: the fullscreen space of macOS, a window
over the monitor and the taskbar on Windows and `gtk_window_fullscreen` on Linux. The display's resolution stays as it
is in every mode. The window_manager plugin makes the changes (`platform/window_host.dart`), with the monitor's
rectangle from `user32` on Windows and the menu bar's presentation options through the Objective-C runtime on macOS.
Those direct AppKit calls run in an event-loop task of their own. On macOS the engine's UI and platform threads are
one, and showing the menu bar over a Borderless window resizes it, which draws a whole frame within the call. Made
between a frame's begin and its draw, that inner frame cleared the outer one's time stamp and 0.2.2 ended at the switch
from Borderless to Windowed with a null check in `SchedulerBinding.handleDrawFrame`.
Alt+Enter switches between Windowed and the last of the other two on Windows and Linux. Neither the game nor the menus
receive that press. The game binds no Alt key. On macOS View, Enter Full Screen (Control-Command-F) and the window's
green button switch the fullscreen and the mode follows them. The game's own `Windowed` pref
([post](../formats/telltale/visual/post.md) "Render area") follows the mode in both seasons' stores and the game's own
toggle in play switches the mode, on to Windowed and off to the last of the other two. An unattended run keeps its
window where the runner put it and its row says so. Each change logs a line with the mode, the window's place and the
sizes of its view and display, and `MCSM_WINDOW_PROBE=1` adds the bytes a pixel of the window's surfaces there, 8 for
HDR's half floats on macOS.

The brightness is the player's own (`brightness.dart`): a gamma curve out = in ^ (1 / b) on the display values for b
from 0.5 to 1.5, applied by `shaders/brightness.frag` as a filter over the scene's painter, under the UI layer. It
covers the 3D picture and the overlay texts that the scene's painter draws for a slice without UI scenes and captures do
not apply it. It is kept as `Player - Brightness` in percent and 100 draws no filter. Its calibration screen, Set up in
Display and the main menu's first start without `--menu-press`, has S2's gamma screen's layout with S2's logo
(`ui_gamma_image`). A game folder without S2, such as one whose conversion has made only S1 so far, shows S1's title
scaled to the same near black.

HDR output is the mod `mods/hdr` ([design](../superpowers/specs/2026-12-01-hdr-output-design.md)), a program of its own
("Compiled mods" below). On a display that can show HDR it adds HDR (off by default), Peak Brightness, Paper White
(Windows and Linux), a three-step HDR Setup and Glowing Particles (400 % by default on S2's flames, sparks and glows,
[look](look.md)), kept as `Player - HDR*` and `Player - Paper White`. While HDR is on, the window's surfaces hold
extended sRGB in half floats and the output pass applies the brightness, maps the highlights toward the display's peak
and encodes the picture. On macOS the peak follows the display's EDR headroom, which the runner reports once a second,
easing over half a second. On Windows a surface switch at the start retries five times while the view has no swapchain,
then stays SDR with a log line. A captured frame in this range also goes into an EXR file of linear light
(`capture_range.dart`).
A mod extends the player through `UiSettingsExtensions` (mcsm_ui: rows, pages and the render options) and
`FrameOutputs` (mcsm_look_scene: the renderer's last pass). The runners' channel `mcsm/display` has the display's range
and switches the window's (`range`, `changed`, `setRange`; [engine](engine.md)).

#### Compiled mods

A mod can be a program of its own ([design](../superpowers/specs/2026-12-30-compiled-mods-design.md)). `mods/hdr` is
the first one. Its Dart is in `program/`, a package on `packages/lectern_mod`, the interface that a mod's author uses.
`mcsm mods build <folder>` makes `program.dill` and `shaders/` from it, which are not in git. The mod's shaders can
include those of the packages that its `metadata.yml` lists as `includes` of `program`. `prismarine cook` makes both
files for a checkout and the release scripts for a release, which also holds the library that the program compiles to,
one for each CPU (`ShippedPrograms`). Its name has the hash of `program.dill` and the CPU. It has no part of the
compiler, whose file changes when the app is signed. `mcsm mods shipped` checks that the compilers in the release have
the version that made the libraries. The release scripts end with an error when it fails.

`ModPrograms.start` (`lib/src/app/mods/programs/`) starts a program of Lectern's own `mods/` before the first frame's
shaders load. These are the mods of `ShippedPrograms.own`, HDR and Vibrant Visuals. The game folder's pointer decides where
there is one: `enabled: false` turns the mod off, and a pointer to a folder outside of Lectern's `mods/` starts nothing.
Without the pointer the mod starts too, as a game folder that an older Lectern made has no pointer to a newer mod. Free
Combat is a mod of the Mods page and takes no pointer. A program without a library is compiled into `programs/` of the
data folder, which takes about a second. A debug build and an engine without patch 0057 of prismarine start none. The log
has the reason in a line `mod hdr: not started`.

`ModPlayer` joins the program's part in the UI isolate. It is the renderer's `FrameOutput` and an extension of the
settings. The mod gives its rows, the values of its pages and the values of its last pass as data. Lectern draws them.
A page is a file of the mod's `screens/` (`ModPage`). `WindowDisplay` is the bridge to the runner's channel.
`MCSM_HDR_PROBE` logs the values that a page's bright mask has in the window's surface.

The programs in the player's mods folder start by `PlayerPrograms` (`lib/src/app/mods/player_programs.dart`), in the
background and one after another. No code of one runs before the player confirmed that very file:

- `ModTrust` (`mcsm_paths`) keeps the SHA-256 of each confirmed `program.dill` in `trusted_programs.json` of the data
  folder. It is outside of the mods folder, so a folder that somebody copies there brings no answer of its own.
- `PlayerMod.runs` says whether a mod takes part. A mod whose program waits for the player, or was made for another
  interface or another Dart, is off as a whole, with its scripts and files too.
- `PlayerPrograms` reads the file once, compares the hash of these bytes and compiles a copy of them, so a file that
  changes in between does not run. A file that changed ends the running program at the next `sync`: as Settings
  opens, as a mod is added or switched, at the start of an episode and by Reload Mods.
- With Developer Options, My Own Work on the mod's page marks its folder. A changed program there is confirmed by
  itself. A new version through Add a Mod and Remove take the mark away.
- The mark of a session with mods (`ModsMark`) is set before the first program starts and stays until Lectern ends.
  After a run that ended early no program starts before the player answered the question in the main menu. The mod's row
  shows Not started until then, and turning the mod off and on asks again. The press `unclean` of `--menu-press` shows
  the question in an unattended run.
- `RunningProgram.onEnd` reports the end of a running program with its reason. The log gets a line and the settings lose
  the mod's rows at once. `ModLog` writes at most 20 texts of a mod in each second and counts the rest.
  The lines that a part prints have the same limit (`ModPart`), those of a mod's own isolates none.
- The rows of a mod can be in Controls, Audio, Display, Graphics and Gameplay (`UiSettingsExtensions.rowsOf`).
- A mod with the part `Player` can draw screens over the game (`Player.drawScreen`). The host registers each with
  `UiScreens` as `<mod>.<screen>`, and in the model of the mod's own part `Game` it has the name alone (`UiLayer.owner`).
  `DrawnScreen` of `mcsm_ui` sends the changed values and takes the drawing back, a list of 64-bit floats (`DrawOp`) that
  it copies. `DrawingBrush` paints its shapes and pictures and keeps its paints, ways and shapes. Texts, buttons and
  notes are the widgets of our own screens, built again only when one of them changes. A text and a shape go over once,
  by a number. After 2,000 texts, a throw or another look both sides forget them.
- The screen of a fight is such a drawing (`FightPlayer` of `mods/combat/program`, without Flutter).

`PlayerPrograms` also starts the program of a mod that comes with Lectern and has a row in the Mods page, such as Free
Combat. It needs no word of the player, no mark and no answer after a run that ended early. It starts as Lectern starts,
or as the player turns the mod on, and takes part from the next episode. It ends as the player turns the mod off. A
program that does not start, as in a debug build, says why in its row and in the log, and the game is as without the
mod. A capture has these programs alone and none of the player's.

[docs/modding.md](../modding.md) is the guide for authors. `mods/examples/colour_strength` is its example, a slider and
a last pass. It is under the MIT licence as `packages/lectern_mod` is, and `licence_test.dart` there keeps every package
of Lectern out of that package.

Several mods can have a last pass. The one that started last draws while it is active (`FrameOutputs`), and each
follows the display. The window has one range for all of them (`WindowDisplay`): the last one beyond white, until its
mod gives it up or ends. The programs of a mod's `shaders/` load as it starts (`FramePrograms.addMod`).

A session gives its build isolate the running mods (`RunningMod`), which joins their looks there. A mod with the part
`Player` chooses its look by an option in its own rows. A look without that part has no such row and draws for as long as
its mod is on, over the look that the options choose (`ModPrograms.renderPrefs`). Its own folders are
`mods/.data/<id>/` for what the player made and `cache/mods/<id>/` of the data folder. A program whose id another
running mod has does not start.

The header of a recording names each mod of the player with its version, the hash of its files and that of its program,
and under `programs` those of Lectern's own compiled mods. The name of a snapshot has the player's mods with the hash
of their files. A replay with another hash logs it, and the README of a report by F7 lists them.

Dart does not end while a part is alive. Lectern therefore ends its process itself when the system asks it to exit
(`ModsMark`), such as for a closed window or Cmd+Q. On Linux a SIGTERM, as from a logout, takes the way of the closed
window (`linux/runner/term_signal.cc`). On Windows the runner asks Dart at `WM_ENDSESSION`, which a logout and a
shutdown send, and waits up to 4 s for the end (`FlutterWindow::EndSession`). Linux and Windows end the process without
the end code of its libraries (`quitPlayer`). A process whose main thread hangs ends 5 s after it, a second SIGTERM
ends it at once.

#### The Mods page

The tab Mods ([design](../superpowers/specs/2026-12-21-player-mods-design.md)) has Add a Mod, Get Help and a row for
each mod of the player's mods folder ([pipeline](pipeline.md) "The player's mods") in the player's order. The mod at the
top wins where two mods change the same thing. Under the heading Comes with Lectern follow our own mods, Original
Game Fixes, which is on from the start, and Story Mode Extras, which is off. They have the same switch and page, and
Move Up, Move Down and Remove are grey there. A mod's row has a switch, a yellow word for a mod that has a problem and
a chevron. Enter, a pad's A or a click on the row opens the mod's page, left, right and a click on the box switch the
mod (`UiSettingCheck.onOpen`). The panel shows the author, the version, the description, the seasons and the state, On,
Off, Needs a newer Lectern, Not for the installed seasons or Stopped with the reason. The mod's page has the rows of its
`options.yml` with Reset to Defaults, then Move Up, Move Down, Open Folder, Copy Error and Remove. Switches and options
count as changes that Restore undoes. The order, a new mod and a removed one do not.

Add a Mod takes a zip, or a folder with F or a pad's Y. The checks run on a worker isolate. A popup then shows the
title, the author, the seasons, the parts of Lectern that its player script uses, up to two warnings and the line about
the story and the saves. For an installed mod it shows both versions. Cancel has the focus. A mod that a check refuses
shows its reason and nothing is installed. The mod's own texts go through `plainMarkup`, which keeps the characters of
the game's markup as plain text.

Each row says Program or Script in grey, the mods of Lectern's own code none. A mod with a program asks on a page of
its own (`ProgramWarning`) in place of the popup, with Cancel in the focus: as it is added, and as its switch goes on
while it waits. Its words are those of the design. The author's name has a line that nobody checked it. The states of
such a mod are Confirm, Confirm again after a change of its file, Other version with both numbers, Compiling, Does not
compile with the compiler's words, and Stopped. Add a Mod refuses one for another version. The panel of every row on the
page of such a mod has the first sentence of the warning.

In play the same tab shows the mods with their switches greyed and "Change mods from the main menu.". Only the options
change there, and Copy Error works. The page keeps the value in `mods.json` and sends it to the sim as an event of the
UI model's screen `player_mods`. That screen holds each failed mod's number of errors, its first error and whether it
was stopped. `ModNotice` watches it during a session. It drops the errors of the session before, keeps a mod's first
error and its stop in `errors.json` as they happen and the final count at the session's end. `SessionModErrors` adds the
errors of the mod's screens and of its player script. A mod that stopped shows once per session as a notice in the look
of the game's own notifications, one bar below their place, for 7 s.

A mod with textures shows Preparing with its percentage while `ModTextureQueue` runs `mcsm mods prepare` for it
([pipeline](pipeline.md) "Texture packs"), one mod after another in the player's order. The menu looks for such mods as
it opens, as Settings opens, and as a mod is added or switched on, so a new season or episode counts too. The run ends as
an episode starts or the mod changes, and the next one goes on from the finished textures. The textures prepared before
stay in use until then. The panel gives the reason of a failed run and the first picture that was left out. The same run
restores the files of a mod's `restore.yml` from the shipped game ([pipeline](pipeline.md) "Restored files"). A mod that
comes with Lectern shows no state for it, and a file that is missing gives one line in the log.

A session with a mod that the player added sets the mark `.session` in the mods folder before the sim starts, when the
mod applies to its slice. Closing the session or a quit of the program deletes it. A mark at the start of Lectern means
that Lectern ended during such a session, and the main menu asks once whether to turn the player's mods off
(`ModsMark`). A mod whose files do not read is off with its reason and Lectern starts without it. `--mods=off` starts
Lectern without any mod and leaves the mark.

#### Player scripts

A mod's `player.lua` ([design](../superpowers/specs/2026-12-22-player-scripts-design.md)) runs on the UI isolate in
`PlayerScripts` (`apps/mcsm_player/lib/src/app/mods/scripts/`), one Lua state for all mods with globals per mod. It
starts as the main menu first shows. `sync` starts it again when a mod with a `player.lua` was switched, moved, replaced
or removed, and Reload Mods always does. Without such a mod there is no Lua state. A run with a route or a capture has no
player scripts, and a session that replays an input gives them no events.

- The state has the game's Lua (`LuaProfile.minecraft2`). One file can run in both. Its ids and its random
  numbers are kept apart from the other Lua states of the isolate (`_apart`), on which a replay of a sim without an
  isolate of its own depends.
- `PlaySession` is the session as the scripts see it. `frame` compares its scene, camera, pause and count of saves with
  those of the last frame and calls the functions of the events, then those of `frame`. `cut` does not come for the
  first camera of a session. `choice` and `note` come from the game's side ([runtime](runtime.md) "The player's mods").
- A script has 20,000 steps per frame and 1,000,000 at its start, in the main menu, as a session opens or ends and at
  the end of an episode. A script over it is stopped until the scripts start again.
- `PlayerStore` holds the values of `Player.Set` as JSON texts. It writes them a second after a change, at the end of a
  session, in the main menu at once and as the program quits, which ends the session first.
- Remove on the Mods page asks in a second popup whether to delete these values.
- A call of the part `input` is an error in a mod whose `metadata.yml` does not list it. `realtime/script_input.dart`
  holds the input and the clock of a session for the scripts.
  - The scripts get a key and a pad's button after the developer keys and before Lectern's own and the game's. The
    highest mod in the order comes first. One that a script takes reaches nothing else, neither down nor up. The key
    and the button of the pause menu always go on and start a stopped clock again. In the pause menu, on the developer
    page and in the review the scripts get only the way up.
  - `ModActions` holds the actions that the scripts add to Controls. `InputBindings` keeps only what the player bound
    (`mods` in the bindings' JSON) and gives a key that a mod asks for only while no other action has it. An action of
    a mod takes keyboard keys and pad buttons, no mouse button.
  - `Player.Press` posts the game's input itself, past the player's bindings, and lets it go after its game time. A pad
    button goes into the pad's reading.
  - `Player.Speed` and `Player.Hold` set `DebugState.modSpeed` and `modHold`. The speed multiplies the developer's and
    both together stay within 0.1 to 8. Sound plays at 1×. Both go back at a session's open, as the script stops and
    as the scripts start again.
  - `Player.Forward` runs `next:choice` or `next:scene` of the fast-forward after the frame. Both stop at an open
    choice and after half a second in which the person has control (`GameSession.choiceOpen`, `playerHasControl`).
    Lectern answers quick time events and struggles on the way.
- `Player.Story`, `Player.Ran` and `Player.AskedBy` read an episode's story on a worker isolate (`ScriptLibrary`,
  `packages/mcsm_game/lib/src/story/`).
  - A key choice has an option with a note of the game, a key that a conditional reads or a node that a later episode
    asks for with `PersistentLogic_AddKey`. A later episode counts when its dialogs or its scenes read that key, the
    recaps aside.
  - The save slot's event log tells the option taken by the first nodes that only this option leads to.
  - The game writes that log to its file as it saves. For the running episode the sim answers with the nodes of its
    log in memory (`ranItem` in `mod_scripts.dart`), once after each pause and each choice.
- A call of the part `menus` works on `ScriptScreens` (`script_screens.dart`), a UI model of the scripts' own beside the
  one of the session. Only files in the `screens/` of the mod's own folder count.
  - An open screen is a page `modscreen:<mod>.<screen>` of the main menu, or a layer over the game. In play it takes the
    mouse as a screen of the mod's Lua does.
  - The main menu has room for one more row beside Continue. The rows of the mods thus go onto the page Mod Pages as
    soon as there are two (`menu_mod_screens.dart`).
  - `Player.Replace` gives a screen of ours to a mod. `UiStandIns` names the models that `UiLayer` leaves out and
    `UiReplaceables` has the facts that the mod's screen gets for them (`screen_facts.dart`, `prompt_facts.dart` and
    `page_facts.dart` in `mcsm_ui_mod_screens/lib/src/play/`, for the pause menu `pause_page.dart`). The facts are part
    of the API. `screen_facts_test.dart` and `more_facts_test.dart` pin them.
  - A name can have several models, such as the prompts with those of a struggle. Its facts are those of all that are
    open. Of the model `menu` the popup alone is replaced (`UiReplaceable.parts`). The prompts that the renderer draws in
    the 3D scene go too while a mod draws the prompts (`UiAssets.worldDrawn`).
  - A timed prompt has its moment at the end of its time. The letter comes bit by bit until the key turns white, and a
    press more than 0.3 seconds before that fails. The share of the wait is the cell of that picture, 8 steps in both
    seasons. The game gives no finer value.
  - A choice that is picked on a mod's screen is a click of the game's cursor on the hidden button, five frames long.
    A recording holds the click and replays without the mod. The pointer stays off the hidden buttons otherwise.
  - A replacement that fails is dropped for the session and ours draws again from the next frame. That is one with an
    error in its build, layout or paint, one whose script stopped, and where the game waits for the player
    (`UiReplaceable.answered`) one that painted nothing for 0.3 seconds (`ModScreenWatch`). Its reason is in the mod's
    errors of the session. `script_failures_test.dart` tries each.
  - A program replaces screens with `Player.replaces` of `lectern_mod`. `DrawnStandIns` has them, and `ScriptScreens`
    fills them like those of the scripts and draws them in a `UiLayer` of its own. A drawing that throws, a program that
    ended and an empty drawing where the game waits give the place back in the same way.
- A call of the part `saves` reads `ScriptLibrary` (`script_library.dart`). The main menu gives it the lists that it read
  for its own pages (`menu_library.dart`), each time that it reads a season or its choices.
  - `Player.Start` makes the same start map as the main menu's pages (`ScriptLibrary.startOf`) and refuses one that they
    would not offer. A point plays in the first free save slot.
  - It works only while a press of the player runs the function (`PlayerScripts.pressed`). In the main menu the episode
    starts after the function returned. In play the pause menu opens by the game's own key with the popup Start Episode.
  - The game reuses the names of its checkpoints. A save whose file is newer than the main menu's lists is refused.
- The calls of the part `camera` collect in `ScriptLook` (`script_look.dart`), which applies them after the functions of
  a frame. They go back with the session.
  - The camera moves where the frame is built. `RuntimeFrameSource.moveCamera` runs once per frame and `CameraMover`
    (`packages/mcsm_game/lib/src/look/camera_shift.dart`) starts an eased cut from the frame drawn last. The facts of
    the review and the recorder keep the game's camera.
  - `ScriptSession.aiming` takes the offset and the easing back. The UI mod writes the game's `Game_IsPlayMode` into the
    UI model on each tick (`sessionItem`), only while a mod with the part `camera` is on.
  - `Player.Look.Set` goes over the player's render options in the session (`Session.overridePrefs`). Settings shows and
    keeps the player's own.
  - The colours are a colour filter over the 3D frame, below the screens of play.
- The first 20 errors of a script go into the log and the first one with the count onto the mod's page.

#### Menu input and sounds

The arrows and W and S move, left and right (A, D) step a value, Enter and Space press, Escape and Backspace go back and
Q and E switch tabs. Delete clears a binding's slot or deletes the focused save, Shift with Delete its playthrough and R
gives a changed binding its default. Delete is only for an action that deletes (`UiRowAction.deletes`). A row's other
second actions, such as Choose Folder, Continue and Show Log, run by F and then G, and a pad's Y and X run
a row's first and second action of either kind. S2's PC menus map only the arrows, W, A, S, D, Q, E and Enter of the
keys and put their legend's other actions on the mouse and on the pad's face buttons [LOCAL Input.lua, UI_Legend.lua].
F and G, beside the movement keys, are our choice. The mouse moving over a control selects it, as S2's cursor does and a list
scrolling under a still pointer selects nothing. The wheel and a trackpad's pan scroll a list. A pad's d-pad or left
stick, A, B and the shoulder buttons do the same as the keys.

The menu's sounds and music are S2's FMOD events (`ui_select`, `ui_press`, `ui_back`, the slider's, the popup's and the
music `MUS_MakeIt_105_Main`, which S2's key art chore `ui_keyArt.chore` plays) through an audio output over the first S2
episode's banks, closed while an episode plays. The menu has one output at a time (`menu/menu_kit_slot.dart`). Its kit
and sounds do not load while the first start's setup shows, which plays its own. A second show of the menu while its
kit loads waits for that load, the sounds of a kit that a later load replaced close at once and a pause and resume
while the output opens keep that output. In S1's look the menu's output plays the UI sounds and the backdrop's session
plays the music on an output of its own. The live backdrop takes its season before the old session closes, so a second
call for that season opens no second session. An episode started from the menu ends the music by its Stop Trigger: the
music goes on to its next bar line within 3 bars and plays its End section, about 13 s, beside the loading episode. The
Stop Trigger at an episode's start is inferred from the key art scene's chores stopping, not traced [INF].

### Real time

Real time steps the exe's frame dt from a stopwatch and the audio follows the game, sounding FMOD's ring after each
command ([audio](audio.md)). A frame whose first active 3D scene is not the one shown when it was asked waits, which
makes picture and sound switch scenes together. A crash on the sim isolate fails its outstanding requests and shows "The
game stopped" once with the panel still live. A device that renders only with OpenGL ES cannot play and the player says
so at start.

A preloaded scene parses on worker isolates and builds its GPU side paced over frames; every UI scene loads at startup
under the loading screen. A scene switch holds the game, with no tick, while the new host loads (for an S2 slice only
its agents' nodes), its pipelines prewarm and the renderer makes ready what the scene's agents could draw and its
background warm-up has not. A scene's loads thus finish before its first game frame, as in the exe's blocking open and
none waits in play while the clamped dt loses the wall time. The sim's tick that adds a scene first waits for the
scene's reads on the workers (`load.adds`), which start as soon as the scene before it opens ([perf](perf.md)).

The renderer draws every frame of both seasons (`RenderHost` with S1's or S2's plan maker): S2's slices from their
shaders, S1's from the programs that `mcsm cook --programs` wrote into the slice's `cooked/`; a slice without them does
not open. The shown 3D scene comes first, then each UI scene and other drawn 3D scene over it as its own layer, in the
game's scene order. The session paints the cursor and the overlay model over the frame. S1's particle emitters step on
every game frame's own dt, paused or not. With the shown 3D scene hidden (the pause menu) or no 3D camera, S2's frame is
its UI scenes alone, and the hidden scene's emitters go on with their particles. The plan codec ages its objects by
plans as well as by messages, and the plan after the pause menu finds the draws and passes of the plan before it.

With the sim on its own isolate the plans are built on the build isolate, whose replica receives each snapshot and draw
answer just before the UI's own; the UI holds its pose releases until the build isolate has applied that frame. A UI
frame records at most one 60 Hz frame's worth of plans, the newest that arrived. A frame is skipped, its step carried
into the next, while three frames are between their build request and the GPU's end and a plan waits until fewer than
two frames are on the GPU. An inline sim builds the plans on the UI isolate, as its replica resolves texts live in the
sim. On macOS a frame waits for the marker of two frames before on the engine's Metal queue, which keeps Impeller from
reusing a composite's buffers in flight ([perf](perf.md)).

#### Quick cuts

At a camera cut the game holds the last frame of the old shot for some frames (`RenderGate` in `mcsm_game`). Its scripts
need them to find the cut and to switch the lights, and they hide what changes late. Our hold also lasts 4/60 s of game
time at a rate above 60 frames a second, which is about 83 ms at 120 with the frames of the lights.

With the option Quick Cuts of Original Game Fixes, on by default, the player runs these frames in the frame of the cut
(`QuickCuts`, called by `SimHost.tick`). A frame with a cut runs up to 0.3 ms after the cut first. The game's scripts
look for the focus and the lights of the characters in that frame, and see the characters as in the game. The held
frames share the rest of its time, at least 1 ms each. They stop after 12 ms of work and go on in the next frame. The
frames after the cut are up to a quarter shorter until the game's clock is back in time, 2 ms as a rule. A sound at a
cut can come up to a frame before it, and the bridge runs after each of these frames. `GetAverageFrameTime` counts them
as the one frame that shows (`RenderGate.shown`). The game's CameraCutDetector.lua divides the way of the camera by it,
and would take a fast camera for a cut. The option has four parts:

- `RenderGate.quick` lets a hold count frames alone, two at most, when the scene stays the same. A hold at a change of
  the scene lasts as in the game. The same goes for a hold that no camera cut asks for. A cut asks for four frames and
  the end of a chore's camera for one, while a step through a door asks for three and the end of a scene for ten.
- `settleAtCuts` ([runtime](runtime.md)) sets the switches of a chore up to 0.1 s after a cut just after the cut.
- `ChoreData.switches` has the times of those that stay. The frame is held until the last one in the chores that have
  the camera, in their inner chores (`GameSessionCuts` in `session_wiring.dart`) and in each chore that begins with
  the cut, such as the one of a group of agents. It is never held for longer than the game's own hold hides, 83 ms at
  a cut to another camera and 50 ms at a cut within a camera (`RenderGate.hides`). The loops of water and fire that
  run already belong to no cut and hold nothing. A next cut within that time counts too and begins the hold anew
  (`RenderGate.again`), as the game never shows the shot between them.
- `mods/fixes/s1/scripts/CameraLens.lua` lets the focus of Season One go at once to a character who comes into a new
  shot or turns to the camera within the time that the game holds. The game looks for the focus after its hold, and a
  frame after a cut within a camera, and finds him in focus.

A recording holds the extra frames as frames of its own, thus a replay adds none. The header of a recording and a
snapshot carry the option, and a replay takes it from there. A capture shows every frame and adds none.

### Capture mode

Capture mode (`--capture=<dir> --at=<times>`) renders every requested frame inline with `events.jsonl` and a lockstep
`audio.wav`; captures take `--start-at` and `--route` and keep their `--size`. A captured frame is composed as the
real-time stack shows it (`capture_ui.dart`): the renderer's picture, the overlay and the UI layer at the capture's size
and a pixel ratio of 1, with the cursor over the UI layer. The capture waits for the UI kit, brings the UI model to the
frame of the picture that it shoots and loads every texture that the screens start to read before it draws. A frame that
RenderDelay holds keeps the model of the last drawn frame and the UI's own motions draw at their end (`UiMotion` is
off). Two captures give byte-identical frames: Impeller's text-shadow cache reuses a blurred text only for the same
text, style and sub-pixel position ([engine](engine.md) patch 0019).

A capture steps at 1/60 s (`MCSM_CAPTURE_DT`), its route was recorded at 1/30 s and its clock runs one route frame
behind. For a frame-for-frame comparison with the exe at 1/30 s, capture with `MCSM_CAPTURE_DT=0.033333335` and ask for
headless frame f at `--at=(f−1)/30`. At 1/60 s steps a camera cut that the exe holds shows the port's next, already cut,
frame; stepped at 1/30 s, the rebuilt town's opening cuts and Ride C's cut at 123.5 s fall on the exe's frames
(`$MCSM_DATA/evidence/ep202x/fight/dense.sh` with `DT30=1`).

### The UI layer

`UiLayer` (`packages/mcsm_ui`) draws, over the 3D view, each open screen of an extension's UI model that a build-time
mod registered with `UiScreens`, in the rectangle that the 3D view fills. It lays them out with the S2 theme kit
(`Session.uiKit`, loaded from the game folder's `s2/` in both seasons) and rebuilds only on a frame that changed the
model. The kit, the play screens, the cursor and the menu's episode art find a texture's picture through
`overlayTextureFile` and `sliceTextureFile` of `mcsm_paths`: its KTX2 file, else a mod's own PNG art of the same stem.
`decodeTextureImage` makes a KTX2 file's first level an image, its texels multiplied by their alpha and rounded as
Flutter's PNG decoder rounds them (`(c · a + 127) / 255`), so the picture is the PNG's to the bit. A font's pages are
its textures `<font>_page<i>`. `texture_png_reads_test.dart` of `tools/mcsm` fails on code that reads a converted
texture as a PNG. The game side of the screens, their module files and bindings, is in [runtime](runtime.md) "The UI mod and
PrismUI".

The layer shows the model of the frame whose picture is painted (`GameView.shownUis`). Each display frame takes the
newest finished picture at its start (`RenderHost.latch`) and brings the shown model up to that picture's frame, which
changes a fade or a screen with the 3D view in the frame that paints it, not two to four frames before. It then gives
the runner the presentation copy that it paints (`FrameRunner.showing`). The engine's raster thread draws a display
frame while the next one builds. A frame recorded meanwhile does not write that copy, or the screen would show a later
picture and then an earlier one, as in Ep102's courtyard when the GPU is the bound. The screens get
that frame's game clock (`UiScreenContext.clock`). While the plans draw no picture, as while S1's pause menu shows, the
newest frame shows as its plan is asked and the menus answer input in the tick's own frame. The layer holds a change
back at most 16 changes and 8 frames. The plan makers draw `GameView.drawn`, the active scenes without those that the UI
draws in their place; the scene hosts still load those scenes.

A screen's input goes to the sim as an `ExtensionOp` of its extension's id; a replay drops the widgets' input and gives
its own. The screens draw in the order of the priorities of the scenes that they stand for, as the renderer orders the
UI scenes: Ep201's subtitles (215) draw over the paused text (210), other episodes' (200) under it. The player paints
the cursor over the UI layer, as the exe draws its cursor after every scene. A screen registered with
`UiPlatformPointer` (`menu` and `dialogBox` while they show an item) shows the OS pointer in place of the game's cursor.

#### Screens of play

The screens of play (`lib/src/play/`) draw what the hidden scenes show in S2's look at the places that the bindings
give through each scene's camera. They take no input: the game's own hit tests on the hidden buttons see the clicks
where the screens draw the buttons. The dialog choices draw S2's buttons with S2's bitmap font. S1's choices take the
places of S2's two rows: two choices, which both games give the second and third buttons, side by side in the lower
row and three with the lone one in the lower row's middle, as S2's odd show chore places it. S2's two choices on its
second and third buttons draw the same way, while two on its third and fourth buttons are already level in its lower
row. The places are those of the set of choices that showed together: once one is picked the others fade out and it
holds for its press where it was (`ChoiceSet`), until no choice shows. The option Look Both Ways has the two draw the
other way round with a mouse where the first one belongs to the left side of the scene (`firstChoiceLeft`). The timer
bar is cut to the share of the chore left, in the colour that its chore keys from green to red. The subtitles draw the
shown part of the line on its Text Background box. S1's notifications draw as S2's bar at S2's place, 78 pixels high
at 1080 lines as the shipped S2 bar. S1's data has no notification sound (no sound track in its notification chores,
no emitter, no Lua call, no such event in its banks); S2's show chores key `UI_SFX_Dialog_Tutorial`,
`UI_SFX_Notification` and `UI_SFX_Branch` on the emitter of the episode's audio scene and the UI mod plays S2's sounds
for S1's notifications ([audio](audio.md) "Extra banks").

A black fill (a Text Background, the HUD's fade) darkens the picture as the season's renderer blends it. S2's UI views
blend in linear light through the sRGB view, while Flutter blends the sRGB values and a fill of alpha a draws there at 1
− (1 − a)^(1/2.2) (`darkenAlpha`, by `GameSeason.linearUiBlend`). S1's renderer blends display values
([materials](../formats/telltale/visual/materials.md)) and its fills draw at their own alpha. A light text or mesh part
of alpha a draws in S2 at a^(1/2.2) (`lightenAlpha`): Ep205's verb label at 0.19 shows as 0.47 and the shipped verb pill
of 0.6 as 0.8. A text fades by its Text Alpha Multiply and its colour's alpha alone, as the renderer and both exes draw
Text2 ([text](../formats/telltale/visual/text.md) "Visibility"); Render Constant Alpha and the UI material's alpha fade
the agent's mesh.

A play screen draws each bound agent as its UI mesh (`mirrorScreen`): the glTF's textured parts flattened to the mesh's
x and y, the faces of a part with depth that turn away from the UI camera left out and the rest far to near, each part
point-sampled with the texture that its binding gives, through the projection of the mesh's axes at the agent's place
(an agent turned out of the view plane draws narrowed, as Ep202's Q prompt at 239.3 s). A solid mesh and a struggle
meter turned out of the view plane draw each vertex through the scene's camera. A tinted or faded mesh carries its tint
and alpha as its vertices' colours, as Impeller drops a layer's colour filter for every tinted agent of a picture after
the first. The binding gives each texture instance the texture that a ShaderOverrideTexture or its material's runtime
diffuse key sets and hides an instance whose runtime `Material - Visible` is off. An S1 mesh's materials take the
runtime keys that S1's chores set by their textures' names (`ui_heartFull - Texture`, `- Visible`, `- Move U` to `-
Scale V`; `UiLegacyMaterials`) and an S2 mesh's take `Material - Diffuse Move U` to `- Diffuse Scale V`; a move by a
whole texture draws the texture in place (S2's recipe button keys Diffuse Move V 1). S2's meshes and textures come from
the game folder's `s2` season (`PlayAssets`). A batch of S2's own vertex streams (the QTE arrow) draws with its
material's diffuse texture and an agent bound with the joint that its mesh is skinned to draws where that joint's pose
moves it. An S1 scene's mesh draws as the S2 mesh of its name or of `lookMeshes` (`ui_action_*` as
`ui_quicktimeEvent_*`) at the S1 mesh's height, else as itself in its bind pose.

A struggle meter draws as its season's own mesh (S2's `ui_quicktimeEvent_struggleMashProgressFill`, S1's thin
`ui_struggle_mashProgressFill`): the band round a key while the keyboard's fill chore plays, else the ring round a pad
button, its texture moved along u by half the fill chore's share, which fills the band clockwise from the top. S2's
meter takes the green that S2's fill chores key, as the ring and the band share one texture name; S1's takes the agent's
colour that S1's fill chores key. A part of S2's prompt that stands for a texture of S1's prompt (`lookTextures`)
follows the keys of S1's texture, which hides S1's plain prompt's progress picture and plays S1's timed prompt's
progress flipbook (`ui_action_PromptKeyboardProgress<key>`, four by two frames in both seasons) with S1's own pointer
above the lit key (`ownParts`).

The prompts in play take the look of the input that the player bound, in the pad style in use (`prompt_*.dart`). A QTE
prompt mesh of S2, which S1's QTE prompts draw as, draws as the prompt of the shown input: an Xbox face button or
trigger as its own S2 mesh, Nintendo's face buttons as S2's letters by position and the PlayStation symbols, the other
triggers and buttons and the keys as the cells of their shapes on the base's body, in the UI mod's stones
(`mods/ui/s2/textures/prompt_stone_*.png`). A key's label longer than two letters takes the wide Shift key and a mouse
button the mouse's prompt. Each part keeps the texture name of the game's part of the same role, which the game's chores
show, hide and move. The flat pictures of a button (the reticle's verb buttons, the death screen's retry, the
notifications' pictures, `UiAssets.swap`) and the menus' hint lines (`UiHintGlyph`) draw the glyph of the bound input.
The in-world prompts of a QTE, S1's `ui_actionInWorld_<button>_icon` and S2's `ui_quicktimeEventInWorld` prompts and
struggle buttons, are agents of the 3D scene, which the renderer draws in the game's look. In another look the screen
`qte` draws them through the scene's camera over the picture (items with `world`) and the renderer leaves them out
from its next plan (`UiAssets.worldDrawn`, `RuntimeFrameSource.hostHidden`), as for Ep102's levers in Ellie's interior.

#### Presentation, menu and reticle screens

The screen `present` (`lib/src/present/`) draws mirrored scenes whole: each agent's mesh and text by its scene's
priority, then the draw list of the scene's view, then its Render Layer, texts after the meshes of their layer. Meshes
are tinted by the UI material's colour and light intensity and texts draw in S2's bitmap fonts (S1's Mojang Bitmap and
Pexico as S2's Gameplay fonts) at the agent's place, sized by its depth and its reference screen's height and wrapped at
Text Width × 100. The screen `menu` mirrors the menus' scenes the same way with S1's menu meshes as S2's and each legend
text as S2's legend buttons and the screen `reticle` mirrors `ui_reticle`.
S1's reticle (`reticle_verbs.dart`) draws each verb as S2's verb at S1's verb button and, on a pad, S2's face button
of that verb beside its icon, from S1's `ui_reticle_expandDefaultFacebutton1` to `4`, which S1's `Reticle.lua` shows
with the verbs and gives their mesh only in pad mode. The flat picture of the button follows the pad's style.

S1's popups (`UI_Popup.lua`) and both seasons' dialog boxes (`DialogBox.lua`) draw in one popup look
(`popup_look.dart`) at S2's dialog box's place. S2's brightness popup and `UI_PopupWindow` popups draw mirrored.

The pause menu in play is the player's own in both seasons ([pause menu
design](../superpowers/specs/2026-12-13-flutter-pause-menu-design.md); the game's menu is traced in
[pause-menu](../formats/telltale/pause-menu.md)). Escape or a pad's Start runs the game's `UI_OnButtonMenu` and
`Menu_Open`, which pause the game, hide the paused scenes, start S1's pause music and play the menu's chores as
shipped. The UI mod's module file `Menu_Pause.lua` of each season replaces only the builder of the list,
`Menu_Pause`. It reads the game's texts of the menu and its prefs into the screen `pause` and opens it in place of the
game's Lua menu. A game folder without the UI mod shows the game's own menu.

While the screen `pause` is open the player draws the menu over the dimmed game (`realtime/pause_page.dart`) and takes
the keys, a pad and the pointer; the game receives none of them. The list holds Resume Game, Settings, the entries of
the player's mods ("Screens of mods" below), Main Menu, Exit Game and, with Enable Developer Options, Developer, at the main menu's place in the main menu's list buttons. The
pointer over a button focuses it. Escape, Backspace and B resume the game from the list and go back a page elsewhere.
A pad's Start goes back a page in Settings and resumes from the list. Main Menu and Exit Game ask with the game's
popups and run `Menu_Pause_Main` and `EngineQuit`. Resume Game runs `Menu_Pause_Close` and the menu fades out over the
game's hide chore, 1.0 s in S1 and 0.6 s in S2. A Resume Game while S1's show chore of 1.0 s still plays closes the
menu once it is open. These presses are inputs of the UI mod's screen, which routes record and replays give back.

Settings in play is the main menu's Settings with the path "Paused / Settings" and the same tabs and rows
(`settings_tabs.dart` over `SettingsHost`, `realtime/play_settings.dart`), without the Game tab and the rows that open
pages of the main menu (the controls diagram and Brightness Setup). A game's pref takes its value at once in the
running episode, as the game's immediate settings write it. The game saves its prefs 0.6 s after the last change.
A player's option applies to the running episode at once and the launcher keeps it.

`mods/ui/packages/mcsm_ui_mod_screens/test/play_trace_render_test.dart` renders the screens of a `ui_trace` or
`ui_scenes --trace` line at given times to PNG files (`PLAY_TRACE`, `PLAY_AT`, `PLAY_OUT`, `PLAY_LOOK`), for
side-by-sides with the shipped UI's frames.

#### Screens of mods

A file `screens/<screen>.rfwtxt` of a mod that the player added is the screen `<mod>.<screen>` of the UI model. `Session`
reads and parses the files of the active mods on another isolate as it opens (`ModScreens.load`). `ModScreenLayer` draws
the open ones over the game's screens and under the cursor, the pause menu and the developer page, the lowest mod
first. A capture draws them too and waits for their pictures. A later file of the same mod in the folder of the season
or episode replaces the mod's own (`PlayerMod.file`).

- **Text.** The format is that of the package `rfw`. A file imports `core` and `lectern` and gives a widget `root`. It
  may hold 1 MB and 256 levels of nesting. `checkModScreen` answers with the line and the reason of a mistake, also for
  a widget or an argument that the libraries lack.
- **Lengths** are reference pixels, 1920 by 1080 over the game's 16:9 view at any window size.
- **`core`** holds rfw's layout widgets: `Align`, `AspectRatio`, `Center`, `Column`, `Expanded`, `FittedBox`, `Flexible`,
  `FractionallySizedBox`, `GridView`, `IntrinsicHeight`, `IntrinsicWidth`, `ListView`, `Padding`, `Positioned`, `Row`,
  `SingleChildScrollView`, `SizedBox`, `SizedBoxExpand`, `SizedBoxShrink`, `Spacer`, `Stack` and `Wrap`.
- **`lectern`** holds the game's look:

| Widget | Arguments |
|---|---|
| `Text` | `text` (a value or a list of values, joined), `style` (`title`, `header`, `label`, `body`), `color`, `scale`, `align`, `width` (the text wraps in it), `maxLines` |
| `Button` | `label` or `child`, `width`, `height`, `color`, `enabled`, `autofocus`, `onPress`, `onSelect` |
| `Panel` | `look` (`plain`, `stone`, `window`), `color`, `width`, `height`, `padding`, `child` |
| `ListRow` | `label`, `value`, `width`, `enabled`, `autofocus`, `onPress`, `onStep` (its event carries `value`, -1 or 1), `onSelect` |
| `Slider` | `label`, `value`, `min`, `max`, `step`, `text`, `width`, `enabled`, `autofocus`, `onChange` (its event carries `value`), `onSelect` |
| `Legend` | `entries`, each `{ label: "Back", input: "back" }`. The inputs are `press`, `back`, `sides`, `upDown` and `zoom` |
| `Picture` | `name` (of `pictures/<name>.png` of the mod, else of the season's UI textures), `width`, `height`, `fit`, `color`, `opacity`, `nearest` |
| `PanZoom` | `width` and `height` of the content, `x` and `y` of its point in the middle, `scale`, `minScale`, `maxScale`, `children` |
| `Line` | `x1`, `y1`, `x2`, `y2`, `width`, `color`, inside a `Stack` or a `PanZoom` |
| `SettingSlider` | `value` from 0 to 1, `step`, `width`, `autofocus`, `onChange` (its event carries `value`), `onPress` (Enter). It is the slider of the settings without a row |
| `StoneButton` | `label`, `width`, `autofocus`, `onPress`. It is the button of Lectern's own pages |
| `BrightMask` | `name` (of the season's UI textures), `left`, `top`, `right`, `bottom` (shares of its size), `mask` and `field` (values in extended sRGB, 1 for white) |

- **Data.** `data.<item>.<key>` is a value of the screen's item. The items `nodes#1`, `nodes#2` and so on are the list
  `data.nodes` in the order of their numbers, for a loop such as `...for n in data.nodes:`. Each entry has its item's
  name as `id`. Only a changed item is given to the widgets.
- **Events.** `event "press" { item: "restart" }` is posted as `UiEvent('<mod>.<screen>', 'restart', 'press', value)`.
- **Input.** A screen over the running game takes the pointer on its panels and controls alone. The game receives
  neither the press nor the scroll that a widget took (`ModPointer`). It takes none while the game hides its cursor, and never the keys or a pad.
  A screen that the pause menu opened takes the keys, a pad and the pointer. The arrows move between its controls, a
  `PanZoom` follows the selected one, and Q and E or a pad's shoulder buttons zoom it.
  `ModList` gives each scrolling list of `core` a controller and the arguments `fade`, `show` and `stops`
  ([guide](../modding.md) "Screens"). The keys go to the views of the screen (`ModKeyView`), the last one first, where
  no control is in their direction. A list lays out only the children around its view, thus a far child is found in a
  few jumps by the size of the others.
- **Failures.** A file with a mistake is left out. A screen whose widgets fail to build, lay out or paint draws nothing
  from that frame on, and the others stay. The reason goes to the log and to the mod's errors
  (`PlayerMods.setErrors`). An error widget never shows in a mod's screen (`ModScreenErrors`).

The pause menu lists the entries of the mods under Settings, from the items `<mod>#pause<n>` of the model's screen
`player_mods`. A press goes to the game as `UiEvent('player_mods', '<mod>#pause<n>', 'press')`. The menu shows the
entry's screen in the list's place once the game's Lua has opened it. Escape, B and Start close it and return to the
list. More than eight entries scroll.

### Recordings and replays

A run that keeps its record for diagnosis (`PlayerArgs.diagnostics`) writes the files below into `runs/<stamp>/`, records
its route, keeps the F7 review's frame history and logs its frame gaps at its end. A developer's run keeps it. A run that
the main menu started keeps it only while Enable Developer Options is on at the session's start, and the menu's backdrop
keeps none. Without it the session copies no frame, records no route, writes no file under `runs/` and runs no snapshot
shadow. Its crash and its log lines still go to the console and to `MCSM_LOG_FILE`.

Such a run writes `runs/<stamp>/route.jsonl` ([route](../formats/port/route.md)): per frame the dt, focus, cursor, keys,
posted events, pad state and the host's changes and a header with the seed and the start with a store snapshot. The sim
writes each line into the file within about a second and keeps only the lines that wait for the write; F5, F12 and a
restart with this run's route read the file. A duster result whose words equal the last ones of its light and system
is written without them. The frame gaps of the end report are counts per tenth of a millisecond. A replay
reopens the header's store snapshot read-only and saves again only when the run itself goes on after it; on another computer it looks for the same `saves/snapshots/<stamp>` under
that computer's data folder (`localStorePath`). Without it the game boots on an empty store and the run's snapshots,
which refer to the store's bundles, are not read ("no store bundle").

A route replays exactly, headless or in the player, on the build and slice that recorded it; a game-logic fix or a
reslice forks it where it first acts. Everything the live sim does to the game goes through the route or happens in
replays too (god mode) and the live autopilot's reads of the game's Lua leave its object ids as they were
([runtime](runtime.md) "Lua"). A recording keeps its overlay by its name, such as `ep201` (`recordedSlice`). Without
`--slice` a route plays on its header's slice (`resolveSlice`): an older route's folder of another computer plays the
overlay of the same name in this game folder and the log gives the slice in use. `--route=<route.jsonl> --start-at=…`
fast-forwards at about 8 times real time from the latest snapshot, then plays the route's frames until the window's
input takes over. While a route replays in real time, the renderer draws at the recorded window's screen
(`routeScreenWidth`, `routeScreenHeight`), scaled into the replay's window and follows the recorded resizes at their
frames.

A real-time run also writes `events.jsonl` every 10 s and `trace.jsonl` (`run_trace.dart`), a line per tick with the
game time, the wall step clamped at 0.1 s, `clock` (unclamped wall seconds), focus, keys, cursor, Jesse's and the
camera's place, S2's pictures shown and the next picture's wait. Each cut (the game's RenderDelay hold) and scene switch
is a `switch` event (`SwitchClock`): `ms` from its request to the first frame shown of a plan asked for after it,
`frozen` from the last frame shown before it, its ticks and game time, the frame sections inside it and the runner's
loads by kind and asker (`LoadTally`). A frame shows at its picture's first paint, or at once when its plan draws no
picture, as while the pause menu hides the scene. The time that the window is off screen (hidden, minimised or
suspended) is not in `ms` and `frozen` but in `away`. A hold of 250 ms or more is also logged (`slow switch`) and
`apps/mcsm_player/tool/switches.py <trace> [min ms]` lists them. Once a second a line carries `mem` in MB: `rss`, `footprint` (prismarine_jobs'
`processFootprint`: Activity Monitor's figure on macOS, the anonymous resident and swapped memory on Linux, the private
bytes on Windows), `gpu` (Flutter GPU's textures and buffers) and `pcm` (the decoded-audio cache). The Dart heap needs
an engine call that the release engine lacks ([perf](perf.md) "Memory over an episode").

`PRISMARINE_HEAP_SNAPSHOT=<dir>:<t>,…` (or `MCSM_HEAP_SNAPSHOT`) writes the isolate group's whole Dart heap at each game
time as `<dir>/heap-<t>.dartheap`, in profile and debug builds only; each write holds the game about 7 to 25 s.
`PRISMARINE_MEM_LOG=<seconds>` (or `MCSM_MEM_LOG`) logs each isolate's memory census that often (`mem ui|build|sim <wall
ms> …`): the resident set, the decoded-audio cache, render targets, pipelines, textures and meshes, Flutter GPU's
buffers by owner (`GpuMemory.tag`) and the sim's chores, clips and agents.

### Debug tools

Gameplay's Enable Developer Options (`Player - Developer Options`, off by default; `developer_options.dart`) shows the
pause menu's Developer entry, the Debug tab of More Options and the Developer group of the remapping and lets the debug
keys act in a run that the main menu started. Without them the shipped debug menu does not open: the UI mod's
`DebugMenu.lua` module file wraps the global `DebugMenu_ToggleButtons`, which the pad's Back, F1 and every other way
into `ui_debug` call, and returns unless `PrismUI.DebugMenuAllowed()` is true or the menu is already open. The sim
session's `debugMenuAllowed` follows the option at the session's open and when it changes in play. S2's menu never
opens, as its install lacks the DebugMenu resource set that `IsDebugBuild()` asks for. A developer's run (`--slice`, `--launcher`, a replay or a capture) has
them always. The option takes effect at once for the keys, the pause menu's entry, the frame graph and the tracer. The
run folder, the route and the review's frames start with the next session after it is turned on, such as a restart or
the next episode. F5, F6, F7 and F12 in a session without them log that the session keeps no run folder. The debug keys are bindings (`developerActions` in `platform/bindings.dart`): F1 the panel, F2 the free camera, F3 the log, F4
the [look's editor](look.md), F5 a debug save, F6 the frame recorder, F7 the review, F12 a dump, P holds the game and [ steps it. The speed keys 1 to 8
are fixed and act only while the panel is open. A key that types a character stays with a panel's field that has the
keyboard. A run without the player's bindings has the defaults.

The pause menu's Developer button opens the developer page. The page (`realtime/developer_page.dart`), Paused / Developer, has four tabs:

- Run: Hold the Game, Step, Speed from 0.1× to 8×, Autopilot, God Mode, the restart's route, Restart Episode and, in a
  developer's run, the Developer Launcher.
- Skip: the episode's game points first, the buttons of its shipped debug menu in the menu's order (`skip_rows.dart`,
  read on a worker isolate when the page first opens). A press starts the episode again at that point as the launcher
  starts the button, in a new playthrough in a run of the main menu. The By Scene row under Animations below them shows
  the slice's cutscene and environment chores under their scenes, and an episode without a debug menu shows them at
  once. A press on a chore resumes the game and runs it fast to the chore; Restart At starts again along the route.
- Saves: Save Here, Last Checkpoint, Reload Mods, the debug saves and the game saves. Reload Mods reads the files of
  the player's mods again and continues from the last checkpoint. It does not prepare a changed texture again.
- Graphics: Render Quality and S2's graphics options.

The F1 panel holds pause, step, speed, skip, restart at, god mode (no combat damage or stamina loss; it turns the
autopilot on), the autopilot, Render Quality, S2's graphics options, the frame graph and the tracer and the game state
(scenes, chores, agents, Lua threads, dialogs, choices, facts). The live autopilot also clicks through an episode's end
(S2's Continue once the closing credits end, and S1's offline stats popup without the UI mod), which takes a run of the
main menu on into the next episode. The other tools write into the run's folder
([dumps](../formats/port/dumps.md)):

- F12: `screenshot.png`, `state.json`, `route.jsonl`, a README with the reproduce command and the window's last eight
  frames.
- F2: a camera that flies through the scene (`debug/free_cam.dart`, `realtime/free_look.dart`), also while P holds the
  game. W, A, S and D move it, E and Q go up and down, Shift is four times as fast, the wheel sets the speed and a held
  mouse button turns it. A pad flies it with its sticks and triggers. The game receives no input meanwhile. It moves the
  drawn frame alone (`CameraShift.free`), so the scripts, the sound and a recording keep the game's camera. A new scene
  starts it at the game's camera.
- F5: a route and the moment's game save. A load replays the route and falls back to the game save.
- F6: the next 2 s or so of painted frames as the window shows them, cut to the game's screen (`<n>.shot.png`), with
  `frames.jsonl` (camera, lights, look objects, shadows) in `frames/<n>/`.
- F7: the review of the last 3 s of shown frames (a GPU ring), to scrub, mark with point, arrow, pen or box, add a note
  and save an issue with re-render commands. Each frame is the window's picture cut to the game's screen at 640 by 360:
  the 3D view with the overlay, the UI's screens, the cursor and the developer page, as a dump's screenshot holds them
  (`debug/review_shots.dart`). Flutter rasterizes the picture after the frame and the ring receives it a frame or two
  later, in the order of showing. The ring keeps a frame for each new 3D picture and, over a held picture such as the
  pause menu's, for each new game frame. The review opens once the frames shown before the key are in the ring. Over a
  held game it takes one more picture, which shows the free camera and the changes of the look's editor. An issue also
  has the game's screen at the window's size (`window.png`, with the newest frame's marks `window.marked.png`) and the
  place of the free camera, which goes on after the review.
- `--catch=on`: reads back every frame and the window's own surface and flags bright one-frame patches into
  `<run>/caught/`.
- `--profile=<dir>`: per-frame sections, loads, gaps and loop lag ([perf](perf.md)).

The app's icon and the README's `docs/logo.png` are a prismarine warrior's head with glowing eyes, rendered by
`apps/mcsm_player/tool/make_icon.py --slice=<slice>` from the slice's meshes and skin. Every size is drawn for itself on
a flat dark green tile without resampling; the README shows the logo at an exact half. It is a work made from game art
that may go into git ([rules](../memory/rules.md)) and without a slice the script draws a stand-in.

### Controls

The remapping is the player's own, in the Controls tab (`bindings.dart`, `UiSettingBinding`). Each action of the
keyboard and mouse keeps the key or button that both seasons' input maps bind (`*.imap`: Move Forward is W, Up the up
arrow, Run Shift, Confirm Enter, Select the left button, Cancel the right one, Q and E Action, Pause Space, Pause Menu
Escape, Show Selectables T) and has two slots for the player's inputs. Each of the game's sixteen pad buttons and
triggers has the physical button that drives it, a permutation. An input taken from another action swaps there, the
player's own keys (F1, F2, F3, F4, F5, F6, F7, F12, P, \[) are refused, Reset to Defaults and a row's Default give the action
its own inputs again and the panel says what changed. The in-play settings, the game's own pages, have no remapping.

The bindings are kept in `launcher.json` (`bindings`) and apply to the player's own starts (`plainStart`): `PlayerApp`
turns a pressed key or mouse button into the game's input of its action before the game receives it
(`InputBindings.gameInput`) and `padStateOf` builds the game's pad from the bound buttons. The fights of the mod Free
Combat have inputs of their own (`FightBindings`), which count while the mod's screen `fight` is open. The page shows
their rows only with the mod on. The game's maps and the main
menu's keys stay as shipped. Scripted, captured and unattended runs keep the game's inputs and a route records what the
game received. The prompts in play show the bound inputs (`UiActiveInput.bound`); a capture or a replay keeps the game's
inputs and the Xbox glyphs unless `MCSM_PROMPT_BINDINGS=launcher` asks for the launcher's.

The game's own input maps take the keys and the pad. In S2's free walk W, A, S and D, the arrows and the d-pad or the
left stick walk Jesse camera-relative, Shift or the right bumper or trigger runs and the reticle's click uses an object
(Minecraft2Navigate.lua over the new walk animator, [walk-animator](../formats/s2/walk-animator.md)).

Mouse Sensitivity in Controls is the player's own option (`platform/mouse_sensitivity.dart`), as neither season's
Options menu or prefs has one. The Controls page of the settings in play shows it too, in both seasons. Both seasons' ReticleController turns the camera and moves the reticle by the cursor's
offset from the place where the game re-centred it. The option multiplies that offset. It applies while the game hides
its cursor and re-centres it every frame and no screen shows the platform's pointer (`scalesLook`), as in S2's free
walk. The menus' pointer and a cursor that the game hides and leaves alone keep their speed. The scale is applied in
one place, where the player posts the game's cursor (`_postCursor` in `realtime_input.dart`), to the cursor of the
held pointer and of the warps alike, before a route records it. A route therefore replays the turn that was played,
whatever the setting of its player. The slider goes from 25 % to 400 % on a logarithmic scale in steps of the fourth
root of 2, with 100 % in the middle. It is kept as `Player - Mouse Sensitivity` in percent in the render options of
`launcher.json`. At 100 % the option is removed and the turn is the exe's bit for bit. A change applies from the next
read of the cursor.

Game Anti-Aliasing in Graphics is the game's `FX anti-aliasing` pref with the player's own label and description. It
smooths the edges of the 3D picture. The game's own Graphics page in play keeps the game's label, Anti-Aliasing.

Interface Anti-Aliasing in Graphics is the player's own option (`platform/ui_msaa.dart`): the MSAA sample count of the
root layer, the layer of Flutter that holds the menus, the screens in play and the game's picture. Its values are Off,
2x, 4x and 8x with 4x by default. It is kept as `Player - Interface MSAA` in the render options of `launcher.json` and
removed at 4x. The Graphics pages in play show it too, in both seasons. `UiMsaaSetting`, a settings extension, gives
the count to the engine at the start and after each change through flutter_gpu's `prismarineRootSampleCount` (engine
patch 0049). The next frame draws at the new count without a restart. A count that the graphics card lacks takes no
pick in the list, such as 8x on an Apple M2 Pro. A saved choice of it draws at the highest count that the card has.
Most of the menu's pictures and text are textures. The count changes only the edges of shapes, a few hundred pixels of
the Graphics page at 3840 x 2096 between Off and 4x. On an RTX 4060 Ti at 3840 x 2160 the layer's samples take about
30 MB of graphics memory at Off, 130 MB at 2x, 255 MB at 4x and 510 MB at 8x.

The game's cursor is the pointer in the 16:9 render area. A move by Lua (CursorSetPos) makes the runner warp the OS
pointer there while the window has focus and the F1 panel is closed, as the exe's SetCursorPos does; without a warp a
hidden cursor keeps its offset from the pointer and a visible one goes under it. A screen that shows the platform's
pointer, such as the pause menu, puts the game's cursor under that pointer whatever the warps and the game's hidden flag
(`cursorUnderPointer`). A hidden cursor keeps its place when the pointer comes back into the render area only while the
game re-centres it every frame (`keepsCursorOnReentry`). A cursor that the game hides and leaves alone, as in S1's
cutscenes, goes under the pointer, as the exe's GetCursorPos reads it. The Linux runner's warps work under X11 and do
nothing under Wayland, which lets no client move the pointer. The window has focus while the app is
resumed and its window is the key window (`WindowFocus`): on macOS a panel of another process (Spotlight, a screenshot's
overlay) takes the key window while the app stays active and the runner reports it on `mcsm/window`. The cursor follows
the pointer's travel since the game's last read in whole device pixels, the remainder carried, as the exe's GetCursorPos
after its re-centring ([quirk](../quirks/Q-input-s2-reticle-pointer-speed.md)). The macOS runner answers each warp with
the time that it jumped and the place that it left, which places an event stamped before the warp (`PointerTravel`); on
Windows and Linux events count from the warp's target. Windows and X11 answer a warp with a pointer move to its target,
and the game receives no mouse move for that answer (`WarpEcho`), as macOS sends none. Such a move switched S2's
Input.lua to cursor mode each time the right stick moved the build cursor in Ep201's build mode, which hid the pad's
legend once the stick stopped.

Mouse-look on macOS (S2's free walk, stations and peeks, where ReticleController hides the cursor and re-centres it
every frame) warps nothing. The runner holds the pointer where the game set it
(`CGAssociateMouseAndMouseCursorPosition(0)`, the OS cursor hidden) and sums the mouse events' `deltaX` and `deltaY`
(`McsmMouseLook` in `MainFlutterWindow.swift`) and `MouseLook` (`prismarine_loop`) makes them the game's cursor: the
place that the game set plus the travel in whole device pixels, stopping at the render area's edge. The cursor's move
events are posted as usual and routes record what the game read. The hold lets go when the cursor shows, a frame passes
without a re-centre, the game pauses, a debug panel opens, focus is lost or the window resigns key. Unattended runs keep
the warps. Warping every frame instead fights the hand and at 100 to 120 frames a second the reads overshoot and swing
back ([spec](../superpowers/specs/2026-11-20-mouse-look-capture-design.md)).

Mouse-look on Linux under Wayland takes the same hold and the same cursor arithmetic. The runner answers `wayland` on
`mcsm/cursor` with the addresses of GDK's `wl_display` and of the toplevel's `wl_surface`, asked at the start of play
and at each change of the window's size. `WaylandMouseLookHost` (`prismarine_loop`) locks the pointer on that surface
with `zwp_pointer_constraints_v1` and sums the motion of `zwp_relative_pointer_v1`, both through libwayland-client on
an event queue of its own that the UI isolate dispatches at each read. The compositor activates the lock while the
pointer is over the window and the window has the keyboard focus. The pointer stays where it was and shows again there
when the hold lets go. The hold lets go in the same cases as on macOS, among them the pause menu, a choice that shows
the cursor and the focus moving to another window. GNOME Shell's overview takes the keyboard focus but leaves the
window active: the player keeps its hold while Mutter suspends the lock as long as the overview shows and activates
it again when it closes. The game's warps re-centre the pointer every frame on Windows and under X11 or Xwayland,
where the runner answers null. Unattended runs keep the warps on every platform.

### Pads

`prismarine_pad` runs SDL3's gamepad subsystem on its own thread, SDL built from source with CMake and a C compiler on
every OS and returns the pad in use each frame. Every pad counts as an Xbox pad by button position; only the glyphs take
the pad's maker. The game's pad poll, dead zones and pad mode are the exe's and S1's Lua
([input](../formats/telltale/engine-api/input.md) "Game pads"). On Windows in session 0, a run over ssh, SDL sees no pad
and pads on Windows need a run on the desktop.

## How to check it

- `flutter test` in the app, in `packages/mcsm_ui` and in `mods/ui/packages/mcsm_ui_mod_screens` and the integration
  test `integration_test/realtime_isolate_test.dart` on a desktop target. The menus' tests include `settings_test.dart`,
  `pointer_scroll_test.dart`, `row_actions_test.dart`, `settings_changes_test.dart` and `credits_roll_test.dart`
  (mcsm_ui), `prompt_art_test.dart` (the mod's screens), `ui_pause_data_test.dart` (the mod), the app's `audio_output_test.dart`, `bindings_test.dart`,
  `credits_data_test.dart`, `game_menu_data_test.dart`, `menu_delete_data_test.dart`, `save_delete_data_test.dart` and
  `debug/frame_recorder_test.dart`, `mods/` (the Mods page and the programs of mods, which write their frames into the
  folder of `MCSM_MODS_SHOTS`) and mcsm_audio_out's `player_volume_test.dart` and `menu_music_test.dart`.
- The D1 reference and the capture sets ([testing](testing.md)). Real-time checks with recorded frames run one player at
  a time on the Mac.
- An unattended real run of the main menu: `--background=on --menu-press=…` with `--window`, `--shot-scale=display` and
  `--audio=mute`, over a data folder of links with its own `launcher.json` for other settings. An episode in play is
  driven by an input script, `MCSM_UI_KEYS` and `MCSM_PLAY_PRESS` and shot with `--shot-at` or `--record-frames`. Look
  at every picture at full size.
- `mods/ui/packages/mcsm_ui_mod/tool/ui_trace.dart` and `ui_scenes.dart` trace the UI model headless along a route and
  `play_trace_render_test.dart` renders the traces.
- `corpus.dart replay` gives the same fingerprint with the UI mod as without it on the menus' routes, Ep101 A, Ep102 B
  and Ep202's routes ([runtime](runtime.md) "The UI mod and PrismUI").
- Two real-time recordings of one route differ by a picture frame, as each run's GPU lag differs; frame-by-frame checks
  use captures.
- `cargo test` in `prismarine_pad/native` starts the real SDL with virtual pads and `cargo run --release --example
  pad_probe` prints what a real pad gives. prismarine's `device_probe` opens audio devices silently in each layout.
- `switches.py <trace>` and `holdsplit.py <run dir>` in `apps/mcsm_player/tool/` time cuts and switches
  ([perf](perf.md)).

### Evidence

Each folder is under `$MCSM_DATA/evidence/`.

- `audiodev/`: the audio output's rows; the device choice on the Mac and the Windows PC with `device_probe`, on a 44.1
  kHz, a 6-, an 8-, a 16-channel and a mono device.
- `padchoice/`, `qtepads/`: the console layout's choices and the prompts by pad style and bindings in captures beside
  the shipped scene (Ep101 A at 135, 536.5 to 556 and 1018 s, the treasure room at 34.3 s, Ep202 at 192.1 to 452 s). The
  struggle meter's pixels are within a pixel of the shipped frame's at 540 and 553 s.
- `dev-pause/`, `menu-hints/`, `menu-shades/`: the Developer entry and page, the hint line and the shades.
- `f7ui/`: the F7 review's saved frames with `--review-at=<t>:save` at subtitles, the first choice and the pause menu of
  Ep101 and Ep201 on the Mac (`bin/reviews.sh`, `review/`, `sbs/final_six.png`) and at Ep101's choice and Ep201's
  subtitles on the workstation's RTX (`rtx/`). `sbs/<case>_main_fix.png` holds main's frame beside the fix's: main's
  frames have no UI and stop once the pause menu holds the picture. `stats.txt` holds the timing pairs.
- `pausepointer/`: the pause menu's pointer over Ep101's opening cutscene on the Mac with `MCSM_PLAY_PRESS` (`run.sh`,
  `route.py`): before the fix the game's cursor stayed at (0, 0) under every move and the click picked nothing, after it
  the hover selects Settings and then Main Menu and the clicks pick Main Menu and its popup's OK.
- `enterhint/`: the hint line of the pause menu in play on the Mac with `MCSM_PLAY_PRESS` (`run.sh`). S1's pause menu
  shows the left click for Select and Escape for Back with the keys and A and B with a pad, S1's settings page in play
  the left click, Escape and Q and E. S2's pause menu shows Enter and Escape with the keys and A and B with a pad. The
  `crop-*-x3.png` files zoom the hint lines.
- `escback/`: Escape in the pause menu of Ep101 and Ep201 on the Mac with `MCSM_PLAY_PRESS` (`run.sh`), before and
  after the change. Before, Escape on Settings and on the Main Menu popup closed S1's whole pause menu and Escape on
  Settings closed S2's, while S2's popup ignored it. After, Escape goes from Gameplay to Settings, to the pause list and
  closes the menu in S1, from Settings to the pause list in S2, and closes only the Main Menu popup in both. The pad's
  hint line on S1's Settings shows B for Back.
- `docs/ui-wording.md` and `docs/ui-wording/`: the player's own texts in plain words for a player, before and after,
  with widget renders at 1280 by 720 and 1920 by 1080 of the menus, Settings, the launcher, the F1 panel and the Debug tab.
- `owner-qte-notes-2026-12-01/`, `owner-menu-notes-2026-12-01/`, `ui-notes/`, `ui-notes2/`: the in-play and menu notes
  of 2026-12-01, among them the episode page at 16:9, 16:10, 4:3, 1:1 and 21:9, S1's held crafting item against the exe
  and S2's QTE arrow, Q prompt, inventory and crafting along Ep202 at 182 to 277 s.
- `jesse/`, `female/frames.zip`: the Jesse choice and a new game of every episode's female overlay beside the male one
  at 60, 120 and 180 s.
- `delete/`, `saves/`: deletions and save previews on copies of the owner's stores. A preview came 1.0 s after Ep101's
  checkpoint with each sample at most 0.26 ms on the UI thread.
- `art/v3/`: S1's episode art at 1920 and 2560 by 1048.
- `s1art-040/`: S1's episode art at 3840 by 2160 beside the art at 1920 by 1080, crops of faces and block edges at the
  owner's zoom, and the episode select and its page in a real player.
- `owner-menu-2026-11-30/`, `owner-menu-notes-2026-11-30/`, `menu/`, `mux2/` to `mux6/`, `strip/`: the main menu's notes
  of 2026-11-30 and their fixes, the remapping, the pointer, the credits, Your Choices against the owner's stores, the
  margins and the volumes. A D1 capture with Volume Master 0.5 set by the menu's slider is exactly half of D1's audio.
- `menu2/`: the menus over a long session. Twelve rounds over every page grew nothing and RSS stayed within about 70 MB
  in 12 minutes.
- `gameui/`, `ui3/`, `u6a/` to `u6f/`: the screens of play beside the shipped UI's frames, S1's on the corpus routes and
  S2's on the owner's routes, the menus inside an episode, the reticle, the panic meter and the HUD's fade. The corpus
  routes replay at about four times real time and the two frames of a side-by-side are a frame or two apart.
- `inplay/`, `inplay2/`, `inplay3/`, `inplay-tabs/`: the in-play notes of 2026-11-30, the notification strip, the
  reticle verbs and their fade beside the shipped and the renderer's frames and the in-play tab switches.
- `winrun2/`: Windows paths and routes of another computer, on the owner's Windows desktop.
- `pads/`, `pads2/`: the pads' glyphs and Button Prompts' Auto with fake pads.
- `playrows/`: the Controls page in play with the player's Mouse Sensitivity row. `s1-controls-before-after.png` and
  `s2-controls-before-after.png` show the game's diagram over the row and its panel before and scaled under the row
  after, `s1-controls-sizes.png` and `s2-controls-sizes.png` the page at 100 % and 125 % in small and large windows,
  `ws2/` the real-input runs' frames and routes and `ws/scripts/` the workstation's scripts (`play.sh`, `drive.py`).
- `pointerlock/`: mouse look on the Linux workstation in a headless GNOME Shell 50 on the RTX 4060 Ti, with the input
  of Mutter's remote desktop (`scripts/`: `look.sh` runs a player in the Shell, `drive.py` sends the input, `wl.py`,
  `reads.py` and `summary.py` read the Wayland messages, the route and the trace). `s2-turn-before-after.png` shows
  Ep201's free walk in Beacon Town under the same relative motion with the build before the fix and with the fix,
  `s2-full-sheet1.png`, `s2-full-sheet2.png`, `s2-win-sheet.png` and `s1-full-sheet.png` the turns, the pause menu,
  the resume and the focus in Beacon Town and in Ep101's treehouse. `runs/<run>-summary.txt` lists each run's lock,
  focus and relative motion in the Wayland messages and the game's reads per turn.
- `mousesens/`: Settings, Controls with Mouse Sensitivity at 100 % and 200 % and the Audio tab's sliders beside it, in
  both looks at 1920 by 1080 (`shots/`, `mouse_sensitivity_data_test.dart`) and unattended Ep201 runs on the Mac at
  50 %, 100 % and 200 % (`ep201.tar.gz` with its scripts, `reticle_50_100_200.png`, `reticle_later.png`). A move of 200
  reference pixels in the free walk at 433 s puts S2's reticle 0.052, 0.104 and 0.208 of the screen's width right of
  the centre, where it stays while the view holds still.

### Not checked

- The six screens that `Player.Replace` got on 2026-12-31, in the built app on the Mac with test mods: prompts of both
  seasons with a real struggle of Ep202 and its meter, both inventories, a filled recipe and presses at the table of
  Ep107, the pages of Ep202's, popups with a press and both death screens, a verb of Ep201. The frames of three failures
  were recorded one by one: ours is there in the frame after the failure. Not checked: a verb of Season One in the app, a
  pad's buttons in the prompts, Windows and Linux.
- Mods that players add, checked in the released Linux build with a real mouse and keys at 1920 by 1080
  (`$MCSM_DATA/evidence/mods-app/`): a zip and a folder through the system's dialogs, a refused zip with its Lua error,
  the switch by a click on the box, the order, Remove, Open Folder, Get Help, the progress of a texture pack, an option
  changed in play that the mod's screen then follows, Reload Mods after a change of the mod's files, a mod with broken
  Lua, one that never ends and the question after a session that ended early. `test/app/mods/` checks the pages over the
  converted game (`mods-page/`). A recording of Ep201 with the example mod replays to the same frames twice, and its
  snapshots at 60 and 110 s play on the same for 600 frames. Without any mod the game's scripts take 0.05 ms at the
  median and 0.10 ms at the 90th percentile, as before the mods. The draft of 0.6.0 on the Windows tablet (`mods-win/`)
  checks and refuses a zip through `mcsm mods check`, shows the Mods page and plays Ep204 with a pack of 400 textures
  and the example mod, unattended. Not checked: the system's dialogs and Open Folder on Windows and macOS, a pad on this
  tab, Copy Error's clipboard, a newer version over an installed mod and the frame times with a mod's screen open.
- The player scripts, checked in the Linux build with real keys and a real mouse at 1920 by 1080
  (`$MCSM_DATA/evidence/player-scripts/`): the keys, the speed, the stopped clock and the run ahead, the row and the page
  in the main menu, a click on a choice that a mod draws, a start at a point from the main menu and of Ep202 in play
  after the popup, a moved camera, eased cuts, colours, a fade and options. The save files of the other playthrough keep
  their bytes. Three recordings of Ep201 with scripts (44, 103 and 168 s) replay to the same events without the mods.
  Not checked: a pad, the events `saved` and `episodeEnd`, a replaced health bar, clicks in the world with a moved
  camera, every eased cut of an episode by eye, the colours with the HDR output, the frame times at 4K with the example
  on, Season One, Windows and macOS.
- The flowchart and the dialog log (`mods/flowchart`, `mods/dialog_log`, `$MCSM_DATA/evidence/story-mods/`), checked in
  the Linux build with real keys at 1920 by 1080 over saves of both seasons: the overview, the chart, the zoom, Play From
  Here from a save (a copy in its own slot, the original's files unchanged) and from the place of a chapter, the log at its
  key and Continue after Lectern ended, and both screens with an Xbox pad from the pause menu. A recording of the whole
  Ep201 with a live store keeps 31 saves in 4 MB and one of Ep102 nine. Copies made at eight of them play on in their
  scenes. Not checked: Your Choices' notes of Ep104, Ep106 and Ep107 on its page, Windows and macOS. No log has ten
  choices and eleven ways of Season Two, whose order comes from the scenes
  (`packages/mcsm_game/test/fixtures/story_chapters.json` lists the choices left out).
- The F7 review with the UI (`$MCSM_DATA/evidence/f7ui/`): checked with `--review-at=<t>:save` on the Mac in both
  seasons and on Linux at the RTX, the saved frames looked at whole. Not checked: the scrub and the marks by hand in a
  live review, a review opened while the developer page is open, Windows and the glitch catcher with the UI in its
  frames.
- Mouse Sensitivity (`$MCSM_DATA/evidence/mousesens/`): checked in unit tests of the held pointer's cursor and the warps'
  travel, in the Controls tab of both looks and in unattended Ep201 runs on the Mac, which take the warps. Not checked:
  a real mouse on the Mac's held pointer, Windows, Linux at other settings than 100 %, S1's free walk and a camera
  that pans while the reticle is in the screen's gutter.
- The pause menu in play and Settings' Restore, Apply and Reset to Defaults (`$MCSM_DATA/evidence/pausemenu/`): the
  data test in both seasons (open, a pref, Resume Game during S1's show chore, Main Menu, Exit Game, Escape by the
  game's path) and unattended runs on the Mac with `MCSM_PLAY_PRESS` in Ep101 and Ep201 at 1920 by 1080: the list,
  Settings by Enter, a tab by a click, the pointer over Music Volume (the row the owner could not hover), a change by
  the keys, Back with the Apply Changes popup and Apply, Restore by a click, the Main Menu popup and its cancel, and
  Resume Game. Not checked: a pad (shared with the developer page's pad routing, not driven here), Windows and Linux,
  other window sizes and the main menu's Settings in a real run.
- The main menu before the first episode (`$MCSM_DATA/evidence/menufirst/`, `menu_files_data_test.dart`): checked on the
  Mac from an empty data folder with both installs, in S2's look and S1's, the main page, the episode select and
  Settings at 1920 by 1016, with a stand-in for `mcsm game update` that prints the first lines of a first conversion,
  and the menu's texts, prefs and kit textures equal to the live seasons'. Not checked: a real conversion's first
  episode arriving while the menu shows (the kit's and the texts' reload and the backdrop that opens, covered by unit
  tests only), Settings, Controls' diagram before the first episode (the menu's files hold no `ui_diagram`), a store
  that both seasons share before either season is converted, the first focus of S1's main page in an unattended run
  (the first picture shows no focused row, the later ones do), Windows and Linux.
- The hint line of the menus in play (`$MCSM_DATA/evidence/enterhint/`): checked on the Mac in S1's pause menu and
  settings page and S2's pause menu, a pad's glyphs by `device:pad` only. Not checked: a real pad, S2's settings pages,
  the pages of S1's settings with toggles and sliders, the player's own bindings in the hint line and a snapshot or
  save of a build before the inputs binding.
- Escape going back a page (`$MCSM_DATA/evidence/escback/`, `ui_menu_escape_data_test.dart`): checked on the Mac with
  the keys in S1's Settings, Gameplay and Main Menu popup and S2's Settings and Main Menu popup. Not checked: S2's
  settings pages below Settings, the Exit Game popup, the popup of unsaved settings, a real pad's B and Start, and
  Escape pressed while a page changes, which the module ignores.
- The game's cursor under the platform's pointer (`$MCSM_DATA/evidence/pausepointer/`): checked on the Mac with
  unattended runs that play as a focused window. On the Linux workstation under Wayland a click on S2's Resume Game in
  a pause menu opened from mouse-look resumed the game (`$MCSM_DATA/evidence/pointerlock/`). Not checked: a real mouse
  on Linux, a fractional display scale there and Windows.
- The pause menu's settings in play (`$MCSM_DATA/evidence/pausesettings/`): checked on the Mac with `MCSM_PLAY_PRESS`
  at 1920 by 1048 and 1512 by 982 points at a pixel ratio of 2, and with the player's own pixel maths forced to 1.25,
  in S1's and S2's Audio pages, Gameplay, Graphics, Advanced Display and Crowd Play. The sliders show the prefs in both
  seasons and the keys and a click change the saved pref. Not checked: the selection that the owner saw away from the
  row under the pointer at a display scale of 1.25 on Linux and Windows, which the Mac runs do not show, the sound of
  a moved slider, a drag of S1's handle and the close on Windows and Linux.
- The episode select's card clicks: the first click on a card selects it on the Mac, with every episode converted and
  with only Ep101 and Ep201. `menu_conversion_data_test` clicks Ep101's card, then Ep102's while the tool converts it,
  and presses Right from Ep101's button, and Ep102's card takes the selection at once. Not checked: the owner's case
  on Windows in a real player.
- Mouse-look on Linux under Wayland (`$MCSM_DATA/evidence/pointerlock/`, `mouse_look_wayland_test.dart` and
  `wayland_lock_wire_test.dart` of `prismarine_loop`): checked on the workstation in a headless GNOME Shell 50 with
  the input of Mutter's remote desktop, in Ep201's free walk in Beacon Town in Fullscreen and in a 1280 by 720 window
  and in Ep101's treehouse in Fullscreen. Every turn of relative motion reached the game whole, 6,000 px in one run
  against the screen's 1,920, while the pointer stayed where the lock took it. The lock let go on the pause menu and on
  the focus moving to another window. In the pause menu the pointer moved and clicked Resume Game. The hold took the
  lock again on the resume and on the focus coming back. The build before the fix read the first turn up to the screen's edge and
  nothing after it. On X11, in a rootful Xwayland of the same Shell, the runner answered null and the build with the
  fix took the same warps and reads as the build before it, each turn of 1,200 px reaching the game as 280 to 500 px
  of a 1280 by 720 window in both. Not checked: a real mouse on real hardware, an X11 session without Xwayland, the
  loss of the turns under Xwayland's warps, KDE's KWin and the wlroots compositors such as Sway and Hyprland, the
  Vulkan swapchain's Wayland subsurface (the headless Shell presents through the copy path), a fractional display
  scale, Borderless, the resume in a window, Alt+Tab and a mouse unplugged while held. On macOS the hold is checked by
  the owner's runs in Windowed only and on Windows the warps are not checked with a mouse in any mode.
- The main menu while a conversion runs (`$MCSM_DATA/evidence/menu-converting/`): `menu_converting_data_test` loads the
  kit from clones of S1's season and Ep101 with no pointer to the UI mod and draws the brightness calibration with S1's
  title, the main page, Settings and Settings, Game with a conversion that runs and one that paused, at 1920 by 1080 in
  the test's engine, and a test of `mcsm game update` finds the pointers in place at the first slice. Not checked: a
  real player over a game folder while the tool converts S2, the live backdrop behind those pages, the calibration's
  logo through the brightness curve, and play of an episode that an older tool made before it wrote the pointers, which
  runs without the UI mod until a Continue writes them.
- The Game Setup's pages and conversion (`$MCSM_DATA/evidence/setup2/`), checked in tests of each tab per state,
  widget renders at 1280 by 720 and 1920 by 1048, shots beside the mockups, tests of the conversion with a fake tool in
  each way it stops and unattended first starts on the Mac: the search, the look from S2's install, the four tabs and
  a conversion of Ep101 that stopped with its words when the tool found no impellerc. Not checked: the folder picker
  by hand, a pad and the mouse on the setup's pages, the setup on Windows and Linux (the free space through
  `GetDiskFreeSpaceEx` on Windows), a real computer with several installs of one season, the first start's sounds by
  ear and the impellerc that a Stop leaves running until its program is done.
- The popup of a ready first episode, the main page's panel of a conversion, its popup and the episode select's cards in
  work (`$MCSM_DATA/evidence/playsoon/`): `menu_conversion_data_test` draws them in S2's and S1's looks at 1920 by 1080
  and 1280 by 720 over the fixtures of real tool lines, presses F and clicks the panel to open the Conversion tab,
  checks the order of the cards and that the popup comes once. `conversion_status_test` checks the panel's lines and the
  popups' texts. D1 of a release build of this work is identical to its reference. The popup's window puts the edges
  between its nine-slice pieces on whole device pixels (`UiSlice.whole`), which removes a dark line across our kit's
  light window. The same rule for every slice moved D1's 21 s frame by 0.2 % of its pixels on the notification's edges.
  The other slices keep their places. Not checked: a live first conversion in the player through the popup to the main
  menu, the menu's popup when Ep201 is made while the main page shows, a pad's Y on the panel and the S2 cards' key art
  from the setup's look on a computer whose game folder has no S2 yet.
- The Conversion tab's states during a first conversion and a run of several overlays at once, checked in tests that
  replay real lines of the tool and in widget renders at full size (`$MCSM_DATA/evidence/setup-progress/`, the 0.2.0
  screen in `before_ep101.png`). Not checked: a live conversion in the player with the new tab, the 20-second tick of
  the time spent and a Pause and Continue in the middle of a run of several overlays.
- Renders of the reworded texts that only a running player shows: the pause menu's Developer page, the notices in
  play (a scene that is not loaded, the speed tag), the loading texts of a developer run, the Paper White row off
  macOS and the binding notes for a taken key or a swapped controller button.
- The audio output by ear (a live switch of the device or layout, the upmix on real 5.1 or 7.1 speakers), a device
  unplugged and plugged in again or a change of the system default while playing and Linux.
- A physical pad on the menus, the choices and the prompts, a live change of style or device and the names and GUIDs
  that SDL gives a DualShock 4, a DualSense and a Switch Pro pad on each OS.
- The console layout with three choices, its pressed look, a switch to the mouse during a choice in a run and S2's
  console layout beside Minecraft2.exe.
- In a run and not only in a widget render: the timed prompt's flipbook, the reticle's verb buttons, the press-and-hold
  prompt, the aiming trigger, the notifications' pictures, S1's dialog box and the game's Main Menu popup.
- The Shift prompt with a remapped Run key, labels longer than five letters and S1's own green pictures beside the
  shipped frames.
- The Skip tab's game points (`$MCSM_DATA/evidence/devjump/`): checked in a widget test of the tab's order and in
  unattended Ep201 runs on the Mac, where Start on Beacon Town - Freewalk started the episode again in BeaconTown's
  free walk. Not checked: S1's episodes, a game point started in a run of the main menu, a pad and Windows and Linux.
- The save slot after a jump: checked headless on copies of a store with a recorded run of Ep101 (the replay that goes
  on, the branch before and after the choice of a companion, each with the boot of Ep102 from it) and in unit tests. Not
  checked: the jumps in a running player with the popup at the end of the episode, and the Test Run rows of the menu.
- The developer page's tabs and actions in a running player, the page and the entry by the mouse and a pad, a rebound
  debug key in play, F1, F3 and F7 with the developer option off and on, S1's pause menu with the entry and Keep Action
  Selection read by an episode that the menu started.
- The shipped debug menu kept closed without the developer option: checked in `ui_debug_menu_data_test.dart` on the
  sessions of Ep101 and Ep201 with the UI mod. Not checked: a running player, a real pad's Back, the option turned on
  and off from the pause menu in play (the sim's `debugMenu` flag), a route replayed with the option off (the route
  does not record it) and Windows and Linux.
- A menu-started session without its record for diagnosis, beyond the tests and the measured pair: F5, F6, F7 and F12
  after the developer option is turned on in play, the frame graph and the tracer from that moment, a restart from the
  developer page into a session with the record, Windows and Linux.
- The route written as it is recorded, beyond the tests and the measured pairs: F5, F12 and a restart with this run's
  route in a running player that read the file back, a route whose duster results repeat recorded in play and replayed
  with `--route`, issue replay and a snapshot shadow fed from such a route, Windows.
- S1's timed prompt at a moment of the game itself (Ep102's Ellie's interior and Soren's courtyard enable them) and
  beside the exe. No S2 data enables timed prompts.
- S1's empty inventory cells, which the exe draws from `ui_inventory_background`; the regained half heart at the quarter
  scale that the lose chore leaves; Escape during the pause menu's fade; the lone "Paused" header for one frame after
  S2's Main Menu OK.
- The Jesse dropdown by the pad and the mouse, a Jesse carried from S1 into S2, Continue and the next episode of a
  female playthrough, the female overlays beside the exes' and the subtitle "Am I being aweso" of Ep201's female run on
  Linux at 90 s, where the Mac's male run showed the whole line.
- HDR on the workstation's HDR TV and the player on Windows without an HDR display (the engine's fallback to SDR was
  shown with gpu_smoke only). HDR was checked by eye on the Mac's EDR display and under a headless GNOME Shell on the
  RTX.
- The menus by a real mouse, trackpad and wheel by hand, their sounds and music and the volume by ear and windows other
  than 1920 by 1048 and DPR 1 on a real display.
- S1's notification sound by ear. It plays from 19.13 s in D1; the first play of a sound in real time decodes it then
  and may start a few milliseconds late.
- The owner's frames of 2026-11-30 of the subtitle's box (10.png) and the pause menu's cursor (11.png) against the fixes
  since.
- A click through the pointer map in real time and the pause menu's pointer by a hand (a route's cursor only,
  `r101hover`).
- Not seen in a real-time run: the dialog boxes, a pad's selection in the pause menu, the subtitle's typing, press and
  hold, the panic meter, S1's station and crafting, air bubbles, Harper's VR, the frying pan card, next time on, the
  recap, S1's notification flying in and the paused text's darkening. Peek was seen in S1's Ep107 only.
- An S2 fade beside the exe's frames, captures with `--sim=isolate` or on a frame that RenderDelay holds.
- The credits roll's speed beside the game's credits, Your Choices for a slot with several playthroughs, S1's record
  against a playthrough with known choices and the choices recap's stats (no store here holds `choice.prop`).
- The game's own Options volume slider in a running episode and the menu music's ending beside the exe's start of an
  episode.
- The volumes of the menu and the setup by ear in a real player: the setup's music at the saved Music Volume, its
  sliders, S2's key art music and S1's backdrop music with a slider of Settings, Audio, the switch of the menu's look
  and the first menu after the setup with a value set there. The tests cover each path without an output.
- Save previews: the menu's frame times while one renders, a render under memory pressure, a save in the treasure room
  or the treehouse, Windows and Linux and a bundle that an older player saved again.
- A remapped input reaching the game in a running episode.
- The Resolution box by a click and the window's response, the in-play tab switches by the mouse and a pad and a switch
  whose way back opens the game's confirm popup.
- S1's tab switches, S2's Graphics, Crowd Play and About pages in play, S1's splash and rewind popups, S2's brightness
  popup, a pad's legend, the menus' fades in motion and S1's slider bars by the pointer (S1's bar is its whole row).
- The player on Windows; the paths were checked in tests only.
- A playthrough from S1's last episode into S2's first in the player (the import is checked in
  `season_import_data_test.dart`), Continue in slot 2 and the loading screen beside an exe frame.
- The reticle at Ep204's station at 1148.8 s in a capture, the speech bubble at rest (Ep205 at 373.44 s), the pill
  length of S2's verbs, S1's verbs beside S1's shipped frames and the materials' runtime Diffuse Color on S2's other UI
  meshes outside D1.
- Ep204's inventory, free build and crafting and Ep202's at 262.3 s in a run or a capture (headless traces only).
- The crafting screens' pictures against the exes: S1's cursor in the owner's Ep101 run at 1044.5 and 1051.7 s
  (`$MCSM_DATA/evidence/crafting-040/`), both recipe pages and S1's confirm prompt from the bindings in headless
  sessions only, drawn by `play_trace_render_test.dart`; no run opened a recipe page or showed S1's confirm prompt.
- A picked choice's place in a route whose start falls between a set's show and its pick: the set is the screens'
  memory, which such a replay starts without.
- A snapshot restored mid-show of a notification, an S1 cell's selected frame by the mouse and a count above one on an
  S1 cell.
- S2's screens with meshes of S2's own vertex streams other than the inventory and the verbs, in real time.
- `lightenAlpha` on S2's other screens beside the renderer's frames, a text's shadow at partial alpha and S1's texts
  that a chore fades by Render Constant Alpha (D1 is the one S1 check).
- A panic meter that a run of the game reaches by itself: no route at hand shows one.

## Open items

- S1's weapon HUD in Ep102's ghast fight (`$MCSM_DATA/evidence/owner-dumps-1213/dump-6/`): the HUD's second icon drew
  the bow whatever `CombatPlayer.lua` set, because the key `ui_combat_weaponIcon2 - Texture` that `ui_combat.scene` gives
  beat the Lua's `ShaderOverrideAllTextures`. The binding now draws whichever of the two was set last
  (`ui_agent_binding.dart` `_readTextures`). A replay of the owner's route (`route_check`, matching the dump's state at
  198.95 s) shows the game right throughout: the stone sword and the fishing pole, each Y press swapped once, the sword
  shown again at 189.06 s. Checked by the UI mod's tests (the crafting cursor's material key still wins when Lua sets it
  at run time). Not checked: a test of the new rule itself, other S1 agents whose scene key Lua overrides, the sword's
  place on screen at 196.3 s, a running Lectern and the exe's HUD.
- S1's verbs' face buttons and the PlayStation prompts (`$MCSM_DATA/evidence/padverbs/`): the verbs draw their
  buttons, and the play screens read the UI mod's PNG glyphs and stones again, which the KTX2-only readers had dropped
  (every flat prompt kept the Xbox letter and the 3D prompts lost their symbol's stone). Checked by
  `reticle_pad_test.dart` (the PlayStation triangle's colour on a verb; it needs S2's overlay through `MCSM_DATA` and
  skips without one) and by renders of the owner's Treehouse dumps: the verbs with A, X and Y as Xbox and as
  PlayStation symbols, the struggle's cross in its blue stone. The button is S2's mesh at S2's size, 0.32 units
  beside the icon's 0.72. Not checked: a running Lectern with a pad, the exe's pad reticle, and the QTE of the second
  dump at its own moment (its prompt had gone when the dump was taken; an S1 right prompt draws the PlayStation
  circle in a render).
- The new playthrough after a playthrough's saves were deleted (`$MCSM_DATA/evidence/jesse3/`): on the owner's Windows
  store of 0.4.7, Female 3 picked after the only save of Playthrough 1 was deleted started that slot with its Male 1 and
  the male layer. The last save's deletion now deletes the playthrough, and a slot left with a Jesse and no saves some
  other way is listed as a playthrough. Checked by the menu's tests (`menu_last_save_data_test.dart` on a copy of the
  Mac's S1 store: saves with others left keep the Jesse, the last one frees the slot and New Game starts it with `jesse`
  3 and `ep101_female`; `jesse_choice_data_test.dart` on a slot with a Jesse and no saves) and by a boot of
  `ep101_female` with choice 3 (Player Choice 3, `skM1_jesseB`, `logic_genderSFX` 0). A slot's Player Choice that is
  none of its season's looks, such as 7 in the Mac's S1 store, is no Jesse of that season in the menu; it threw in
  More Options before. Not checked: any of it in a running Lectern on Windows or the Mac, and S2's last save.
- The tool's process tree on Windows (`$MCSM_DATA/evidence/win-030/`): on the Windows PC an update whose top process
  was ended alone left none of its runs behind, in a run with a child run and in one stopped during a fold, and the
  unit tests end a child's `ping` with its job. Without a job a `ping` outlived its ended parent there. Not checked:
  Pause and Stop in Lectern itself, Lectern quitting or crashing during S2's `impellerc` compiles, and Windows on ARM.
- S1's episode art at 3840 by 2160 (`$MCSM_DATA/evidence/s1art-040/`): checked beside the art at 1920 by 1080 on a face
  and a block edge of each episode, and in the player on the Mac at 3840 by 2096 in the episode select and More Options.
  Crops of the eyebrows, eyes, mouths and dark block edges show no light halo along dark edges and no fringe along the
  line. The frozen moment of each episode holds slightly other poses and faces than the earlier art, such as Jesse's
  mouth in Ep106. Two renders of today's player at the same route times give the same moment. The earlier art came from
  the player of 2026-12-01 over slices that the game folder no longer holds. The menu's footprint with the backdrop off
  was 1594 MB against 1441 MB with the earlier art, one run each. Not checked: Windows and Linux, a display scale of 1.25
  or 1.5, and a view over 3840 by 2160.
- S1's episode art is 3840 by 2160 and its cards 640 by 360, which a view over 3840 by 2160 pixels draws enlarged. S2's
  display art is the exe's own at its own size and draws enlarged over the whole view.
- The menu's files of both installs (about 0.6 GB in the data folder while neither season is in the game folder) are
  not counted in the setup's Space Needed, and the Main Menu row of the Conversion tab gives no count while they are
  made.
- Textures as KTX2 alone ([design](../superpowers/specs/2026-12-08-ktx2-only-design.md) "Results",
  `$MCSM_DATA/evidence/ktx2only/`): checked on a migrated clone of the Mac's live folder with D1, the main menu's pages
  in both looks at 3840 by 2096 and 60 s of fresh Ep102 and Ep202 slices. Not checked: the menus and the in-play screens
  on Windows and Linux, the migration run from the player's Update Game Folder, the setup's look made again from an
  install in a running Lectern after an older player's look. The
  setup's byte estimates (`setup_estimate.dart`) come from conversions with the PNGs and count about a sixth too much
  until a first conversion of this tool measures them again.
- The Import Episodes row (`$MCSM_DATA/evidence/importrow/`): unit tests of its plan, lines, stop, space check and
  guard with a fake tool, pictures of the real Game tab idle, working and done in both looks at 1920 by 1080 and 1280
  by 720, and real imports on the Mac through the setup's controller and the built tool into scratch folders of S1
  clones. Not checked: the row in a running Lectern with the system's folder picker, a whole S2 episode with Metal
  libraries to compile, a source whose season differs from this one, Windows and Linux, and a player that quits
  during an import.
- The Linux audio output (`$MCSM_DATA/evidence/linuxaudio/`) is checked on the workstation's PipeWire in a headless
  session: the main menu's music on a null sink, recorded from its monitor, a switch to a second sink in Settings, Audio
  and a saved ALSA id that shows as System Default. A run of a release build over a data folder like a player's whose
  conversion did not finish (`$MCSM_DATA/evidence/musiconce/`) counted the player's streams in `pw-dump` each second:
  one stream through the first start's setup, its Play, the main menu, Settings, Display and the brightness screen,
  two in S1's look (the menu's UI sounds and the backdrop's session with the music) and one again back in S2's look.
  The recording of the sink's monitor holds the music without a gap or a second copy from the setup into the menu.
  The device choice (`$MCSM_DATA/evidence/audiodevice/`) is checked with release builds on two null sinks of the
  workstation: the saved sink from the first stream, each switch in Settings, Audio within a second, System Default on
  the default sink and on a default changed in PipeWire, a removed sink to the default and back when it returns and a
  sink name that a sink left from an earlier run shares. Not checked: by ear, an episode, a Play from the setup of S1's
  look, PulseAudio itself and a move of the stream in a mixer such as GNOME's sound settings. The output device list
  cuts long sink descriptions, such as "Starship/Matisse HD Audio Con…".
- `pruneSetupSounds` has no caller: the setup's sounds stay in `setup/ui/audio` of the data folder once the game folder
  holds their season.
- Window modes (`$MCSM_DATA/evidence/windowmode/`): unit and widget tests cover the saved mode at the start, each
  change, the windowed place, the OS's own fullscreen changes, the game's toggle and Alt+Enter through Flutter's key
  dispatch. On Linux under a headless GNOME Shell on the RTX each mode at the start and every switch through Settings,
  Display gave the expected window (1280 by 720 at its place, 1920 by 1048 below the top bar, 1920 by 1080), on the
  Vulkan copy compositor, which 0.2.0 also falls back to there. Under headless mutter with lavapipe the switches
  presented on the Wayland subsurface. In the Windows build VM (no GPU) each saved mode opened as expected: a framed
  1280 by 720 window, and Borderless and Fullscreen over the monitor's 1280 by 800. On the Mac Windowed and Borderless
  switched live with HDR's half-float surfaces kept in both (the window 1800 by 1131 points below the notch's row) and
  the settings drew at both sizes. Borderless to Windowed with the live backdrop, through the dropdown of a release
  build on the Mac: 0.2.2 ended with that null check in 2 runs of 2 and the fix switched in 3 of 3. Not checked: the fullscreen space of macOS, which the test runs could not reach as
  they never became the active app and their window opened on a space that was not shown (each request logged that the
  OS kept the window out of its fullscreen); Control-Command-F and the green button; Alt+Enter with real keys on Linux
  and Windows, where the injected keys reached no window; a live switch on Windows; HDR on Linux and Windows, whose test
  displays offer no HDR; X11; several monitors.
- The balance in a run of its own and its plan from the archives' indexes (pipeline's "The game tools"), checked by one
  timed first conversion on the workstation (`$MCSM_DATA/evidence/speedbalance/full/`), its folder read whole and
  compared with the tool before's balance of S1, the tool's tests and a balance of S1 made from Ep101 to Ep103 with
  both Jesses by the tool before and by this one (`$MCSM_DATA/evidence/speedbalance/subset/`). Not run: a timed conversion with the tool
  as it is now. Its records are cooked again by their times as before, its season's archive is written without
  compressing the records again and its runs close the archives of their plan (`SliceOverlays.forgetAll`), which would
  take the 26 GB that the S2 runs held from 45 to 68 minutes off the disk's peak. Also not run: a conversion in the
  player with this tool and a balance on the Mac or on an SSD.
- The balance step of the setup (`ToolProgress.balances`, `SetupController._readyToBalance`), checked by tests of the
  tool's lines, the answer on the standard input, the space check before a balance, the rows and the busy season's
  cards, by pictures of its states (`$MCSM_DATA/evidence/first-balance/setup-shots/`) and by balances of copies of the
  workstation's first conversion through the tool with `--ask-to-balance`. Not run: a conversion in the player through
  its balances, a balance that waits while an episode of its season plays, the backdrop's closing and the look loaded
  again after a balance, and the episode select's grey cards in a running menu.
- The space and time estimates (`setup_estimate.dart`, `$MCSM_DATA/evidence/speedbalance/full/`), checked by the
  replay of the workstation's first conversion of 2026-12-08 with KTX2 textures, 4 Parallel Tasks and its balances in
  runs of their own and by tests of the space rule and the check before an overlay. Not checked: the sizes and times of
  a whole conversion on the Mac, estimated from single episodes made alone before this balance; another count of
  Parallel Tasks against real times, as every measured overlay ran beside three others; the balances of the male Jesse alone with this tool, scaled from earlier ones by the
  change of the balances with both; S1's
  loose first episode, scaled from S2's; the staging of one run, scaled from Ep202 made alone; the staging of the data
  folder on another disk than a game folder chosen elsewhere, which the check does not see; the treehouse and the
  treasure room, which the time leaves out (1.8 and 5.0 minutes of a run on the workstation); renders of Game Folder's
  rows and Time Left's new texts.
- `game_menu_data_test` fails on a computer whose S2 store holds no playthrough of Ep202, as on Windows. Ep107's and
  Ep108's cards are black in that test.
- Not run: the menu's turn into the setup after Settings, Game chose a new place and its conversion started, and the
  look's change when a second season becomes playable. An unattended run cannot drive the folder picker.
- The UI layer is inside the game area's listener: a screen that takes the pointer must keep its clicks from the game.
- Releases (`$MCSM_DATA/evidence/release/`): 0.1.0's `.dmg`, tarball and AppImage were built from the gated `main`
  with the release scripts' commits and checked from copies outside the checkout: the main menu with its live
  backdrop, in pictures with the About page's 0.1.0 on Metal and by the log on Vulkan on a headless GNOME Shell, the
  setup over an empty data folder, the tool's update check natively and on macOS under Rosetta, where the player's
  x86_64 half drew the main menu on its key art after the 30 s limit. The Windows zip waits for the workstation under
  Windows (`$MCSM_DATA/release/0.1.0/windows-build.sh`). The owner checks a fresh computer per OS once the production
  work is done. Not checked: an Intel Mac (Rosetta only, as the owner decided), a Linux older than glibc 2.38, X11,
  the Gatekeeper dialog and Open Anyway on screen (an unattended run must not show it), SmartScreen on a downloaded
  zip, the setup's own start of the bundled tool and a computer without the redistributable or the SDKs. A player of a
  release logs "snapshot shadow: not built", a developer's line.
- `release.yml` has built every release since 0.2.0, last the draft of 0.6.0 on 2026-12-22 for all five targets. It has
  not run since mods are programs. The build of their shaders on the macos-26 runner, the tool for Intel Macs beside them
  and the bundles for Arm of Linux and Windows are open. The bundles for x64 of Linux and Windows were built with them in
  our container and VM. The Windows runner has no Vulkan, so the player's start there does not count. The signing step
  has not run, as the repository has no key.
- `--menu-press` stops the Linux player at its first picture with a null check in `RenderRepaintBoundary.toImage` on
  the headless GNOME Shell, with and without `--background=on`; the menu and the setup draw without it. Not traced.
- Updates (`$MCSM_DATA/evidence/updater/`): an update from 0.1.0 to 0.1.1 and a go back, both built from the branch,
  ran through the main menu on macOS and on Linux from the tarball and the AppImage (`update_check.sh`). Not checked:
  Windows (`update_check.ps1` is ready), an Intel Mac, an update with migrations (plan step U4), the file picker of
  Update from File and Release Notes' browser. `hdiutil attach` warns on macOS 27 that it is deprecated in favour of
  `diskutil image attach`.
- A widget rebuild during a RenderDelay hold repaints the held state; the exe draws nothing while holding.
- Restart-at reopens the slice (10 to 20 s) and music restarts from its event start after a skip.
- A route replayed faster than real time shows the UI's screens seconds behind the game (Ep201's settings route at 38 to
  41.5 s); captures show the game's page. Not traced.
- While a pause menu shows (Ep101 at 146 s, Ep201), each plan comes back without a picture (`BuiltPlan.plan` null) and
  the renderer keeps the last one. Not traced.
- The owner's Ep101 route replayed from 318 s stays in the pause menu at 324 to 325 s, where the replay from 145 s
  reaches the main menu at 322.7 s; a session with the UI mod refuses that run's snapshots.
- A save preview session left about 55 MB of RSS behind on Linux each; not traced.
- The live backdrop's record (S1's `adv_keyArt101`, about 33 ms a frame on the RTX under Vulkan) holds the UI isolate
  for most of each frame on the workstation; not measured on the Mac.
- After a dialog closes, the game's cursor stays in the hidden button that the pointer map gave until the pointer moves.
- The pointer map takes a game's page longer than the list's room unscrolled.
- The episode select's description draws about 15 % narrower than the exe's at 1280 by 800 and its lines wrap later.
  S1's cards have no description, as S1's texts have none.
- The slider's fill and the main menu's left gradient are stand-ins, not traced from `ui_listSlider_fill`'s chores and
  `ui_menuMain_alphaGradient`.
- Ep108's shipped debug menu button nearest the end (`LogicSet('Act', 3), AgentSetProperty(…)`) is a Lua syntax error in
  the shipped menu.
- The player's autopilot neither walks, fights nor picks an untimed choice and an episode's end from its debug menu
  stops there: Ep104 at 185 s, Ep105 at 206 s, Ep107 at 83 s, Ep108 at 62 s, Ep201 at 81 s and Ep205 at 378 s and New
  Game and Continue in Ep101 at the treehouse's first walk. Ep101, 102, 103, 106, 202, 203 and 204 go on into the next
  episode within a second of the episode probe's end time.
- The overlay model, painted over the renderer's picture, is outside the HDR output pass and the brightness does not
  apply to it during HDR output.
- Two notifications within a sound's length do not stop the first sound, as S2's emitter does.
- The prompts' look does not cover S2's in-world QTE prompts (Ep205's `getTheAdmin` and `dodgeSword`), which the
  renderer draws with Xbox pictures, the arrow keys' prompts of S2's direction QTEs, or the aiming trigger's mouse
  picture for a Select bound to a key.
- A batch of S2's own vertex streams that repeats a standard primitive draws once.
- Differences of the screens of play from the shipped frames:
  - S2's station label (Ep204 at 1150 s) draws its text about 0.85 times as large and S2's QTE arrow about 0.8 times
    (Ep202 at 182.55 s).
  - A solid mesh's faces draw in the mesh's order without a depth sort and lit materials draw unlit.
  - S1's curved QTE arrow draws in its bind pose, where the shipped one moves along its curve (Ep102 A at 160.73 s).
  - S2's subtitle box spans the revealed part of the line, the shipped one the whole line.
  - The death screen's red draws brighter than shipped (Ep202 at 192.1 s).
  - S2's subtitle line was drawn by the renderer under the screen's in the treasure room at 32.95 s although
    `ui_subtitle.scene` is replaced (`ui3/`); not checked again.
  - S2's reticle noun draws on its light backing where the shipped frame shows its faded text alone (Ep202 at 157.97 s);
    its agent keys its material's Diffuse Color to black and the blend of that colour in `material_ui_base` is not
    traced.
  - The panic meter's red tints dark parts less than shipped (45 levels of red where the exe has 99), S1's squares draw
    a brighter red and the subtitle over it draws white where the shipped frame has the speaker's colour.
  - In Ep205 at 178.0 and 288.8 s the mod's verb is still fading in where the shipped one is opaque, its icon a few
    pixels nearer the pill. The S2 cursor's picture hides one frame before the renderer's box at 177.88 s. Not traced.
  - The renderer tints Ep202's frame red at 393.6 s and the mod's frame has no tint; not traced.
  - The pill of S2's verb runs about 1.3 units past the end of S1's button and a click there misses the button.
  - S1's QTE arrow fades out by its succeed chore's constant alpha with the mod, while the renderer's shipped scene
    keeps it opaque until it hides (Ep101 at 518.0 to 518.7 s).
- Seen beside the shipped frames before the in-play menus took the menus' layout (`u6c/`, `u6f/`), not checked again:
  S2's legend button about 10 pixels narrower and 4 further right, S1's slider handle over its row's label and S1's
  Previous Menu as S2's legend button where S1 draws a list button.
