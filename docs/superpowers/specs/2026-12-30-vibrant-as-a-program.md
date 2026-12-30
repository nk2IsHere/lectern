# Vibrant Visuals as a program

Status: plan (2026-12-30), steps 1 to 6 are done. It is step 5 of the
[design of compiled mods](2026-12-30-compiled-mods-design.md) for the mod at da84323fc of the branch `compiled-mods`.

## Result

- The look fits, without a new engine release. Patch 0056 (pipeline states made ahead) and patch 0057 (programs in a
  process) are both in prismarine20.
- The mod holds no GPU object today. It describes its passes in the build isolate and Lectern's renderer runs them. The
  program keeps this split and writes the description into shared memory.
- The move adds about 25 µs a frame on the CPU, the sum of two measured prices. The mod's own work is 19 to 33 µs
  a frame today. The GPU gets the same passes.
- A player's computer needs no shader compiler for it. The mod's file carries the 31 shaders for Metal and Vulkan,
  332 KB together. They take 12 s to compile on the author's Mac.
- The editor is the hard part. Its 3,382 lines are Flutter, which a program cannot draw with. It becomes a panel that
  Lectern draws from a list of fields. Until then it stays in Lectern and the mod's file works beside it.
- `edits.yml`, the options and the files of the moods keep their places, their keys and their form.

## The ties

Both packages of the mod have 85 and 23 tests. The look's own package uses `mcsm_look`, `mcsm_paths`, `mcsm_space`,
`prismarine_frame`, `prismarine_gi` and `prismarine_assets`. The package of the screens adds Flutter, `mcsm_ui` and
`mcsm_look_scene`.

| Tie | Kind | How often | Form in the interface |
|---|---|---|---|
| Camera, size, time step, cuts, exposure | Values | Every frame | Fact |
| Lights of the scene, up to 128 with 64 bytes, fog, the colours of the sun and the sky | Values | Every frame | Fact |
| Textures of the frame, 14 roles such as the depth or the shadow maps | Ids | 19 to 22 read a frame | Fact, a number for each role |
| Targets, volumes, storage textures, buffers | Description | 43 to 46 calls a frame | Order, sent again at a change of size |
| Draws, instanced draws, dispatches | Description | 22 to 24 a frame, about 50 at most | Order, a row for each pass |
| Blocks of values for the shaders | Values | 6 to 8 a frame, about 10 KB, most 110 KB | Order, bytes |
| Cells and probes of the bounce light | Values | Once per scene, some MB | Order, an address with a length |
| Values of the surfaces by texture | Values | 63 to 1,652 questions a frame, most 6,840 | Order, one table for all scenes |
| Light, baked light, sky and grading of a scene | Values | At a change | Order |
| Agents and their places, for the cases of a scene and for the cells | Values | At a cut and once per scene | Request |
| Meshes and textures of the scene, for the cells | Files | Once per scene | Request, read by an isolate of Lectern |
| Pipeline states made ahead, 289 KB of numbers | Description | Once per change of the options | Order of the part `Player` |
| Rows in the settings, presets | Values | At a change | Rows of the part `Player`, as HDR has them |
| Editor: fields, colour pad, clock, sun pad, jumps, clipboard | Flutter | While it is open | A new panel of Lectern, see below |

The counts come from 600 frames in each of three scenes without a window at 1920 × 1080: BeaconTown and
OrderHallTreasureRoom201 of Ep201, JungleFortressNight of Ep105. Every option of the look was at its default.

| | BeaconTown | JungleFortressNight | OrderHallTreasureRoom201 |
|---|---|---|---|
| Draws, instanced draws, dispatches (median) | 14, 0, 8 | 14, 2, 8 | 14, 1, 8 |
| Dispatches, 99 % | 36 | 36 | 9 |
| All passes of the frame's plan (median) | 97 | 43 | 124 |
| Textures, blocks and images bound (median, most) | 74, 268 | 85, 279 | 78, 272 |
| Bytes in blocks (median, most) | 9,328, 110,032 | 9,776, 110,480 | 9,568, 110,272 |
| Questions for surface values (mean, most) | 260, 6,840 | 1,652, 4,110 | 63, 1,293 |

The many dispatches and the large blocks come at the start of a scene, where the bounce light settles.

### Calls from Lectern into the mod

| Call today | When |
|---|---|
| `beforeFrame` | Every frame, before the plan. Chooses the mood, the shot and the case |
| `beforeOpaque` | Every frame with a light. Updates the bounce light |
| `afterOpaque` | Every frame with a light. Fog, air, weather |
| `beforePost` | Every frame. Exposure and bloom |
| `compose` | Every frame. The last pass of the scene |
| `optionsChanged`, `beforeScene` | At a change of the options and before a scene opens |

