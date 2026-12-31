# Free Combat as a program

Status: done, all eight steps (2026-12-31). It is step 4 of the
[design of compiled mods](2026-12-30-compiled-mods-design.md) for the mod at 2c692511e of the branch `combat`.

## Result

- The fight fits. One step needs 5 to 7 requests, about 12 KB of facts and up to 17 KB of orders. That is about 0.01
  to 0.02 ms beside the 0.3 to 0.4 ms that the step computes today.
- The cells of the scene have to be in the mod's own memory. As requests, their questions alone would cost 0.24 to 0.7
  ms in one frame of a hundred while the player builds.
- Two changes in `prismarine_programs` come first: a call of the mod while it waits for a request and a time limit
  that does not count Lectern's own work.
- The recordings of today do not cover a fight. They have to be made before anything moves.
- Two of the eight steps need the mod for one person alone. New values and new places in the `.yml` files stay
  possible all the time.

## The counts

Every use of a member outside the mod got a counter in a copy of the code, 1,431 places in 57 of its 83 files. A hand
played four fights without a window on the Mac: the horde of Ep105 without friends (3,222 frames), with friends
(5,238), with friends and a hand that builds (5,401) and the first fight in the street of Ep202 (1,321). The horde had
22 to 26 enemies alive on average and 31 at most. "99 %" is the count that 99 of 100 frames stay below.

| Kind | Uses a frame, horde with friends | 99 % | Form in the interface |
|---|---|---|---|
| Agents: exists, hidden, place, parent | 1,410, of them 218 places | 4,038 | Fact, a table of the watched agents |
| Values of agents, such as the health | 62 | 123 | Fact, a table of watched values |
| Input and way of the mouse | 6 | 10 | Fact |
| Times and ends of chores | 55 | 92 | Fact, a table of watched chores |
| Places of bones | 58 | 104 | Request, one for a list of bones |
| Cells, floors and ways of the scene | 553, building 716 | 1,414, building 2,216 | Library in the mod over cells that are sent once |
| Follow camera | 263 | 758 | Library in the mod |
| Places written | 32 | 65 | Order |
| Weights, times and turns of the body layers | 643 | 862 | Order, a table of layers |
| Values written, such as colour and size | 1.5 | 13, most 111 | Order |
| Shown and hidden | 0.03 | 1, most 34 | Order |
| Chores started | 0.08 | 1, most 8 | Request, the answer is the chore |
| Clips and turns put on a body | 0.1 | 9 | Request, one for a whole body |
| Samples of a clip | 2.5 | 196 | Request, one for a clip, kept by the mod |
| Lua functions of the game scripts called | 0.05 | 1, most 9 | Request |
| Sounds | on events | | Order |
| Model of the screen | 80 | 224 | Library in the mod, its changes as bytes |

- 423 of the 1,410 agent uses are one question of the chore engine, whether an agent belongs to the fight. The engine
  calls the mod for it 42 times a frame and up to 220 times.
- The screen's changes have 239 bytes in the middle and 1,531 at most.
- The Ep202 fight has a quarter of these numbers.

### Calls from Lectern into the mod

| Call today | How often | Form |
|---|---|---|
| Start of the tick, reads the wheel | 1 a frame | Gone, the events of the frame are facts |
| Input step, the fight itself | 1 a frame | The step |
| End of the tick, fills the screen's model | 1 a frame | A second call, "frame" |
| Sounds and loudness | 1 a frame each | Orders |
| Chore engine: does this agent keep its place | 42 a frame | Gone, a set of agents that Lectern keeps |
| A chore was started | 0.15 a frame, nine of ten inside the mod's own step | Gone, a rule by priority for that set |
| 23 functions of the Lua table `FreeCombat` | 0.07 a frame outside the step, 0.09 inside it | Calls with a number for each function |
| New Lua state, save, restore | on events | Calls |

The facts of a step are read after the input and before the scripts, where the fight runs today.

### State in snapshots

61 files write a state. Most of it is numbers, which become the bytes of `save`. The rest are references into the
session: agents, chores, joint turns and the 7 Lua functions. The mod has numbers for them. Lectern writes a table
from these numbers to its objects beside the bytes and reads it back. The snapshot of a fight gets a new version, thus
an older one does not load.

## The cost

The prices are those of the design: 2 µs for an empty call, 0.5 to 1.5 µs for a request.

| | Horde with friends | Building | Ep202 |
|---|---|---|---|
| Every use as a request | 3,339 a frame, 1.7 to 5 ms | 3,774 | 870 |
| Questions to the cells as requests, all else as tables | 129, 99 % 252 | 163, 99 % 485, most 809 | 39 |
| This plan: requests of every step | 6, 99 % 12 | 6, 99 % 12 | 4, 99 % 7 |
| This plan with chores, Lua and new bodies | 6.5, 99 % 26, most 40 | 6.5, 99 % 27, most 49 | 4.4, 99 % 10 |

