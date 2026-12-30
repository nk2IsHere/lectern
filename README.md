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

### For players

You need your own installed copy of Minecraft: Story Mode (Season One), Season Two or both: the Windows version, from
Steam, GOG or another store.

1. Download the file for your computer from the [latest release](https://github.com/nk2IsHere/lectern/releases/latest):
   the `.dmg` for a Mac, the `.zip` for Windows, or the `.AppImage` or `.tar.gz` for Linux, each for x64 or Arm.
2. Start Lectern. Its setup finds your installs, shows the space it needs and converts the games. Both seasons take
   about 22 GB, and the conversion needs up to about 60 GB of free space while it runs. You can play a season as soon
   as its first episode is converted, while the setup goes on with the rest.

#### Opening an unsigned build

The builds are not signed yet, so each system warns on the first start.

- **macOS:** drag Lectern from the `.dmg` to Applications. After the first warning, open System Settings, Privacy &
  Security and choose Open Anyway next to Lectern. Or remove the download mark in Terminal:

  ```sh
  xattr -dr com.apple.quarantine /Applications/Lectern.app
  ```

- **Windows:** unpack the whole zip with Extract All and start `Lectern.exe`. When Microsoft Defender SmartScreen
  shows "Windows protected your PC", choose More info, then Run anyway.
- **Linux:** mark the AppImage as a program with `chmod +x Lectern-*.AppImage`, or unpack the `.tar.gz` and start
  `Lectern/lectern`.

### For developers

These steps build Lectern from source and make the game from your installs on the way. The converted game takes about
22 GB for both seasons. A build of the player takes about 2 to 7 GB more.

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

A newer version may change how the game is converted. `prismarine run` brings the game folder up to date before it
starts the player, migrating what it can in place and converting again only what it must. The game folder holds the
female Jesse of every episode too, about 0.3 to 0.6 GB each.

The documentation for developers is in [docs/](docs/).

## Acknowledgements

Lectern uses years of work by the people who studied Telltale's games and engine before us. Our notes on the games'
formats cite their tools and papers. We checked each fact again on the files of the games. Lectern includes none of
their code. Lectern's tables of Telltale's types are generated from the version database of TelltaleToolKit.

Research on the formats of Telltale and FMOD:

- [ttarchext](https://aluigi.altervista.org/papers.htm#ttarchext) by Luigi Auriemma: the archives, Telltale's variant
  of Blowfish and the headers of encrypted Lua scripts.
- [TelltaleToolLib](https://github.com/LucasSaragosa/TelltaleToolLib) by Lucas Saragosa: Blowfish, the MetaStream
  format, type CRCs, the layouts of textures and meshes and the enums of dialogs.
- [Telltale Editor](https://github.com/LucasSaragosa/Telltale-Editor) by Lucas Saragosa: Blowfish, the engine's Lua
  functions and the resource descriptions.
- [Telltale Tool - Debunked](https://github.com/LucasSaragosa/TelltaleToolPaper), a paper by Lucas Saragosa: the
  archive cipher and the structure of the engine.
- [TelltaleToolKit](https://github.com/iMrShadow/TelltaleToolKit) by Ivan Panayotov: the layouts of TTArchive2
  archives and of their resource entries and the version database of the games' types.
- [Telltale Lua Scripting Documentation](https://github.com/frostbone25/TelltaleLuaScriptingDocumentation) by David
  Matos: the list of the engine's Lua functions.
- [FModBankParser](https://github.com/Masusder/FModBankParser) by Masusder: the records of FMOD banks and their
  version gates.
- [Salt](https://github.com/neptuwunium/Salt) by Yretenai: the names of fields in FMOD banks.
- [vgmstream](https://vgmstream.org) by the vgmstream authors: the layout of FSB5 sound banks and their codec ids.

Tools used to study the shipped games, not part of Lectern:

- [Wine](https://www.winehq.org) by the Wine project authors: runs the shipped games on Linux, where we compare our
  frames and values with theirs.
- [DXVK](https://github.com/doitsujin/dxvk) by Philip Rebohle: runs the games' Direct3D 9 and 11 on Vulkan under Wine.
- [RenderDoc](https://renderdoc.org) by Baldur Karlsson: captures of the games' frames, passes and shaders.
- [apitrace](https://apitrace.github.io) by Jose Fonseca: traces of the games' Direct3D calls.
- [unluac](https://sourceforge.net/projects/unluac/) by tehtmi: the reference text for the decompiled views of the
  games' Lua scripts.
- [Capstone](https://www.capstone-engine.org) by Nguyen Anh Quynh: disassembly of the games' executables.
- [Unicorn](https://www.unicorn-engine.org) by Nguyen Anh Quynh and Dang Hoang Vu: emulation of single functions of
  the executables.
- [pefile](https://github.com/erocarrera/pefile) by Ero Carrera: reading the sections and tables of the executables.

The app lists the same projects under Credits, Research.

## License

Lectern is free software under the [GNU General Public License, version 3](LICENSE). The licence covers our code
and our own art only, not the games' files, which stay yours and are never part of this repository. The package
[lectern_mod](packages/lectern_mod), with which others write mods, is under the [MIT licence](packages/lectern_mod/LICENSE).
The libraries and fonts that Lectern includes keep their own licences, listed in the app under Credits, Licences.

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