Three isolates run these hooks today: the one that builds the game's frames, the one of the main menu and that of a
simulation. Each of them gets a part of its own, as each has its own state today.

Lectern mentions the mod in a few more places: the key F4 with its text, one text of the settings, the list of mods in
the installer, the build hook and the assets of the app. The tools `pipeline_states.dart` and `bounce_boxes.dart` write
files of the mod. The tools go on with the mod's packages as a dependency of the tools alone.

## Two ways for the passes

| | (a) Lectern runs a description | (b) The mod records its passes |
|---|---|---|
| Today's code | Is this already, `LookInputs` is the list of allowed calls | Would be new on both sides |
| GPU objects | Stay in Lectern | The mod needs the device, textures of the frame and its own pipelines |
| Isolates | The mod's part joins the build isolate | Flutter GPU works in the window's isolate. The recording would move there, onto the thread that has the least time |
| Engine | No change | A new release. Flutter GPU objects cannot cross into another isolate group |
| A mistake of the mod | Lectern refuses a row and draws the scene without it | A wrong barrier or a lost texture can end the process |
| Limit | A new kind of pass needs a new Lectern | None |

I would build (a). Its limit is small in practice. The look uses three kinds of passes with six kinds of bindings and
has not needed another one for its fog, its bloom and its bounce light.

The interface gets a part `Look`. Its class for the frame has the methods of `LookInputs` under the same words, thus
most of the mod's code changes only its imports. Each method writes a row. Lectern reads the rows after each of the
calls, compares them with those of the last frame and calls today's `LookInputs`. A pass whose row is the same keeps
its objects.

Surface values do not become calls. `materials.yml` is a list of 104 entries with patterns and values. The mod reads
the file and sends the entries once. Lectern matches the textures itself, as `MaterialTable` does today. A number for
the table's version takes the place of today's new object, with which the look asks the builders to read it again.

## Shaders

| | |
|---|---|
| Shaders of the look | 31, 86 KB of GLSL, with 7 shared files from `prismarine_gi` |
| Compiled for Metal | 220 KB |
| Compiled for Vulkan | 112 KB |
| Time for Metal | 8.5 to 9.0 s |
| Time for Vulkan | 3.0 to 3.4 s |
| Time for both | 11.8 to 13.7 s |
| `impellerc` for the Mac | 11.6 MB, 3.4 MB compressed |

Three runs on the Mac with four jobs and without a cache. The sizes of `impellerc` for Linux and Windows are not looked
at.

- The author compiles. `mcsm mods build` does it already for HDR's one shader and puts both forms into the mod's file.
  It needs one addition: a key for shared shader files of a package, as `prismarine.yaml` has with `includes`.
- The player needs neither `impellerc` nor Xcode. The graphics driver compiles the finished form at the first draw,
  which the list of pipeline states does ahead of play. This is the same as today.
- On Metal the file has a finished library only when it was built on a Mac with Xcode. Built elsewhere it carries
  source text and macOS compiles it when the mod loads. The release builds our mods on a Mac.
- `FramePrograms` loads a mod's shaders from its folder since HDR. They get the mod's id in front, `vibrant:…`. The list
  of pipeline states gets the same prefix when it is read.

## The cost

CPU time of the hooks in machine code on the Mac, 1,200 frames each, in µs. The first three rows are medians. The Mac
was quiet at the start. After the last run another agent's program was at work, and I do not know when it had begun. A
repeat of BeaconTown at the end gave 29 µs for all hooks and 1,825 µs for the plan.

| | BeaconTown | JungleFortressNight | OrderHallTreasureRoom201 |
|---|---|---|---|
| `beforeOpaque` | 12 | 5 | 10 |
| `afterOpaque` | 7 | 4 | 5 |
| `beforePost` | 11 | 9 | 12 |
| All hooks, median | 33 | 19 | 29 |
| All hooks, 99 % | 203 | 155 | 94 |
| Slowest frame, the start of the scene | 12,783 | 16,336 | 12,237 |
| The whole plan with the look, median | 2,020 | 4,352 | 1,048 |
| The whole plan without it, median | 1,714 | 1,964 | 941 |

What the program adds in each frame:

| | µs |
|---|---|
| Five calls, 1.3 to 2 µs each | 7 to 10 |
| 25 passes with 8 blocks of 1,280 bytes and the facts, written, read and carried out, measured with step 4 | 16 |
| Sum | 23 to 26 |

