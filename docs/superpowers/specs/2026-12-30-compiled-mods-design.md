# Compiled mods

Status: design (2026-12-30). The way is measured with plain Dart and inside Lectern on Linux, the engine's patch is in
work. It answers the goal "Mods not compiled into the player" in [goals](../../memory/goals.md) and takes over the
experiment with Dart modules of the [design of the player scripts](2026-12-22-player-scripts-design.md).

## Goal

A mod with Dart code is a file beside Lectern. It is compiled alone when Lectern loads it, runs as machine code and
works with Lectern through an interface. Free Combat, Vibrant Visuals and HDR leave the executable. Others can write
such mods.

## Decisions

1. Lectern is never compiled again on a player's computer, and its code is not stored there (the owner, 2026-12-30).
2. A mod is compiled on load, by patches to the engine where they are needed (the owner, 2026-12-30).
3. Our mods move out, HDR and Vibrant Visuals too (the owner, 2026-12-30). The game's interface in `mods/ui` stays in
   Lectern, since it grew into an essential system (the owner, 2026-12-31).
4. Such a mod can do anything that a program can do. The owner accepts that and wants a clear warning (2026-12-30). Lua
   stays the safe way for mods by strangers.
5. A mod is a program of its own in Lectern's process and not a part of Lectern's program. The next section gives the
   reason.
6. The parts that know nothing of our games go into prismarine: the engine's patch, the start of a mod's program, its
   compile step and the channel. The interface and the Mods page stay in Lectern.
7. `lectern_mod` is under the MIT licence and Lectern stays under the GPL 3 (the owner, 2026-12-30). The author of a mod
   chooses its licence. The package therefore uses no other package of Lectern.
8. Lectern's own thread runs the step of a mod. It leaves Lectern's isolate, enters the one of the mod, calls the step
   and goes back. The measured table gives the reason.

## Measured

The test is the step of a crowd of 56 enemies, written like the one of Free Combat. The first table is from the
workstation with other work beside it. It compares the ways to run code of a mod at all.

| Way | A frame | Load |
|---|---|---|
| Compiled into the host, as today | 21 to 36 µs | |
| Dart's dynamic modules | 2,700 to 2,900 µs | 0.2 ms |
| A program of its own over shared memory | 36 to 37 µs | 1.6 to 3.5 ms |

- Dart's dynamic modules fit the task in all but their speed. A module is compiled against a file that has only the
  opened interfaces, and it can extend the host's classes. The VM interprets it, 80 to 140 times slower than machine
  code. The VM of Dart 3.13.5 has no compiler for its bytecode.

The second table compares the ways to call such a program. It was measured inside Lectern on Linux in the horde, at a
load of 8 to 14. Every way ran in every one of the 1,000 frames and all gave the same bits.

| Way | Median | Slowest 1 % from | Slowest |
|---|---|---|---|
| Built in | 41 µs | 57 µs | 453 µs |
| The program on a thread of its own, with semaphores | 64 µs | 975 µs | 3,676 µs |
| The program on the caller's thread, with Dart alone | 60 µs | 149 µs | 279 µs |
| The program on the caller's thread, by a small native call | 40 µs | 68 µs | 191 µs |

- An empty step by the native call takes 2 µs, its slowest 1 % from 18 µs. The time on a thread of its own went into
  waking that thread. The same holds on the Mac and with plain Dart.
- On macOS the same test in a copy of Lectern gave 22, 46 and 103 µs built in, 20, 55 and 318 µs by the native call and
  41, 139 and 758 µs on a thread of its own. It ran in the scene of the horde without the fight. The fight on macOS
  comes with Free Combat itself.
- These are from a Mac under load, with plain Dart. A request in the middle of a step takes about 1 µs, 100 of them 31
  to 64 µs. An endless loop, one that allocates without end and one that never stops asking each ended within 6 ms of
  the order to stop, and Lectern's thread went on in its own isolate.
- Garbage costs more in a program than in Lectern. With 256 KB in each of 1,000 steps inside Lectern on Linux the
  slowest 1 % began at 272 µs built in and at 695 µs in the program, the slowest took 1.2 and 3.0 ms. With plain Dart
  there it began at 0.7 and 1.5 ms built in and at 2.3 and 2.1 ms in the program. The cause is not looked into. A mod
  therefore keeps its storage and makes no garbage in a step, as Lectern does.
- The package of prismarine with the final patch, in the horde on Linux, took 43, 84 and 181 µs for the crowd built in
  and 45, 97 and 998 µs in the program.
- `gen_snapshot` compiles a small program in 0.7 s to 620 to 920 KB. The compiler has 5.5 MB on Linux.
- The whole game logic of the horde takes about 1.1 ms a frame. Free Combat is a part of that.

## A mod's file

```
combat/
  metadata.yml
  program/              the author's Dart code and shaders, not a part of the finished mod
  program.dill          the mod's code for every system, made by its author
  shaders/              its programs as precompiled bundles (optional)
  screens/              its pages (optional)
  fights/, s1/, options.yml, *.lua …          as in every mod
```

