# mcsm — Minecraft: Story Mode, playable again

Minecraft: Story Mode (Telltale, 2015) was delisted. mcsm plays it again on a new engine: it converts the game files from **your own copy** into its own formats and runs the original game's scripts, dialogs and animations on top of [flutter_scene](https://fscene.dev).

This repository holds no game content. You need your own copy of the game, and everything converted from it stays on your machine.

## What works today

- **Platform:** macOS 12 or later (Apple Silicon or Intel). Windows and Linux builds are in progress.
- **Season 1, Episode 1** plays from start to end. **Episode 2** runs, but hasn't been fully play-tested yet.
- **Game version:** the GOG release of Season 1 (`GameApp.exe`, build "101 2015-RC 2016.05.17"). Other releases are untested.

## What you need

- **The game:** Minecraft: Story Mode – Season One, installed from GOG. You need the install folder, the one with `Archives/` in it (about 6 GB). Install it on any computer and copy that folder to your Mac.
- **Xcode** from the App Store, with its command-line tools (`xcode-select --install`).
- **Rust** via [rustup](https://rustup.rs), plus both Mac targets, because the app builds for both chip types:
  ```
  rustup target add aarch64-apple-darwin x86_64-apple-darwin
  ```
- **Flutter 3.47.7 (stable)**, which the scripts expect inside the repo's `data/flutter`:
  ```
  git clone https://github.com/flutter/flutter.git -b stable data/flutter
  git -C data/flutter checkout 3.47.7
  ```
  To use a Flutter you already have, set `MCSM_FLUTTER` in `.env` (see below). It must be 3.47 or newer.
- **Disk space:** about 2 GB per converted episode, plus about 2–7 GB for the build.

## Setup

1. Clone this repository and open a terminal in it.
2. Put your game install where the commands can find it. The simplest way is a folder or link called `s1` in the repo:
   ```
   ln -s "/path/to/Minecraft Story Mode" s1
   ```
   `s1/` is ignored by git, so it is never committed.
3. Optional: copy `.env.example` to `.env` to change where converted data goes (`MCSM_DATA`, default `data/` in the repo) or which Flutter to use (`MCSM_FLUTTER`).
4. Load the toolchain in every new terminal you use for mcsm:
   ```
   source tools/toolchain/env.sh
   ```

## Convert ("slice") an episode

A slice is everything one episode needs, converted into mcsm's formats: scenes, characters, animations, textures, sound, scripts and dialogs.

```
dart run tools/mcsm/bin/mcsm.dart slice s1 --episode=Minecraft101
dart run tools/mcsm/bin/mcsm.dart slice s1 --episode=Minecraft102
```

- Each episode takes one or two minutes.
- The slices go to `data/converted/s1/slices/ep101` and `.../ep102`.
- Run the command again to redo a slice, for example after updating mcsm. The new slice replaces the old one.

Before slicing, you can check that your install is complete and readable:
```
dart run tools/mcsm/bin/mcsm.dart verify s1
```

## Play

```
apps/mcsm_player/tool/play.sh
```

- The first run builds the app, which takes a few minutes. Later runs build only what changed.
- It plays Episode 1 and opens the launcher, where you can start a new game, continue from your latest checkpoint, or load a save.
- The game saves its checkpoints as the original does, in `data/saves/default`.

**Episode 2:**
```
apps/mcsm_player/tool/play.sh --slice=$PWD/data/converted/s1/slices/ep102
```
Episode 2 reads your Episode 1 choices. The launcher lets you start it with the original menu's random pick of two prepared choice sets, with set A or set B, or with the choices from your own Episode 1 save. That last option only works for an Episode 1 played with a current version of mcsm.

**Useful options** (add them after `play.sh`):

| Option | What it does |
|---|---|
| `--start=continue` | Skip the launcher and continue from your latest checkpoint |
| `--saves=<folder>` | Keep saves somewhere else, for example one folder per episode |
| `--audio=off` | Play without sound |
| `--autopilot=on` | Quick-time events and struggles play themselves |

**Keys:** the game uses its own controls (mouse, WASD, Space). There are also some debug keys:

| Key | What it does |
|---|---|
| F1 | Debug panel: pause, step, speed, frame graph, jump to a scene, back to the launcher |
| F12 | Bug report: saves a screenshot, the game state and your exact input under `data/runs/` |
| F5 | Debug save |
| F6 | Records the next few seconds of frames |
| P | Pause |

If something looks or sounds wrong, press F12 at that moment. The dump it writes can replay your game exactly to that point, which makes bugs much easier to fix.

## Troubleshooting

- **"Couldn't resolve the package …" when building:** run `play.sh` again. The build re-reads packages whenever one of them changes.
- **The build fails in a Rust step:** check that both Rust targets are installed (see "What you need").
- **Missing scenes or silent sounds:** re-slice the episode with the current mcsm. Old slices miss what newer converters add.
- **Slow first scene after an update:** macOS compiles the game's shaders the first time each one is used after a new build. It is quick on later runs.

## Please keep converted data to yourself

Slices are made from the game's own files. Don't share them; anyone who wants to play needs their own copy of the game. Everything converted lives under `data/` (or your `MCSM_DATA`), and git ignores it.

## For developers

Project notes, format documentation and design decisions are in `CLAUDE.md`, `docs/formats/` and `docs/memory/`.