- The requests of every step are one for the bones of all bodies near each other, about three for hands, hats and arms
  that strike, one that reads the places again after the enemies moved and one for the wrist of the player.
- Facts: about 155 agents with 64 bytes, 60 chores with 32 bytes, 75 values and the input. Together 12 KB.
- Orders: up to 206 layers with 16 bytes, 246 turns with 32 bytes, 73 places with 64 bytes and the screen. Together up
  to 17 KB. The crowd of 56 bodies in the design has tables of this kind and was as fast as the built-in one.
- The step takes 0.29 ms without friends and 0.41 ms with them, 99 % of them below 0.50 and 0.63 ms. This is machine
  code without a window on the Mac. The enemies take 0.16 to 0.25 ms of it and the camera 0.07 to 0.09 ms, in the
  horde.

The rows of a table are read by loops over typed memory. Two rules keep the result the same bit for bit:

1. Lectern carries out the orders so far before it serves a request that reads the scene or runs the game.
2. It fills the facts again after a request that ran the game, since a script can hide an agent or take its health.

## Lectern's part and the mod's part

| Part | Goes to | Reason |
|---|---|---|
| Cutting a scene into cells, its files, the light | Lectern | Needs the game's meshes. Vibrant Visuals uses it too |
| Rays, floors, ways and blocks over the cells | The interface package, compiled into each mod | A call into Lectern for each question is too dear. The cells go over once as the bytes of today's file, 0.2 to 0.6 MB each and up to three of them |
| Follow camera and its easing | The interface package, compiled into each mod | Pure arithmetic whose values the fight reads 263 times a frame |
| Taking the camera, its view and its near plane | Free Combat | Orders for an agent and its values, which the part `Game` has for every agent |
| Clips and joint turns on a body with weight and time | Lectern | The chore engine has them already. A table of layers makes them open to every mod |
| `BodyLayers`, `Gait` | Free Combat | They know swings, stances, dodges and falls. A second mod with walking bodies would show the general part |
| A chore on a part of a body, agents that keep their place | Lectern | A set and a rule in place of two callbacks |
| Fading or hiding an agent with all that hangs on it, light for a thing of a mod | Lectern | Each needs several properties that a mod should not know |
| Walk boxes | Lectern sends the triangles, the questions are in the interface package | Ep202 asks up to 36 times in a frame |
| Crowd, veils, bodies, enemies, friends, blocks, hints | Free Combat | Rules of the fight |

This differs from a service of Lectern in two of the three candidates. The code of `mcsm_space` and of the follow
camera is Lectern's and general, but it runs in the mod.

## The way

Every step ends with a mod that works and with the same fingerprints of the recordings.

| Step | Work | Free Combat for others |
|---|---|---|
| 1 | Recordings of five fights, made by a hand like that of the tests: the horde, the horde with blocks, two of Ep202 and Ep101. The one with the strays ends in the fight, since the hand does not get to them. A tool compares every place, pose and value of all agents, the screen, the sounds and the event log in each frame | Open |
| 2 | prismarine: calls while a request is served, the limit without Lectern's own work | Open |
| 3 | Lectern: the part `Game` over the session, `mcsm_space` split into cutting and questions, the follow camera in the interface package, the set of agents that keep their place | Open |
| 4 | The built-in mod moves to the interface in six groups, one commit each: cells (`space_ground`, `blocks`, `outline`, `siege`), layers (`body`, `foe_arm`, `arms`, `reach`), chores (`idles`, `part_chores`, `stage`, `attack`), watched agents (`veil`, `crowd`, `others`, `bodies`, `foe`), places and values (`shown`, `blast`, `lamp`, `effects`, `clear_way`, `lens` and the small ones), Lua (`combat_state`) | Open but for the files of the group that moves |
| 5 | `GameSession` and `GameAgent` leave the signatures, 42 files with 195 places for the session alone. The state is saved as bytes with the table of references | **Closed** |
| 6 | The mod runs as a part that Lectern makes directly in its own isolate, with the tests on it | **Closed** until its recordings are equal |
| 7 | The mod runs as a file, compiled alone. Both forms are there. Measured on Linux in the horde at 3840 × 2160 against the limit of 0.2 ms | Open, in the new form |
| 8 | The built-in form leaves Lectern when a release has the engine with patch 0057 | Open |

Steps 4 to 6 as they went:

- The scripts came before the cells, since a mod can ask for something in a call of Lectern alone. Steps 5 and 6 were
  one, as only the start of the mod still knew the session after step 4.
- The interface got what the fight needed: the box of a mesh, the pose of a clip, the clip of a line, the place of a
  bone in the skeleton, the folders of the mod and of the episode, the scene of an agent, a light that joins those of a
  scene, a chore that begins anew, the word that the mod moves the camera and a pointer that is free in a menu.
- An agent that another one holds, such as an enemy of Ep105, gets a place that the game rounds. The mod reads the
  places back before it parts the bodies (`readAgents`).
- The recordings are equal in every frame, also with a snapshot after a third. The tick of the horde takes 2.59 ms and
  took 2.51 ms.
