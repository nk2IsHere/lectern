# Compiled mods

Status: design (2026-12-30). The way is measured with plain Dart, the engine's patch is in work. It answers the goal
"Mods not compiled into the player" in [goals](../../memory/goals.md) and takes over the experiment with Dart modules of
the [design of the player scripts](2026-12-22-player-scripts-design.md).

## Goal

A mod with Dart code is a file beside Lectern. It is compiled alone when Lectern loads it, runs as machine code and
works with Lectern through an interface. All our mods with Dart leave the executable: Free Combat, Vibrant Visuals, HDR
and the game's screens in `mods/ui`. Others can write such mods.

## Decisions

1. Lectern is never compiled again on a player's computer, and its code is not stored there (the owner, 2026-12-30).
2. A mod is compiled on load, by patches to the engine where they are needed (the owner, 2026-12-30).
3. All of our mods move out, HDR and Vibrant Visuals too (the owner, 2026-12-30).
4. Such a mod can do anything that a program can do. The owner accepts that and wants a clear warning (2026-12-30). Lua
   stays the safe way for mods by strangers.
5. A mod is a program of its own in Lectern's process and not a part of Lectern's program. The next section gives the
   reason.
6. The parts that know nothing of our games go into prismarine: the engine's patch, the start of a mod's program, its
   compile step and the channel. The interface and the Mods page stay in Lectern.

## Measured

The test is the step of a crowd of 56 enemies, written like the one of Free Combat, on the workstation with other work
beside it.

| Way | A frame | Load |
|---|---|---|
| Compiled into the host, as today | 21 to 36 µs | |
| Dart's dynamic modules | 2,700 to 2,900 µs | 0.2 ms |
| A program of its own over shared memory | 36 to 37 µs | 1.6 to 3.5 ms |

- Dart's dynamic modules fit the task in all but their speed. A module is compiled against a file that has only the
  opened interfaces, and it can extend the host's classes. The VM interprets it, 80 to 140 times slower than machine
  code. The VM of Dart 3.13.5 has no compiler for its bytecode.
- The program of its own gave the same bits as the host. The hand-over there and back takes under 1 µs while both sides
  are awake. Under load 1 % of the frames took 85 to 990 µs, on a computer with more work than cores.
- `gen_snapshot` compiles the test's program in 0.73 s to 620 KB. The compiler has 5.5 MB on Linux.
- The whole game logic of the horde takes about 1.1 ms a frame. Free Combat is a part of that.

## A mod's file

```
combat/
  metadata.yml
  program.dill          the mod's code for every system, made by its author
  shaders/              its programs as precompiled bundles (optional)
  fights/, s1/, options.yml, *.lua …          as in every mod
```

```yaml
program: {file: program.dill, api: 1, dart: 3.13.5, parts: [game, screens]}
```

- `mcsm mods build` makes `program.dill` from the author's packages. It is Dart's kernel, the same for every system
  and CPU. The author needs Dart and our package `lectern_mod`, not Lectern's code.
- `api` is the number of the interface, `dart` the version that the file was made with. Kernel files belong to one
  version of Dart. When Lectern moves to a new Dart, authors build their mods again. The page says so then.
- `parts` names the places in which the mod takes part.

## Loading

1. Lectern hashes `program.dill`. A library of that hash and of its own engine in `<data folder>/programs/` is used
   again.
2. Otherwise it runs `gen_snapshot`, which the release carries, as a child in the background. It writes an ELF file for
   Linux and Windows and a Mach-O library with an ad hoc signature for macOS.
3. `Isolate.spawnUri` starts the library as an isolate group of its own, with its own heap. A pause of the mod's garbage
   collector does not stop Lectern.
4. The mod's `main` gets the address of its channel, checks the interface's number and starts one isolate for each
   part.

Our own mods are files of a release with a library that the release job has compiled. Nobody waits for them. A newer
folder of the same mod in the player's mods folder takes their place.

### The engine's patch

Flutter's callback for `Isolate.spawnUri` takes a `file://` address and starts the new group with the snapshot of the
app itself. Patch 0057 gives the group the snapshot of the library at that address, as the engine does already for its
debugging service. On macOS the system's loader opens the library, elsewhere Dart's ELF loader. An address without a
library keeps the old way.

## The channel

Each part has a block of shared memory with an area for each direction and two semaphores. A step goes like this:

1. Lectern writes the frame's facts and wakes the part.
2. The part works. When it needs an answer from Lectern at once, such as the ground at a place, it writes a request and
   wakes Lectern, which serves it while it waits.
3. The part writes its orders and wakes Lectern, which carries them out in their order.

- Numbers and ids only. Names become ids once, at the start.
- Both sides stay awake for some microseconds and sleep after that, so an idle mod costs nothing.
- The mods of a part run one after the other in the order of the Mods page.
- A part that does not answer in time is ended and its mod gets the state Stopped with the reason. The limit is 250 ms
  for a step of the game and 50 ms for the others. An exception in the mod goes to its log and has the same end when
  it repeats.
- No memory is allocated in a step on Lectern's side.

## The interface

