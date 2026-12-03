<p align="center"><img src="docs/images/hero.png" alt="Lectern: the Order of the Stone in Season One and Jesse in Season Two"></p>

Lectern plays Minecraft: Story Mode, Season One and Season Two, from your own copies of the games on an open source
engine with mods. It converts the files of your installs into open, editable formats and runs each season's own Lua
scripts, dialogs, animations and sound on a renderer of ours on Flutter GPU, built on prismarine, our game toolkit.
Both seasons play from a new game to their end, with the original's choices, saves and controllers and a main menu for
both seasons in Season Two's style. The [features](docs/features.md) page lists them.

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

## Getting started

These steps are the developer path. They build Lectern from source and make the game from your installs on the way.
A first-run setup in Lectern will do the same from a window.

You need both seasons installed. Each install folder is the one with `Archives/` in it. The converted game takes about
32 GB for both seasons. A build of the player takes about 2 to 7 GB more.

1. Clone [prismarine](https://github.com/nk2IsHere/prismarine.git). Install the tools that its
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

The first command lists what is out of date and the second brings it up to date. The update also makes the female
Jesse of every episode, about 1.5 to 2.4 GB each. `--no-female` leaves them out.

The documentation for developers is in [docs/](docs/).

## License

Lectern is free software under the [GNU General Public License, version 3](LICENSE). The licence covers our code
and our own art only, not the games' files, which stay yours and are never part of this repository. The libraries
and fonts that Lectern includes keep their own licences, listed in the app under Credits, Licences.

<br>
Built with stochastic parrots and human.

<p>
  <a href="https://github.com/nk2IsHere/prismarine.git"><picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/built_with_prismarine.png">
    <img alt="Built with prismarine" src="docs/images/built_with_prismarine_light_bg.png" height="40">
  </picture></a>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/built_with_flutter_white.svg">
    <img alt="Built with Flutter" src="docs/images/built_with_flutter.svg" height="40">
  </picture>
</p>

Lectern is a fan project. It is not affiliated with or endorsed by Mojang Studios, Microsoft or Telltale Games.