- One step makes 2.7 KB of garbage in the street of Ep202 and 4.5 KB in the horde. 1.9 KB of the first come from
  `atan2` and `acos` of `prismarine_math`, whose fix comes with the next pin. Of the 750 bytes that stay, about 560 come
  from the enemies with their events and scripts, 170 from Lectern's side of the calls and 35 from Jesse's attack.

Step 7 as it is:

- The code and its tests are in `mods/combat/program`. Lectern has none of it since step 8, and a debug build plays the
  game's own fights.
- The program runs only while the mod is on, as one of a mod that the player added does.
- The six recordings were equal in every frame in both forms, the program in the JIT.
- Measured on Linux on the RTX (89b4ea251) against the limit of 0.2 ms. All 30 frames and event logs of the six
  recordings at 3840 × 2160 are the same in both forms, byte by byte. In the horde a tick of the program takes as long
  as one inside Lectern in the median (+0.00 ms) and 0.09 ms more at 99 %. The mods' part of it takes 0.02 ms more.
- A snapshot of the mod at dc9b24dba in the middle of the horde is refused, as its section has another version. The
  recording then plays from its start. The saves of a player are the game's own and hold nothing of the mod.

From step 5 to the end of step 6 nobody else changes the mod's Dart code. Branches with new fights are merged before
step 5 or written again in the new form after step 6. The `.yml` files are free in every step. The files of a group in
step 4 change only for one commit.

## What does not fit

1. **Scripts call the mod while the mod waits for them.** A hit starts a Lua function in the middle of the step. It
   calls `Points`, `Goal`, `Foe` and `Flinch` of the mod before it returns, 391 times in the 5,238 frames. The blow of
   an enemy does the same with three others, 64 times. `prismarine_programs` allows such calls since 93b8e47, up to
   eight inside one another. Waiting with the hits until the end of the step would change the fights.
2. **The time limit counts Lectern's own work.** One step took 295 to 324 ms in every run with friends. It is the
   chore of the first line that a friend says, while the later lines took 1 ms at most. The limit is 250 ms and would
   end the mod. The clock stops now while Lectern serves a request. The slow start itself is in today's mod too. Its
   cause is not looked into. A run in the app, which loads some things ahead, is not measured.
3. **The fight's screen.** Its 1,097 lines draw with Flutter. The model can be the mod's, the widgets stay in Lectern
   until step 7 of the design has its drawing list. Until then a new sign on the screen needs a new Lectern.
4. **More than calculated.** The tables of the part `Game` cost 0.03 ms a frame in a load like the horde's and not 0.01
   to 0.02 ms. It is measured with a small mod, not with the fight.
5. **Garbage.** It is dearer in a program and the step's own is not measured. Step 6 measures it.
6. **Walk boxes that a script blocks.** Ep202 has no space of its own for a moment at the start of a fight, and the fight
   then stands on the walk boxes. The game can block a triangle meanwhile, which the fight sees at once today.
   `Game.walkPlaces` gives the triangles as they are when the mod asks. The first group of step 4 changes this: the
   byte of each triangle that says whether it is usable goes into the shared memory, and Lectern fills it with the other
   facts before each call and after each script. The corners stay a copy. A test blocks a triangle in the middle of a
   frame and compares both forms.
7. **Lua stays Lua.** The 1,311 lines of scripts keep running in the game's Lua state. They are files of the mod
   already.

## The tests

41 test files, 7 more are helpers.

| Tests | Files | After the move |
|---|---|---|
| Rules and values alone: arms, bomb, feet, gait, hints, jump, parry, place, pretend, pull, reach, space_ground, stamina, sword, values, waves | 16 | Run as they are. All 66 cases passed without game data. `place` and `space_ground` get another import |
| Clips of the game's data without a session: steps | 1 | Runs over the request for samples of a clip, made directly |
| A session of the game: the other files with `_data` | 24 | Need the game. They run in one isolate with a part made directly, which gives them the `Fight` as today |

- 22 of the 24 use agents or the engine directly, in about 130 places. These change from the fight's agent to the
  session's agent by its number, mostly in the helpers.
- These tests cannot reach into the compiled file. The recordings check that one, with a snapshot in the middle of the
  horde.
- The screen's test is one of Lectern's (`fight_screen_test.dart`), as it needs Flutter.

## How sure this is

- Measured on the Mac without a window: all counts, the sizes of the screen's changes, the step times, the calls
  inside a request. The same hand gave the same places of all bodies bit for bit in three runs, as machine code and in
  the JIT.
- The five recordings in `Lectern-combat/starts` were replayed. Only the fourth reaches a fight, for its last half
  second.
- Calculated, not measured: the requests of the plan from the counts, the bytes of the tables, their time from the
  prices of the design.
- Read from the code: the forms, the groups of files, the snapshot's references.
- Not checked: the other fights of the episodes, hands with a pad, the size of the saved state, Linux and Windows.