- The mod's garbage in a program is not measured. It is dearer there than in Lectern. The hooks make little of it in a
  steady frame, since their lists are kept.
- The GPU gets the same passes, shaders and values. This is read from the code and not measured.
- The start of a scene takes 12 to 16 ms in the mod, nearly all of it in `beforeFrame`, which reads the look's files.
  The design has a limit of 50 ms for parts other than the game. A slow computer could reach it. `Look` gets 250 ms
  and the files are read when the part starts, not in its first frame.
- The look costs 2.4 ms a frame in JungleFortressNight. Only 0.02 ms of it are in the hooks. The rest is in Lectern's
  own builders, which the move does not change. I did not look for the cause.

### Measured after step 7

The program was compared with the same code inside Lectern on the RTX 4060 Ti at 3840 × 2160, six scenes with the
default options and with all at high, three rounds. The GPU takes the same time, at most 0.01 ms more. Building the
plan of a frame takes -0.05 to 0.14 ms more in five scenes. In Beacon Town it takes 0.21 and 0.24 ms more, 4.47 against
4.68 ms and 4.74 against 4.97, and the median gap between frames goes from 8.34 to 8.40 ms.

No work is done twice there. Over the same frames of that route on an M2 Pro without a GPU, a frame takes 27.2 million
instructions in both forms, and Lectern's own part differs by less than 0.2 %. Each frame has five calls into the mod.
Lectern asks for the surfaces again in 3 of 1,000 frames. The facts are 17 KB, written before each of four calls, of
which the 125 lamps are 16 KB. The answers have about 14 KB of blocks, of which nearly all have new values, since the
bounce light of that scene does not rest. The calls take about 30 µs more than inside. The rest is time without
instructions, thus probably memory that has left the processor's caches after a call into the other program. That cause
is not proven. Writing the facts once a frame would save about 10 µs and is not done.

## The bounce light's cells

The mod cuts each scene into cells in an isolate of its own and keeps the result in `cache/bounce`, up to 1 GB. A part
has no event loop and cannot wait for the answer of an isolate. A probe on the Mac shows the way: the part starts the
isolate, which writes its result into plain memory and sets a mark. The part looks at the mark in each step.

- Starting it took 7 to 104 µs. The result was there in all three runs and the program ended cleanly.
- A step waited up to 5.4 ms while that isolate made garbage as fast as it could. Both share one heap. Today this heap
  is Lectern's, where such a pause stops the window too. In a program it stops only the frame's plan.
- Not tried without a compiled library and on other systems.

Lectern reads the meshes and textures. The plan first had this reading as a library in the mod. It cannot be one: the
reader of our archives and the decoder of BC7 textures are native libraries, which a program compiled alone does not
have. An isolate of Lectern now reads the scene once the mod's isolate finds no file with its cells. It gives triangles,
small textures and the places of the agents as plain data. The mod's file therefore does not depend on the form of our
converted data. The cells of Free Combat stay a service of Lectern as planned. They are another grid with other content.

The files in the cache keep their form and their keys. Nobody has to compute the cells again.

## The editor and what belongs to the owner

| Data | Where | After the move |
|---|---|---|
| Edits | `vibrant/edits.yml` in the data folder | Same path and form. The mod gets the path from Lectern |
| Options | `Render - Look`, the keys `Vibrant - …`, `Render - Scale` | Same keys in the player's options |
| Presets | Computed from the options | The same code in the mod's part `Player` |
| Moods, scenes, materials | `mods/vibrant/look` | Same files, in the mod's folder |

1. A test reads the owner's `edits.yml` from a copy, changes a value, undoes it and compares the text. It runs on both
   forms of the mod before the built-in one goes.
2. Lectern copies `edits.yml` once to `edits.before-program.yml` before the program writes to it for the first time.
3. An option of a mod that is missing or not confirmed yet stays in the options. The game shows its original look until
   the mod runs. A test checks that nothing removes the key.
4. A release that takes the look out of Lectern has to bring the mod's file. Else the look of everybody who uses it
   would be off after the update.