```yaml
program: {api: 1, dart: 3.13.5}
```

- `mcsm mods build` makes `program.dill` from `program/lib/main.dart` and its packages, and `shaders/` for Metal and
  Vulkan from `program/shaders/`. The file is Dart's kernel, the same for every system and CPU. A small program has 1.3
  MB without its source texts, 0.7 MB compressed. It holds no path of the author's computer.
- The author needs Dart 3.13.5, our package `lectern_mod` and Lectern. The tool is a part of Lectern, which also brings
  the kernel file of the libraries of Dart and Flutter that fits its engine. This file has 10.4 MB, 3.3 MB compressed.
  It holds nothing of Lectern. The compiler beside it has 15.2 MB for both CPUs of a Mac, 4.4 MB compressed.
- `api` is the number of the interface, `dart` the version that the file was made with. Kernel files belong to one
  version of Dart. When Lectern moves to a new Dart, authors build their mods again. The page says so then.

## Loading

1. Lectern hashes `program.dill`. A library of that hash and of its own engine in `<data folder>/programs/` is used
   again.
2. Otherwise it runs `gen_snapshot`, which the release carries, as a child in the background. It writes an ELF file for
   Linux and Windows and a Mach-O library with an ad hoc signature for macOS. The library is written under another
   name and renamed when it is complete, since macOS ends a process that loads a library written over an older one.
   On macOS it is then loaded once, since the first load of a new library takes 50 to 180 ms there.
3. `Isolate.spawnUri` starts the library as an isolate group of its own, with its own heap. A pause of the mod's garbage
   collector does not stop Lectern.
4. The mod's `main` gets the address of its channel, checks the interface's number and makes one isolate for each part.
   `main` keeps its event loop on a thread of its own, for files, timers and other work that takes longer than a
   step. The isolate of a part has no event loop. Lectern calls it and nothing else runs in it.

Our own mods are files of a release with a library that the release job has compiled. Nobody waits for them. A newer
version can take their place ([updates of our mods](2026-12-30-updates-of-mods.md)). A folder with the name of one of
them in the player's mods folder counts for nothing.

### The engine's patch

Flutter's callback for `Isolate.spawnUri` takes a `file://` address and starts the new group with the snapshot of the
app itself. Patch 0057 gives the group the snapshot of the library at that address, as the engine does already for its
debugging service. On macOS the system's loader opens the library, elsewhere Dart's ELF loader. An address without a
file keeps the old way, which is a second run of Lectern's own `main`. The patch has a feature bit. Lectern starts a
mod only when the engine has it and says so otherwise, in the log and on the mod's row.

### Without a compiled library

- A debug build of Lectern starts no mods from files. It says so in the same two places.
- The headless tools run in Dart's JIT and take the mod as a second kernel file of about 30 KB, which `mcsm mods build`
  writes beside `program.dill`. The JIT does not take `program.dill`. It has no time limits there.
- The tests of a mod make its parts in their own isolate from the constructor. The memory and the calls are the same.

## The end of Lectern

Dart waits without end at its shutdown for the isolate of a part, which does not get the order to end. The engine
shuts Dart down when the window closes. Measured on macOS with a small Flutter app, which hung with a live part and
ended after 2 s without one. `exit` ends the process at once. Lectern therefore ends itself by `quitPlayer` in
`onExitRequested` in place of the answer `AppExitResponse.exit`. An engine that still shuts down with a live part logs
one line with the part.

## The channel

Each part has a block of shared memory with an area for each direction and one for requests. A step goes like this:

1. Lectern writes the frame's facts and calls the part. The call leaves Lectern's isolate, enters the one of the part
   on the same thread and runs its step there.
2. The part works. When it needs an answer from Lectern at once, such as the ground at a place, it writes a request and
   calls back. The same thread enters Lectern's isolate, serves the request and returns into the step.
3. The part writes its orders and returns. Lectern carries them out in their order.

The call and the call back are one native function of a few lines in the package of prismarine. It uses
`Dart_ExitIsolate` and `Dart_EnterIsolate` of Dart's public native interface, so the engine needs no more exports.

- Numbers and ids only. Names become ids once, at the start.
- A step is plain code. It has no futures and no timers, since its isolate has no event loop. Both work in `main`.
- An idle mod costs nothing but a watcher, which looks at the running parts some times in a second.
- The mods of a part run one after the other in the order of the Mods page.
- An exception does not cross the border. Its text and its stack go to the mod's log. The orders before a throw stay in
  the part `Game` and are dropped in the part `Player`. The part is ended when it repeats. An exception of Lectern
  inside a request reaches the mod as a failed request with that text.
- A part that does not answer in time is ended and its mod gets the state Stopped with the reason. The limit is 250 ms
  for a step of the game and 50 ms for the others. The watcher is an isolate of Lectern on another thread. It sends
  the part Dart's order to stop, which a loop of Dart code obeys at its next turn.
