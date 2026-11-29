<p align="center"><img src="docs/logo.png" alt="mcsm" width="128"></p>

# mcsm — Minecraft: Story Mode, playable again

Minecraft: Story Mode (Telltale, 2015) was delisted. mcsm plays it again on a new engine: it converts the game files from **your own copy** into its own formats and runs the original game's scripts, dialogs and animations on top of its own renderer on Flutter GPU.

This repository holds no game content beyond its logo, a small render of one character's head. You need your own copy of the game, and everything converted from it stays on your machine.

## What works today

- **Platforms:**

  | | Plays | Checked on |
  |---|---|---|
  | macOS 12 or later, Apple Silicon or Intel | yes | played through Ep101 |
  | Linux x64 (GTK, X11) | yes | Ubuntu 24.04, software rendering (Mesa llvmpipe): captures and an Ep101 replay; not yet played by hand |
  | Windows 10/11 x64 | yes | Windows 11 VM, software rendering (WARP): captures and an Ep101 replay; not yet played by hand |
  | Linux and Windows on arm64 | builds | CI only; no arm64 machine to play on yet |

  The game computes the same on every platform: an Ep101 replay gives the same event log and the same sound, bit for bit, on all of them. Pictures differ slightly between graphics drivers (edges, rounding), not in what they show.
- **The whole game plays:** Season 1's eight episodes and the Order Hall treehouse, Season 2's five episodes and the treasure room, each from a new game to its end, each compared with the original game scene by scene.
- **Game version:** the GOG releases of Season 1 (`GameApp.exe`, build "101 2015-RC 2016.05.17") and Season 2 (`Minecraft2.exe`). Other releases are untested.

## What you need

- **The game:** Minecraft: Story Mode – Season One, and Season Two for its episodes, installed from GOG. You need each install folder, the one with `Archives/` in it. Install them on any computer and copy the folders over.
- **On a Mac:** Xcode from the App Store, with its command-line tools (`xcode-select --install`).
- **On Linux:** Flutter's Linux desktop packages and ALSA's headers, e.g. on Ubuntu:
  ```
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev libasound2-dev
  ```
- **On Windows:** Visual Studio 2022 (or its Build Tools) with "Desktop development with C++", and Git.
- **Rust** via [rustup](https://rustup.rs). On a Mac also both Mac targets, because the app builds for both chip types:
  ```
  rustup target add aarch64-apple-darwin x86_64-apple-darwin
  ```
- **Flutter 3.47.7 (stable)**, which the scripts expect inside the repo's `data/flutter`:
  ```
  git clone https://github.com/flutter/flutter.git -b stable data/flutter
  git -C data/flutter checkout 3.47.7
  ```
  To use a Flutter you already have, set `MCSM_FLUTTER` in `.env` (see below). It must be 3.47 or newer.
- **Disk space:** the converted game takes about 62 GB for both seasons, plus about 2–7 GB for the build.
- **The GitHub CLI** (`gh`), logged in, to download the patched Flutter engine. See [The engine](#the-engine).

## Setup

1. Clone this repository and open a terminal in it.
2. Put your game installs where the commands can find them. The simplest way is a folder or link called `s1` and one
   called `s2` in the repo:
   ```
   ln -s "/path/to/Minecraft Story Mode" s1
   ln -s "/path/to/Minecraft Story Mode Season Two" s2
   ```
   `s1/` and `s2/` are ignored by git, so they are never committed.
3. Optional: copy `.env.example` to `.env` to change where converted data goes (`MCSM_DATA`, default `data/` in the repo).
4. Put prismarine's command on your `PATH` (prismarine's `docs/building.md`). It sets up the Flutter SDK and the
   engine. To use `dart` and `flutter` of that SDK in a terminal, load it there:
   ```
   eval "$(prismarine env --app=apps/mcsm_player)"
   ```

## Convert the game

The first `prismarine run` (below) converts what the game needs from your installs into the game folder,
`data/converted/game/`: one folder for each season and one for each episode, in mcsm's formats (scenes, characters,
animations, textures, sound, scripts, dialogs and the cooked graphics). The first time takes long (both
seasons are about 62 GB converted); later runs convert only what a newer mcsm changed. To check without converting:
```
dart run tools/mcsm/bin/mcsm.dart game update --check
```

Before converting, you can check that an install is complete and readable:
```
dart run tools/mcsm/bin/mcsm.dart verify s1
```

## Play

With prismarine's command on your `PATH` (prismarine's `docs/building.md`), in the mcsm folder, on macOS, Linux or
Windows:

```
prismarine run --app=apps/mcsm_player
```

- The first run builds the app, which takes a few minutes. Later runs build only what changed.
- It builds on the patched Flutter engine and fetches it the first time. See [The engine](#the-engine).
- It plays Episode 1 and opens the launcher, where you can start a new game, continue from your latest checkpoint, or load a save.
- The game saves its checkpoints as the original does, in `data/saves/default`.
- `prismarine build` only builds. On Windows, set `MCSM_LOG_FILE=<file>` to keep the game's log, since a Windows program started from Explorer has no console. Converting ("slicing") the episodes was checked on macOS and Linux; you can also copy `data/converted` from another computer.

**Another episode:** name its folder in the game folder with `--slice`:
```
prismarine run --app=apps/mcsm_player -- --slice=$PWD/data/converted/game/ep203
```

| Folder | Episode |
|---|---|
| `ep101` … `ep108` | Season 1, Episodes 1 to 8 |
| `adv_forestTreehouse` | Season 1, the Order Hall treehouse |
| `ep201` … `ep205` | Season 2, Episodes 1 to 5 |
| `adv_orderHallTreasureRoom201` | Season 2, the treasure room |

An episode reads the choices of the one before it. The launcher starts it with the original menu's random pick of two
prepared choice sets, with set A or set B, or with the choices from your own save of the episode before. Once the game is built, add `--no-build`
before the `--` to start it at once.

**Useful options** (add them after `--`):

| Option | What it does |
|---|---|
| `--start=continue` | Skip the launcher and continue from your latest checkpoint |
| `--saves=<folder>` | Keep saves somewhere else, for example one folder per episode |
| `--audio=off` | Play without sound |
| `--autopilot=on` | Quick-time events and struggles play themselves |
| `--render-quality=<1-9>` | Draw at this Render Quality for this run only, without changing your setting. 7–9 is the original's top quality (the default), 1–6 its lower one. To change your setting for good, use the Render Quality control in the F1 panel; it is saved with the game's preferences |

**Keys:** the game uses its own controls (mouse, WASD, Space). There are also some debug keys:

| Key | What it does |
|---|---|
| F1 | Debug panel: pause, step, speed, frame graph, jump to a scene, back to the launcher, Render Quality |
| F12 | Bug report: saves a screenshot, the game state and your exact input under `data/runs/` |
| F5 | Debug save |
| F6 | Records the next few seconds of frames |
| P | Pause |

If something looks or sounds wrong, press F12 at that moment. The dump it writes can replay your game exactly to that point, which makes bugs much easier to fix.

## The engine

mcsm needs prismarine's patched Flutter engine: the game's shaders and its renderer use what the patches add, and
Flutter's own engine cannot load them, so the game refuses to start on it. The engine also makes each draw about 7×
cheaper on the CPU. Release, profile and debug builds all run on it.

**Download it once** with prismarine's command on your `PATH` (prismarine's `docs/building.md`), in the mcsm folder:
```
gh auth login                                # once, if you haven't
prismarine engine --app=apps/mcsm_player
```
From then on `prismarine run` and `prismarine build` build on it by themselves. It's about 20 MB for each build mode,
unpacked into `~/.prismarine/engine/`.

- **The app it builds** is for your Mac's chip only. `prismarine build macos --universal --app=apps/mcsm_player` builds one that runs on both chip types.

**Building the engine yourself** (macOS, Linux or Windows, arm64 or x64) is described step by step in `third_party/flutter_engine/README.md` of prismarine, the toolkit repository that holds the engine. It takes about an hour and 20–30 GB of disk; `prismarine engine build --mode=debug` builds the debug engine too.

## Troubleshooting

- **"Couldn't resolve the package …" when building:** run `prismarine flutter pub get` in `apps/mcsm_player`, then run the game again.
- **The build fails in a Rust step:** check that both Rust targets are installed (see "What you need").
- **Missing scenes or silent sounds:** run `dart run tools/mcsm/bin/mcsm.dart game update`, which brings the game folder up to date with the current mcsm.
- **Slow first scene after an update:** macOS compiles the game's shaders the first time each one is used after a new build. It is quick on later runs.

## Please keep converted data to yourself

Slices are made from the game's own files. Don't share them; anyone who wants to play needs their own copy of the game. Everything converted lives under `data/` (or your `MCSM_DATA`), and git ignores it.

## For developers

Project notes, format documentation and design decisions are in `CLAUDE.md`, `docs/formats/` and `docs/memory/`.