The package `lectern_mod` hides the channel. An author sees classes such as `Game`, `Agent`, `Look` and `Screen`. The
interface has three parts, one for each isolate of Lectern that a mod can join.

### Game

It joins the simulation and is part of recordings, as today's extensions are.

- Facts: the time step, the input, the agents that the mod watches with their places, the camera, the running scene.
- Calls: properties of agents, chores and clips with their times and weights, places of bones, the ground and the cells
  of a scene, sounds, agents of its own, Lua functions of the game.
- Orders: places and poses, chores to start and end, properties, sounds, effects, the camera, values for a screen.
- `save` and `restore` with bytes for snapshots. The mod draws its random numbers from the seed that it gets.

The list is made from the calls of Free Combat, which are about 70 members of the session today.

### Look

It joins the making of a frame's plan. A mod describes passes and Lectern draws them, as it does with its own.

- Facts: the scene, the camera, the lights, the options and the ids of the frame's textures.
- Orders: the values of the surfaces and lamps, passes at the six points of today's `FrameLookPasses` and the grading. A
  pass has a program of the mod's shaders, its textures and targets by id and the bytes of its values.
- The last pass before the display is a pass like the others with the display's facts, which HDR needs.
- A pass that does not change is sent once and kept.

### Screens

- Rows on the settings pages and the values of options, as data.
- Screens as `rfw` files, which the mods of players have already.
- A drawing list for what `rfw` cannot do: images, texts, shapes, meshes and programs with their places, painted by one
  painter of Lectern. The prompts, the reticle and the fight's display need it.

`mods/ui` is moved last. Its screens for the game leave with their art. Lectern's own menus, the setup and the painter
of the list are not a mod and stay.

## On the Mods page

- A row shows "Program" for a compiled mod and "Script" for the others.
- Adding a mod compiles it at once, in about a second. Turning it on needs no restart of Lectern. It takes part from
  the next episode that starts.
- States beside the ones of today: Made for another version of Lectern, with the two numbers, and Does not compile.

### The warning

Adding a compiled mod opens a page of its own before anything is compiled or started:

> **This mod is a program**
>
> It can read, change and delete your files and use the internet, like any program that you install. Lectern cannot
> check or limit what it does. Add it only if you trust the person who made it.
>
> Made by: *author from the mod's file* · Cancel · I Trust It, Add It

- Cancel is chosen when the page opens. The author's line says that the name comes from the mod and is not checked.
- The confirmation belongs to the hash of `program.dill`. A changed file asks again and stays off until then, also one
  that was copied into the mods folder by hand.
- Mods of a release do not ask, nor do updates of them that carry the signature of our release key.
- With Developer Options on, a folder can be marked as the player's own work. It then loads after each change without a
  question.
- The mod's page repeats the first sentence for as long as the mod is installed, and the guide for authors has it too.

## Recordings, saves and reports

- The header of a recording and of a snapshot names each compiled mod with its version and hash. A replay with another
  hash says so.
- A report by F7 lists them too. The saves stay the normal ones, as for all mods.

## Order of work

Each mod stays inside Lectern until its file gives the same result, then its code leaves.

1. The engine's patch, with a proof in Lectern on Linux, macOS and Windows.
2. In prismarine: the start of a program, the compile step, the channel with its limits and tests of its speed inside a
   running game.
3. HDR, the smallest one: the file, the last pass, its settings rows. It proves the whole way from the author's folder
   to a frame.
4. The game part with Free Combat. It is the largest piece. From here on a new version of the fight is one file.
5. The look part with Vibrant Visuals.
6. The Mods page with the states and the warning. It comes before any mod by others can be added.
7. The screens part with `mods/ui`.
8. The guide for authors, a small example mod and signed updates of our mods.

## Checks

- Free Combat as a file plays its recordings bit for bit like the one inside Lectern, on macOS and Linux.
- Vibrant Visuals and HDR as files give the same frames as the built-in ones in the scenes of their capture lists.
- A frame of the horde at 3840 × 2160 on the RTX takes at most 0.2 ms more than today, its slowest 1 % at most 0.5 ms.
- D1 and the corpus run without compiled mods and do not change.
- Lectern goes on after each of these: a mod that throws, one that never answers, one that ends its program, a file of
  another Dart version, a broken file, a full disk.
- No code of a new, a changed or a hand-copied mod runs before the confirmation. A test tries each.
- The executable has no code of a mod. A test looks for the mods' packages in it.

## Limits

- A mod can only do what the interface offers. The rest needs an addition to the interface.
- A crash in native code of a mod ends Lectern, since both share a process. The next start leaves the mod out and says
  so, as it does today after a crash with mods.
- Two mods that change the same thing are not joined. The later one in the order wins.
- An app with Apple's notarization needs an entitlement to load a library that is signed on the player's computer.

## Open

- The licence of `lectern_mod`. Lectern is under the GPL 3. A freer licence for this package lets authors choose their
  own.
- Dart's kernel file holds the core libraries, 4.5 MB in the test. A smaller form is looked for in step 2.
- Windows: Dart's ELF loader there is used by the engine for the app itself. The patch is not tried on it yet.
- The number of passes that Vibrant Visuals changes in each frame and thus the bytes of its orders.