- No memory is allocated in a step on Lectern's side.
- Lectern can call the part while it serves a request of it, as a script does that the mod started. Up to eight calls
  run inside one another. The time in which Lectern serves a request does not count for the limit.
- A step is call 0 of a part. Other calls have numbers, such as the save and the restore of a state, a change of the
  options and the start and end of a scene. Each can have its own time limit.
- An area grows between two calls. A mod can make room in its output during every call but a step, as for a state to
  save.
- Each isolate that needs a part makes one, with a state and memory of its own. Two simulations have two parts of a mod.
  One can leave without the other. A part that is ended ends the whole mod.

## The interface

The package `lectern_mod` hides the channel. An author sees classes such as `Game`, `Agent`, `Look` and `Screen`. The
interface has three parts, one for each isolate of Lectern that a mod can join. The first one that exists is `Player`,
which HDR needs.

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
- A pass that does not change is sent once and kept.

### Player

It joins the isolate that draws the window. A mod has one of it beside the game and it goes on while no episode runs.

- Facts: the player's options, the display with its range, the inputs on the mod's pages.
- Rows on the settings pages and the values of options, as data.
- The last pass of a frame before the display: whether the mod draws it, its program and the bytes of its values. This
  pass is drawn in the window's isolate and not where the plan is made. In the part Look a mod such as HDR would need
  its state twice, once for its rows and once for the pass.
- Orders: an option to set, a page to open or to close, the range that the window shows.
- Lectern keeps the calls to the runner's display bridge, since a mod has no channels of Flutter. It also writes the EXR
  file of a captured frame beyond white, for every mod with such a pass.
- Pages as `rfw` files, which the mods of players have already.
- A drawing list for what `rfw` cannot do: images, texts, shapes, meshes and programs with their places, painted by one
  painter of Lectern. The prompts, the reticle and the fight's display need it.

`mods/ui` stays in Lectern ([plan](2026-12-30-interface-as-a-program.md)). A mod replaces single screens of it, by a
file in rfw's format or by a drawing of its program.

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
   to a frame. Lectern's own end by `quitPlayer` belongs to this step, with its check. The built-in HDR leaves the app
   only when the engine release with the patch is in use, since no other engine starts the mod.
4. The game part with Free Combat. It is the largest piece. From here on a new version of the fight is one file.
5. The look part with Vibrant Visuals ([plan](2026-12-30-vibrant-as-a-program.md)).
6. The Mods page with the states and the warning. It comes before any mod by others can be added.
7. The screens part: the drawing for programs and ten screens of the game that a mod can replace, by the
   [plan](2026-12-30-interface-as-a-program.md). `mods/ui` stays in Lectern.
8. The guide for authors, a small example mod and [signed updates of our mods](2026-12-30-updates-of-mods.md).

## Checks

- Free Combat as a file plays its recordings bit for bit like the one inside Lectern, on macOS and Linux.
- Vibrant Visuals and HDR as files give the same frames as the built-in ones in the scenes of their capture lists.
- A frame of the horde at 3840 × 2160 on the RTX takes at most 0.2 ms more than today, its slowest 1 % too.
- D1 and the corpus run without compiled mods and do not change.
- Lectern goes on after each of these: a mod that throws, one that throws inside a request, an endless loop, one that
  allocates without end, one that never stops asking, one that ends its program, a file of another Dart version, a
  broken file, a full disk.
- Lectern's process is gone within 3 s with a mod's part alive in the middle of a scene, after each of a closed window,
  Cmd+Q or Alt+F4, Quit in the menu and the request of a logout where it can be tried, on macOS, Linux and Windows. A
  case that Lectern cannot close itself brings back the question of a patch in the Dart VM.
- No code of a new, a changed or a hand-copied mod runs before the confirmation. A test tries each.
- The executable has no code of a mod. A test looks for the mods' packages in it.

## Limits

- A mod can only do what the interface offers. The rest needs an addition to the interface.
- A crash in native code of a mod ends Lectern, since both share a process. The next start leaves the mod out and says
  so, as it does today after a crash with mods.
- Nothing can end a mod that hangs in native code, such as a call of the system that does not return, since it holds
  Lectern's thread. Lectern hangs with it. The next start leaves the mod out, as after a crash.
- The memory of a mod has no limit of its own. One that hoards memory in a loop reached 290 MB before the watcher ended
  it.
- Two mods that change the same thing are not joined. The later one in the order wins.
- An app with Apple's notarization needs an entitlement to load a library that is signed on the player's computer.

## Open

- The isolate of a part is made and ended through `NativeCallable.isolateGroupBound`, which Dart 3.13 documents as
  experimental. A step does not use it. `Isolate.create`, `Isolate.runSync` and `Isolate.shutdownSync` are new in 3.13
  and not marked. If the callable went away, the patch of the engine would export two functions for the same work,
  over the VM's `Dart_CreateIsolateInGroup` and `Dart_ShutdownIsolate`.
- Windows: Dart's ELF loader there is used by the engine for the app itself. The patch is not tried on it yet.
