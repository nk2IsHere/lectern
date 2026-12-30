# Compiled mods

Status: in rework (2026-12-30). The owner refused its main point the same day: Lectern is not compiled again on a
player's computer and its code is not stored there. A mod is compiled alone, against a finished Lectern. "Measured",
"The kit", "Compiling" and "Starting" below still describe the refused way and are replaced once the speed of single
modules is measured. The warning, the Mods page and the list of our mods stay. Nothing is built.

This answers the goal "Mods not compiled into the player" in [goals](../../memory/goals.md) and takes over the
experiment with Dart modules of the [design of the player scripts](2026-12-22-player-scripts-design.md).

## Goal

A mod with Dart code is a folder of source files. When the set of such mods changes, Lectern compiles itself together
with them on the player's computer, once, and starts with the result from then on. The code runs as machine code at
full speed. A fix to Free Combat or Vibrant Visuals needs a new mod folder and no new release of Lectern. Others can
write such mods too.

## Decisions

1. Mods are separate files and are compiled when they are added or changed (the owner, 2026-12-30). This ends the
   rule of 2026-11-30 that a released app takes no new Dart.
2. A compiled mod can do anything that a program can do. The owner accepts that and wants a clear warning (2026-12-30).
   Lua stays the safe way for mods by strangers.
3. No interpreter and no experimental part of Dart. The app is compiled as a whole, as `prismarine build` does it.
4. Lectern always works without a compiled mod. Its own library stays in the release and is never written to.
5. The parts that know nothing of our games go into prismarine: the kit, the compile step and the engine's patch. The
   Mods page, the warning and the choice of the mods stay in Lectern.
6. The interface (`mods/ui`) stays a part of Lectern. The menus and the page of the player scripts are built on it.

## Measured

On the Mac with the player of commit e51301c01 and all its mods, with other builds running beside it.

| Step | Result |
|---|---|
| Dart to kernel, with tree shaking | 21 to 34 s, 1.5 GB of memory |
| Kernel to machine code | 22 to 29 s, 0.6 GB of memory |
| The library | 23 to 28 MB |
| The four tools of the step | 47 MB |
| The Dart files that the app uses | 3,694 files, 59 MB, 14 MB as a zip |

- The step needs no Xcode. `gen_snapshot` writes a Mach-O library with an ad hoc signature (`app-aot-macho-dylib`).
  For Linux and Windows it writes an ELF file (`app-aot-elf`).
- A copy of Lectern with the library made this way started and ran the first night of Season One with Free Combat.
- With a library made by the tools of another engine nothing starts. The VM reports "Wrong full snapshot version". The
  starter has to rule that out before it hands a library to the engine.
- Our engine builds have `gen_snapshot` for x64 and arm64 of macOS and Linux. Windows is not checked.

## A compiled mod's folder

```
combat/
  metadata.yml
  packages/mcsm_combat_mod/pubspec.yaml, lib/…
  packages/mcsm_combat_mod_screens/pubspec.yaml, lib/…
  shaders in the package that uses them
  fights/, s1/, s2/, options.yml, *.lua       as in every mod
```

It is a mod as in [mods that players add](2026-12-21-player-mods-design.md) with a folder `packages/` and one more key
in `metadata.yml`:

```yaml
register:
  game: {package: mcsm_combat_mod, call: registerCombatMod}
  screens: {package: mcsm_combat_mod_screens, call: registerCombatModScreens}
```

- `game` runs in each isolate that makes sessions or views, `screens` in the UI isolate alone. These are the two places
  of today's `apps/mcsm_player/lib/src/mods.dart`.
- A package of a mod depends only on the packages of Lectern's kit and on packages of its own mod. The kit has the
  packages that the player itself is made of.
- Refused with the reason: a build hook, native code, a Flutter plugin and a dependency that the kit does not have.
- Nothing of the mod runs while it is compiled.

## The kit

A release carries the folder `code/`:

| Part | Content |
|---|---|
| `src.zip` | The `lib/` of the player and of each package it uses, without the packages of the other systems |
| `packages.json` | The packages with their versions and the paths inside the zip |
| `tools/` | `dartaotruntime`, the frontend, `gen_snapshot` for this CPU and the platform's kernel |
| `kit.json` | The commit, the engine, the target and the flags of the release's own build |

`prismarine build --kit` writes it from the same inputs as the release's own library. A check in the release job
compiles the kit without a mod and compares the result with the shipped library.

## Compiling

`mcsm mods compile` does it, a new command of the tool that releases carry already. The player starts it as a child
with low priority and reads its progress.

1. It lists the compiled mods that are on and confirmed, in their order.
2. The key is the SHA-256 of the kit's commit, engine and target and of each code and shader file of these mods. A
   library with that key is used again.
3. It writes `mods.dart` from the `register:` keys. The release's own build writes the same file with the same code,
   thus both have one way.
4. It writes the package list from the kit and the mods, compiles and checks that the library loads.
5. The mods' shaders go through the release's `impellerc` with the same step as in the build.
6. The result is moved into place as `<data folder>/code/<key>/` with `library`, `shaders/<mod>/` and `code.json` (key,
   commit, engine, target, mods with their versions). The file `code/use` names the key of the next start.

Two libraries are kept, the one in use and the one before it.