The editor moves in two parts. Its data moves into the part `Player`: the 1,364 lines of fields, topics and weather, the
246 lines that write the edits and the reading of the layers. Lectern gets a general panel for tools of mods. It draws
five kinds of fields (number, colour, switch, choice, direction) and three special rows (scale, warmth, clock with the
sun's pad), which the editor has today as 920 lines of widgets. The mod sends the fields as data, as with its settings
rows. The panel sends changes back, with the scene, the shot, the hold and the jumps as facts.

Two things have to be kept in it: the comparison with hidden edits and the undo of 200 steps. Both are in the part of
the data.

One fault of today showed up on the way. The editor asks a static variable which case of a scene is on. The look sets it
in another isolate, thus the editor finds nothing there and offers a new shot instead. This is read from the code and not
tried. In the interface the case becomes a value that the part `Look` writes and Lectern hands to the part `Player`.

## The way

Every step ends with a look that works. The check of steps 2 to 6 needs no GPU: a tool writes the whole plan of a frame,
every pass with its shaders, targets, bindings and bytes, as one number per frame. Equal numbers mean equal work for the
GPU.

| Step | Work | Check | The mod for others |
|---|---|---|---|
| 1 | The tool for the plans (`look_plans.dart`), over the first entry of each script in the debug menus of all episodes, with the bounce light computed at once. The test with a copy of `edits.yml` | Two runs are equal | Open |
| 2 | The classes of the values and the matching of materials move into `lectern_mod`, which both sides use | Plans equal | Open but `material_table.dart` |
| 3 | `mcsm mods build`: shared shader files | The shaders are equal byte for byte to the cooked ones | Open |
| 4 | `lectern_mod`: the part `Look` with its facts, orders and the reader in Lectern. A mod's shader gets its name in Lectern there. A small test look with one pass of each kind | Tests, 25 passes add 16 µs on the Mac without the price of the calls | Open |
| 5 | The mod's Dart code changes to the interface. The part runs directly in Lectern's isolate, with the bounce light's cells through plain memory | Plans equal in all scenes | **Closed** for the Dart files of `mcsm_vibrant_mod` |
| 6 | Settings, presets and pipeline states move into the part `Player` | The rows are equal to today's. All states are made before play | Closed for `vibrant_settings.dart` and `vibrant_states.dart` |
| 7 | The mod as a file, compiled alone, beside the built-in form. The editor still belongs to Lectern | Plans equal. Frames equal on Linux and the Mac. Time at 3840 × 2160 on the RTX within 0.2 ms | Open, in the new form |
| 8 | The panel for tools and the editor's data in the mod | The owner tries it beside the old one. The test with the copy of `edits.yml` | **Closed** for `mcsm_vibrant_mod_screens` |
| 9 | The built-in form leaves Lectern, together with its entries in `prismarine.yaml` and the app's assets | The executable has no code of the mod | Open |

The `.yml` files of the look and the shaders' GLSL are free in every step. From step 5 on a new shader binding needs the
mod's new form. 317 commits have changed the folder of the mod since 20 December, thus steps 5 and 8 need a quiet moment
in the work on the look.

Step 7 can go to players before step 8. The mod's file then draws and Lectern still has the old editor with its readers
of the values. A change to the form of `edits.yml` is not allowed between the two steps.

## HDR and Vibrant Visuals together

Both are files of their own and do not know each other.

1. HDR tells Lectern the range of the window. Lectern hands it to every look as a fact, which is `extendedRange` today.
2. Vibrant Visuals leaves light above white in the frame when that fact is set. Lectern's grading keeps it.
3. HDR draws its last pass in the window's isolate over the finished frame.

The order needs no rule, since the two parts join different places. Only one look can be on, as the option holds one id.
A test runs the four combinations of both mods and compares the frames with those of the built-in forms.

## The engine

No new release is needed. The parts of it that the move uses:

| Need | Where |
|---|---|
| Starting a program inside Lectern | Patch 0057, in prismarine20 |
| Pipeline states ahead of play | Patch 0056, since prismarine19 |
| Shaders from a file | `ShaderLibrary.fromBytes`, in use for HDR |
| `gen_snapshot` on the player's computer | In the engine's archive, in use for HDR |

A change in prismarine is not needed either. A helper for the memory between a part and its own isolate could go into
`prismarine_programs` later. The probe works without it.

## How sure this is

| | |
|---|---|
| Measured | The counts of passes, bindings, bytes and questions. The time of the hooks and of the plan. The price of the passes over the border. The time and size of the shaders. A part with an isolate of its own. The price of a call, from the design |
| Read from the code | That no GPU object is in the mod, the hooks and their isolates, the settings and the editor, the fault with the cases, the loading of shaders, equal work on the GPU |
| Not checked | Anything with a window or a GPU. Linux and Windows. The first scene of a program on a slow computer. The mod's garbage in a program. The start without a compiled library with an isolate of the part. Whether some code removes unknown options |
