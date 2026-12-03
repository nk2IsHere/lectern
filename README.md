<p align="center"><img src="docs/logo.png" alt="mcsm" width="112"></p>

# mcsm

mcsm plays Minecraft: Story Mode, Season One and Season Two from your own copies of the games on our own engine.
It converts the files of your installs into open, editable formats and runs each season's own Lua scripts, dialogs,
animations and sound on a renderer of ours on Flutter GPU, built on prismarine, our game toolkit. The player app is
Lectern.

<p align="center"><img src="docs/images/hero.png" alt="The Order of the Stone in Season One and Jesse in Season Two, rendered by mcsm"></p>

This repository holds no game content. You need your own copy of each season. Everything converted from it stays on
your computer.

## What works today

Both seasons play from a new game to their end: Season One's eight episodes and the Order Hall treehouse, Season Two's
five episodes and the treasure room. Your choices carry over from episode to episode and from Season One into Season
Two, as in the original. Each episode was played through and compared with the shipped game scene by scene, on each
branch that a choice opens. Jesse is male or female, as in the original.

| Part | Today |
|---|---|
| Main menu | One main menu for both seasons in Season Two's style, over the season's live 3D key art: Continue, the episodes of both seasons, save files with pictures of their moments, Your Choices, settings, credits and About |
| Saves | Checkpoints as the original makes them, any number of save files, continue from the newest |
| Controls | Keyboard and mouse, or a game controller with Xbox, PlayStation or Nintendo button prompts that follow the controller in use; every key and button can be bound again |
| Picture | The original's look at your display's full resolution, with its quality settings exposed, a render scale and optional HDR output |
| Sound | The original's mix, on stereo, 5.1 or 7.1 outputs of your choice |
| Platforms | macOS (Apple Silicon and Intel, on Metal), Windows and Linux (x64, on Vulkan) |
| Game versions | The GOG releases of Season One (`GameApp.exe`, build "101 2015-RC 2016.05.17") and Season Two (`Minecraft2.exe`) |

<p align="center"><img src="docs/images/main-menu.png" alt="The episode select of Lectern's main menu with Season One, Episode 1 selected"></p>

<table>
<tr>
<td><img src="docs/images/season-one.png" alt="Jesse and a friend at a timed choice in the treehouse of Season One, Episode 1"></td>
<td><img src="docs/images/season-two.png" alt="Jesse and friends at a timed choice in Season Two, Episode 1"></td>
</tr>
<tr>
<td align="center">Season One, Episode 1: The Order of the Stone</td>
<td align="center">Season Two, Episode 1: Hero in Residence</td>
</tr>
</table>

## Making a game from your installs

These steps are the developer path. They build Lectern from source and make the game from your installs on the way.
A first-run setup in Lectern will do the same from a window.

You need both seasons installed. Each install folder is the one with `Archives/` in it. The converted game takes about
32 GB for both seasons. A build of the player takes about 2 to 7 GB more.

1. Clone prismarine from the address that `apps/mcsm_player/pubspec.yaml` gives. Install the tools that its
   building guide, `docs/building.md`, lists for your platform: the Flutter SDK, Rust, CMake, git, your platform's
   compiler and the GitHub CLI. Then put the `prismarine` command on your `PATH`, as the guide describes.
2. Clone this repository and open a terminal in it.
3. Build and start the player.

   ```sh
   prismarine run --app=apps/mcsm_player
   ```

   The first run fetches the patched engine, builds the player and makes the game folder, `data/converted/game/`, from
   your installs with `mcsm game update`. This takes a long time. Then the player opens the main menu. Later runs build
   and convert only what changed.

`mcsm game update` finds the installs of Steam, GOG and other stores by itself. If it does not find one, give the
install folders with `--s1=` and `--s2=`, then run step 3 again:

```sh
apps/mcsm_player/build/mcsm-tool/bundle/bin/mcsm game update \
  --s1="<Season One folder>" --s2="<Season Two folder>"
```

The variables `MCSM_S1` and `MCSM_S2` give the same folders.

To keep the converted data somewhere else, copy `.env.example` to `.env` and set `MCSM_DATA` there.

A newer mcsm may change how the game is converted. `prismarine run` brings the game folder up to date before it starts
the player. The tool that it uses also runs on its own, from the build of the player:

```sh
apps/mcsm_player/build/mcsm-tool/bundle/bin/mcsm game update --check
apps/mcsm_player/build/mcsm-tool/bundle/bin/mcsm game update
```

The first command lists what is out of date and the second brings it up to date. `--female` also makes the female Jesse
of every episode, about 1.5 to 2.4 GB each.

While you play, F12 saves a bug report: a screenshot, the game's state and your exact input up to that moment, under
`data/runs/`. The report replays your game to that moment exactly.

## The repository

| Folder | Contents |
|---|---|
| `apps/mcsm_player` | Lectern, the player app |
| `packages/` | Our libraries: the reader of the original's files (`telltale`), the converters, the chore engine, the runtime, the look, audio, Lua and the game |
| `mods/` | Build-time mods: the Flutter UI in Season Two's style (`ui`) and HDR output (`hdr`) |
| `tools/mcsm` | The `mcsm` command: unpacking, converting, slicing and the game folder's tools |
| `docs/` | How each part works, the traced facts about the original's files and executables and the project's decisions |
| `research/` | The scripts behind the traced facts |

The documentation starts at these pages.

- [docs/memory/state.md](docs/memory/state.md): where the project is now.
- [docs/memory/decisions.md](docs/memory/decisions.md) and [goals.md](docs/memory/goals.md): what is decided and what
  comes next.
- `docs/areas/`: each part, its code, how to check it and its open items: [pipeline](docs/areas/pipeline.md),
  [runtime](docs/areas/runtime.md), [look](docs/areas/look.md), [audio](docs/areas/audio.md),
  [player](docs/areas/player.md), [engine](docs/areas/engine.md), [perf](docs/areas/perf.md),
  [testing](docs/areas/testing.md), [oracle](docs/areas/oracle.md), [episodes](docs/areas/episodes.md) and
  [s2](docs/areas/s2.md).
- [docs/formats/](docs/formats/README.md): the traced facts about the original's formats and executables, each with
  its source.
- [docs/quirks/](docs/quirks/README.md): the original's own behaviour that mcsm keeps, each with its evidence.

## Converted data

The game folder is made from the original's files. Do not share it: anyone who wants to play needs their own copy of
the game. Everything converted is under `data/` or your `MCSM_DATA`, which git ignores. The pictures on this page are
our own compositions: frames of our renderer, framed and graded in our style by `tools/readme_images/`.
