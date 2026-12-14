# A change-driven S2 build

S2's frame plan is built on the build isolate. After the UI thread's record was cut on the RTX 4060 Ti at 4K, the
build is the longest stage of Ep201's Beacon Town free walk: about 7 ms a plan on the workstation, 8 ms on the owner's
Windows machine and 4 ms on the M2 Pro. Most of that time goes to work that a frame repeats for agents whose inputs did
not change. This design makes the builder redo only the work of agents, rigs and lights whose inputs changed. The
source gives each agent a dense number and versions of its inputs, the builder keeps its results per agent by that
number together with the versions that they were made under, and a stage that holds for an agent costs a few integer
compares. The plans, the frames and the event logs stay byte-identical. Game logic stays in Dart and the isolates share
no memory. The design extends the kept frame state ([perf](../../areas/perf.md) "Kept frame state") and the dense ids
([spec](2026-12-10-integer-ids-design.md)), whose builder steps 6 and 7 it takes over.

## Survey

A macOS `sample` of the release player over the free walk (425–490 s of the owner's route of 0.4.10, 1920 × 1080 on
the M2 Pro, `$MCSM_DATA/evidence/cpu0411/runs/bsamp`) ranks the build isolate's `EffectPasses.build` as follows. The
call trees are in `$MCSM_DATA/evidence/cbuild/survey/`.

| Part | Share of the build | Where the time goes |
|---|---|---|
| The mesh gather (`meshDraws`, `_gather`) | 22.6 % | the view world of each agent (5.6 %, of which the world's placement 3.0 % and the root joint's rows 2.2 %), the rig finder by Symbol and name (3.3 %), the spheres, the agent key memo by name, the bit compares of the world and view |
| The local shadows (`addLocalShadows`) | 19.7 % | the rigs' views (9.5 %): each member's volume, its bones skinned and their spheres posed every frame; the rigs' passes (5.2 %), most of it the frame's light list made on first use |
| The cascades (`addCascades`) | 17.8 % | the shadow scene (11.9 %): a walk over every agent and mesh for the scene box, with the world boxes by name and mesh and a bit compare per mesh, the key memo by name for whether an agent casts, and the caster groups by a record of name and mesh |
| The main pass | 12.7 % | the camera cull of every opaque draw (5.3 %), the sort (2.8 %) |
| The particles' step | 9.3 % | 6.9 % is the frame source's update of every agent, charged to the first caller |
| The G-buffer | 6.4 % | the skinned rows, the camera cull |

The frame source's update (10.6 % of the build) spends 39 % of its time in one map by agent name (`_keyed`), whose
string compares are a quarter of it, and 7 % in the property sets' deep versions.

Counters in the headless builder over 440–452 s of the same route (`route_plan --codec --native`, 871 frames,
`survey/survey1.log`) give the frame's agents and what changes between frames:

| Per frame | Count |
|---|---|
| Agents in the source's list | 1,033 |
| Drawn agents (visible, with meshes) | 173 |
| Draws gathered | 1,902 |
| Drawn agents whose world matrix changed | 13 |
| Drawn agents with a skeleton | 56 |
| Drawn agents whose root joint's rows changed | 40 |
| Drawn agents whose keys' version moved | 13 |
| Other agents whose world matrix changed | 18 |
| Gathers kept as last frame's, of the main and the shadow kind | 145 of 208, 142 of 203 |

The gathers that were not kept were made again because the agent's world or view world changed (123 a frame over both
kinds) and in one case a frame because its keys were refreshed. About a third of the drawn agents change in a frame,
and 97 % of all agents do not. Every stage above still visits every agent and most of them through one or more maps by
name, an Expando or a record key, and compares 16 floats where a version would do.

The headless replay runs the sim's own runtime, whose poses are maps and not packed: the source cannot tell a held
pose there and makes the rows of every posed agent again in each frame. The player's replica has packed poses and keeps
them. Headless timings over-weight the pose work against the player's.

## Principles

- The frame source gives every agent of its list a dense number, `SceneAgent.id`, 0 to n among the agents that it
  holds. A number of a forgotten agent may be given again. A source that does not number its agents gives −1, and every
  stage keeps its present path for such an agent.
- The source gives versions of an agent's inputs. Each version is a number that changes whenever the input may answer
  differently; it may also change when the input did not. A stage that holds a result made under the same versions
  reuses it unread. A version that moved sends the stage through its present path, which checks its inputs as today.
- The builder keeps per-agent results in lists by id. An entry holds the agent object it was made for, and an entry of
  another object is a miss: an id given again never reaches another agent's result.
