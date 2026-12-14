# A change-driven S1 build

S1's frame plan is built on the build isolate by `LookPasses`. A census of the whole game on the RTX 4060 Ti at 4K
puts S1's build at 16 % of all frame time lost past 8.33 ms, slow at the median in the heavy scenes and not only in
spikes: Ep106's mansion interior at 10.8 ms at the median and 51 to 77 ms at the 99th percentile. This design makes
the builder redo only the work of agents whose inputs changed, as the
[S2 design](2026-12-14-change-driven-build-design.md) does for `EffectPasses`. It uses the same agent numbers and
versions of the frame source, the same agent memos by number (`AgentMemo`) and the same key marks. The plans, the
frames and the event logs stay byte-identical.

## Survey

The builder headless over the census windows (`route_plan --codec --native` from a snapshot 13 s before each window,
every frame built, 1920 × 1080 on the M2 Pro), with stopwatches around its stages and counters of what each agent took
(`$MCSM_DATA/evidence/s1cbuild/survey/`). The per-agent loop (`_agentDraws`) is 55 to 70 % of the build. Ms a frame of
the build by stage in four windows, under the heavy-job lock (the shares compare, the sums do not):

| Stage | Ep106 mansion | Ep107 badlands town | Ep103 End mansion | Ep102 escape |
|---|---|---|---|---|
| Agent loop | 2.28 | 1.81 | 1.03 | 3.95 |
| of it: sets, head, bounds | 0.62 | 0.38 | 0.29 | 0.83 |
| of it: lighting | 0.37 | 0.18 | 0.14 | 0.50 |
| of it: view test, duplicates | 0.21 | 0.17 | 0.08 | 0.60 |
| of it: draws made again | 0.37 | 0.64 | 0.21 | |
| of it: kept draws | 0.42 | 0.25 | 0.20 | |
| Shadow passes | 0.50 | 0.50 | 0.18 | 0.66 |
| Particles | 0.20 | 0.16 | 0.16 | 0.36 |
| UI views | 0.17 | 0.22 | 0.26 | 0.17 |

Per frame in the mansion 611 agents are listed and 168 visible ones have meshes: 135 still, 16 posed, 17 whose
draws are made again. 118 are out of the view, 66 of them casting nowhere. Every one of the 168 is looked up by name
several times, its sets checked set by set, its bounds' lighting solved and packed and its view tested. The agents
whose draws are made again have three causes.

- The look is read again. `LookFrame.refresh` drops an agent's look whenever its property set's version moves, and
  chores key properties of 15 to 19 agents a frame in the mansion and the new world (18 and 22 looks dropped a frame).
  The new look makes new sets, new bounds, new constants and new draws. The scene's look is read again the same way
  when a chore keys the scene agent. Every agent's draws are then made again, 94 to 135 agents in one frame and 20 to
  28 ms of the build.
- An agent with an outline hull or a camera-facing palette set keeps no draws: its hulls and those sets follow the
  camera.
- An agent whose view test changed makes its draws again, the made path of a camera cut: 28 to 51 agents in the cut
  frames of the windows, 5 to 8 ms of the build.

## Principles

- Each stage of an agent's work holds its result while the inputs it read hold, judged by versions and object
  identity where the source gives them and by value where it does not.
- A version that moved sends the stage through its present path. The made path stays the reference: a held stage
  gives its result bit for bit.
- Per-frame code allocates nothing new. A stage that held allocates nothing.
- Every walk keeps today's order.

## Stages

**The looks' reads.** `LookFrame` takes a `LookReads` that the frame's value source records: `LookKeyReads` notes
the first read of each key of an agent's look with its value (`snapRead`). When the agent's version moves the look is
kept while every key it read reads the same. A key that no write marked since the last check (`KeyMarks`) reads as it
did. A marked key is read and compared (`sameRead`). A change of the slice's agent epoch drops the look. The look
is then dropped only when a key it read changed. Texture keys drop the look too: the builder's constants and kept
draws hold by the look's identity. The scene's look is kept the same way through reads of its own.

**The agent's record by number.** The agent memos of a view and frame are an `AgentMemo`, found by `SceneAgent.id`.
The record holds the agent object, its sets object, its pose version, the camera stamp of its last view test with its
answer and the lighting objects its packed lighting came from.

**The sets.** An agent's sets object holds by its versions alone while the agent object, its keys' version and set,
its texture swaps and their version, its mesh list, its look and the look's texture epoch are those it last held for
(`_AgentSets.heldBy`). The entry, the name maps and the per-set epochs are then not read.

**The bounds.** A posed agent whose world holds bit for bit keeps its bounds, as a still agent does.

**The lighting.** Each light group has a stamp a frame (`LookFrame.groupStamp`) that moves when a light joins or
leaves the group, a light of the group changes its print or the scene's lighting changes. An object whose key holds
for its centre and radius, whose slot-0 light settled and whose group stamp is the one it was solved under gets its
last lighting without the solve (`LookFrame.solveHolds`), when its LightEnv point holds too. The packed lighting is
packed again only from another lighting object. The agent's lighting holds without the copy and the compare of its
floats when each object's lighting is the object the kept blocks were packed from. The compare of the floats is bit
for bit: a lighting that only turned a zero's sign writes the blocks again, as a made draw would.

**The view test.** A view's camera has a stamp that moves when its transform, position or forward changes bit for
bit. An agent's last answer holds while the stamp, its exclusion, its bounds, its look and, for a skinned agent, its
pose hold.

**The duplicates.** The stage duplicate test finds the earlier agents at the same world x through a map, where it
walked every earlier rigid agent.

**Draws out of the view.** Draws made in view serve an agent out of the view: it gives its caster alone, with the
blocks of the opaque sets that cast, as an out-of-view make does. Its sets' blocks take the lighting again when it
returns. Draws made out of the view still give way to a make in view.

**The shadow members of a kept block.** The shadow pass writes the receivers' members of a set's MaterialParams
(`shadow` to `shadow_color`) of the sets in view that receive. A made block starts from its constants. A kept block
whose shadow members differ from its constants is written again from them before the shadow pass: a set out of the
view, or one that stopped receiving, holds no earlier frame's members.

**Camera-facing sets and hulls.** An agent with outline hulls or camera-facing palette sets keeps its sets' draws and
places its palette sets again each frame. Its hulls' draws are made again each frame, as before.

## Exactness and proof

- `route_plan --digests --codec --native` at each second of the six census windows against the base tree, the
  mansion and the escape over a replica too. A change that keeps an agent whose base made its draws again shows any
  difference between the kept path and the made path. The base tree with the kept blocks' two fixes alone (the shadow
  members, the lighting compared bit for bit) is the reference where the base's kept blocks held an earlier frame's
  bits.
- D1 against `$MCSM_DATA/reference/d1/f8fb838a`.
- `alloc_check` within its budgets and the alloc lint not above its baseline.
- The tests of `mcsm_look` and `mcsm_game`.

The timing proof is the headless build a frame over the windows, base and change back to back through the measure
lock, then real-time pairs on the M2 Pro of the mansion and the escape.

## Out of scope

- The outline hulls' draws kept from frame to frame. The shadow pass binds a receiving hull's occlusion buffer into
  the draw that it is given. A kept hull draw needs two forms for that. S1 draws few hulls.
- The shadow passes' receivers and casters walked by set each frame, the particles and the UI views.
- A scene's first frames and an agent's first frame in view, which read meshes, rigs and fonts and make every draw.
  S1 lists no scene ahead of its first frame as S2 does.