### A mod that does not compile

The compiler names the file of each error. The mod that owns it is left out, gets the state "Does not compile" with the
first error and the step starts again with the others. Copy Error on the mod's page gives the whole text to its author.

## Starting

The runner of each system chooses the library before the engine starts, thus in C++ and Swift. It finds the data folder
by the same rule as `userDataDir` of `mcsm_paths`, and a test compares the two.

1. It reads `code/use` in the data folder. Without it, or with `--mods=off`, it starts Lectern's own library.
2. It compares the commit, the engine and the target in `code.json` with its own. After an update they differ and it
   starts its own library.
3. It writes the file `code/starting`. The app deletes it when the main menu has shown its first frame.
4. If `code/starting` is there already, the last start did not reach the menu. The runner starts its own library
   and the app says so: "Lectern did not start with your mods. They are off until you turn them on again."

Linux has `fl_dart_project_set_aot_library_path` and Windows `aot_library_path`. macOS needs a patch in prismarine that
gives `FlutterDartProject` such a path (the engine's setting `application_library_paths`).

Gates, captures and tools start with Lectern's own library, unless they name another one with `--code=<folder>`.

## On the Mods page

- A row shows "Program" for a compiled mod and "Script" for the others.
- A change of the compiled mods starts the step at once, in the main menu and beside it. The page shows its
  progress and then Restart to Use. Lectern stays usable and never restarts by itself.
- The step waits while an episode runs and goes on in the main menu.
- After an update of Lectern the menu opens with its own library. The step runs in the background and the same row
  appears when it is through.
- With less than 3 GB of free memory the page says so before the step and lets the player start it by hand.

### The warning

Adding a compiled mod opens a page of its own before anything is compiled:

> **This mod is a program**
>
> It can read, change and delete your files and use the internet, like any program that you install. Lectern cannot
> check or limit what it does. Add it only if you trust the person who made it.
>
> Made by: *author from the mod's file* · Cancel · I Trust It, Add It

- Cancel is chosen when the page opens. The author's line says that the name comes from the mod and is not checked.
- The confirmation belongs to the hash of the mod's code. A folder whose code has changed asks again and stays off until
  then. A folder that was copied into the mods folder by hand is not compiled before its confirmation.
- Mods of a release of Lectern do not ask, nor do updates of them that carry the signature of our release key.
- With Developer Options on, a folder can be marked as the player's own work. It is then compiled after each change
  without a question.
- The mod's page repeats the first sentence for as long as the mod is installed.
- The guide for authors says it as well and recommends Lua where Lua is enough.

## Our own mods

Free Combat, Vibrant Visuals and HDR become compiled mods with the folder above. A release has them in its own library,
since nobody should wait for a compile to use a part of Lectern. A newer folder of the same mod in the player's mods
folder takes the place of the shipped one and needs one compile.

That also shortens our own work. A test version of a mod is a folder of some megabytes that is copied to each computer
and compiled there. The full builds for each system are left to changes of Lectern itself.

## Recordings, saves and reports

- The header of a recording and of a snapshot names each compiled mod with its version and the hash of its code. A
  replay with another hash says so.
- A report by F7 carries `code.json`.
- The saves stay the normal ones, as for all mods.

## Limits

- Such a mod uses Lectern's inner code, which changes with each release. A mod can stop compiling after an update.
  The page then says for which version it was made. A stable part of the code for authors comes later, from what the
  first mods use.
- Two mods that replace the same thing are not joined. The later one in the order wins, as in Lua.
- Lectern is under the GPL 3 and a compiled mod is built with its code. The guide names the licence.
- An app with Apple's notarization would need the entitlement that lets it load a library signed by others. The
  releases have an ad hoc signature today.

## Order of work

1. The engine's patch for macOS and the choice of the library in the three runners with the fallback after a failed
   start. Proof on macOS, Linux and Windows with a library made by hand.
2. The kit in `prismarine build` and `mcsm mods compile` for mods without shaders.
3. `mods.dart` written from the `register:` keys, in the build and in the step.
4. Free Combat as a folder. From here on its test versions are folders.
5. Shaders of a mod at run time, with Vibrant Visuals and HDR as folders.
6. The Mods page: the states, the progress, the restart and the warning.
7. Signed updates of our mods, the guide for authors and a small example mod.

## Checks

- Free Combat as a folder plays its recordings bit for bit like the one inside Lectern, on macOS and Linux.
- Vibrant Visuals as a folder gives the same frames as the built-in one in the scenes of its capture list.
- Frame times with a compiled library are those of the release's own library, measured on the RTX.
- D1 and the corpus run with the release's own library and do not change.
- Each of these ends in a working Lectern with a message: a syntax error in a mod, an exception when it registers, a
  crash before the menu, a broken library file, a full disk, an update of Lectern and a step that is ended half way.
- The page cannot be passed without the choice: no compile happens for a new, a changed or a hand-copied folder before
  the confirmation. A test tries each.
- The step is measured on the oldest computer that we have, the Windows laptop with the Intel UHD 620.

## Not in this design

- A sandbox for compiled mods. Dart has none.
- A store or a list of mods on the internet.
- Single mods compiled on their own against a finished Lectern. Dart compiles an app only as a whole.
- Mods for the converter, such as new seasons.