- An id decides no order. Every walk keeps today's order: the source's agent list, an agent's meshes and batches.
- State that changes what a frame draws, such as the last world of BufferObject, stays as it is. Only caches move to
  lists by id.
- A stage whose result depends on the camera, such as the camera cull of the opaque draws or a caster's reach, still
  runs each frame. The design moves the agent-driven parts and leaves the camera-driven parts to the GPU-driven drawing
  that already culls the G-buffer's and the cascades' rows.
- Per-frame code allocates nothing. Lists by id grow when a new id comes, which happens when an agent first appears.

## Versions of the source

| Version | Moves when | Source |
|---|---|---|
| `keysVersion` | any key of the agent's sets or their parents may read differently | exists (the property clock) |
| `placeVersion` | the world matrix changes bit for bit, or the agent's placement is made again in another way | the frame source's kept world: a new matrix object is a new version |
| `poseVersion` | the rows that `bones` and `joints` give may change: the agent's packed pose moved, its poser changed, or the agent whose pose skins it or its skeleton changed | the frame source's joint state (`_AgentSkin.frame`, numbered over all agents) |

Visibility, the mesh list and the texture swaps keep their present form: the mesh list is the same list object while
the meshes hold, and the swaps have their own version.

The source's own update reads each agent's keys' memo from the agent's object, without the map by name. Its deep
version stays the property set's.

## Stages

**Agent memos.** `FrameMemory.agentMemo` keeps its slots by agent: an entry by id with the agent's keys' set and
version, as today's entry by name. The mesh draws' agent keys (`_AgentKeys`), the light kinds, the rig lights and every
other slot then cost a list read where they cost a string hash and compare.

**The gather.** An agent's kept draws of each kind (`_Gathered`) hold the versions they were made under: the agent
object, its keys' version and set, its place and pose versions, its rig, its texture swaps and their version and whether
the frame takes every agent. A gather whose agent holds all of them adds the kept draws without the view world, the
rig's lookup, the union box or the bit compares. Its draws' fields hold what they were set to. The rigs of a frame are
found once per rig agent and kept for the frame in a list by the rig agent's id. An agent's rig agent is found once per
keys' version.

**The shadow scene.** Each agent keeps the union of its shadow-casting meshes' world boxes with the versions it was made
under: its keys' version and set, its place version, its visibility and its mesh list. The scene box folds the agents'
unions in the agents' order. The fold takes the last of equal least values and the first of equal greatest values
within each agent and across agents, as the union of all corners does, and gives the same box. The skinned casters'
runs of agent and mesh are kept while the shadow draw list is the same list object, with each run's group on the run,
and only their reach is tested each frame.

**The rigs' views.** A member's posed volume (`rigVolume`) is kept by its pose version and mesh list, its box corners in
world space by its place version. A rig whose members, their volumes and corners and the key light's rotation hold keeps
its shadow camera. Its in-view test runs each frame.

**Lights.** The light kinds are agent memos by id. The frame's light list is made as today.

## Data layout

The lists by id hold one object per agent for each stage, and the versions that a stage compares are `int` fields of
that object, which the compiler keeps unboxed. A stage reads them in the order of the source's list, which is the order
of the agents' numbers for the agents of a scene opened in one go. A stage whose walk visits every agent, such as the
shadow scene's fold, keeps its per-agent values in typed lists by id. The draws stay objects: a kept draw list is
added to the frame's list as a whole.

## Exactness and proof

Each step keeps the plans byte-identical:

- `route_plan --digests --codec` of the free walk and of the scenes of the dense ids' proof (Ep205's tower office,
  Ep202's damaged town, Ep204's cliffs) against main;
- D1 against `$MCSM_DATA/reference/d1/f8fb838a`;
- the captures of the free walk at eight times on Metal byte for byte against main;
- the alloc lint clean.

The timing proof is back-to-back pairs of main and the step: `route_plan --codec --native` on the M2 Pro through the
measure lock, then real-time pairs of the free walk on the M2 Pro and the RTX 4060 Ti with `render.buildCpu`.

## Out of scope

- Telling the source which agents changed from the replica's deltas (anchors, pose records, key marks), which would
  make the source's own walk proportional to the changed agents. The versions above leave room for it.
- The camera-driven per-draw work: the opaque draws' camera cull and sort, the reach of the casters. GPU culling of
  the skinned draws is the next step for them.
- S1's builder, which keeps its own per-agent state ([perf](../../areas/perf.md) "Kept frame state").
