# Scene instance tables

The CPU side of a frame should be a flat graph within 7 ms at 120 frames a second, on the RTX 4060 Ti at 3840 × 2160 and
on the M2 Pro, with the pacer off. This design moves the objects of a scene into tables that stay on the GPU: instance
rows, object rows, material rows and the passes that each instance draws in. The build sends the changes of a frame,
the agents that moved, changed, appeared or left. Each pulled pass draws from the tables through its GPU cull into its
buckets' indirect draws. Neither the build isolate nor the UI thread walks the unchanged objects of a frame. The
runner's part is prismarine's instance tables design (`docs/specs/2026-12-14-instance-tables-design.md` of
prismarine). One draw path serves both seasons.

## Measured costs

Ep201's Beacon Town in the owner's route at 452 s has 2,921 draws in pulled passes a frame: the main pass 1,131, the
G-buffer 1,079, the key light's cascades 454, the local lights' shadow maps 148 and the cinematic shadows 29. The
pulled, GPU-culled path turns them into about 510 Vulkan draw calls, 64 render passes and 47 dispatches a frame on the
RTX 4060 Ti. Minecraft2.exe makes about 2,000 draw calls and 800 dispatches a frame in the same free walk and runs at
about 150 frames a second at 3840 × 2160. The GPU's count of calls is not the problem. The CPU touches every object in
every pass in every frame, in Dart and on two isolates. The evidence is in `$MCSM_DATA/evidence/drawcount/`.

A perf profile of main with Dart symbols on the RTX under Linux (`prof-build-bt-mB.txt`, `prof-ui-bt-mB.txt`) ranks
the work by share of each thread's samples, inclusive:

| Thread | Part | Share |
|---|---|---|
| UI | `FrameRunner.run` | 37.0 % |
| UI | the pulled prepare (`_pulledPrepare`), each pass's rows copied into GPU buffers | 15.6 % |
| UI | of it the add of each draw (`_pulledAdd`) | 10.3 % |
| Build | the local lights' shadow maps (`addLocalShadows`), with the cinematic shadows that it starts | 20.5 % |
| Build | of it the cinematic shadows (`addCinShadows`), most of it the rigs' volumes from posed bones | 15.6 % |
| Build | the gather of the frame's mesh draws (`meshDraws`, `_gather`) | 15.4 % |
| Build | the main pass (`addMainPass`), its camera cull and sort | 14.2 % |
| Build | the draw plans of mesh draws (`meshDrawPlan`), across the passes | 13.7 % |
| Build | the key light's cascades (`addCascades`) | 12.0 % |
| Build | the G-buffer (`addGBuffer`) | 10.1 % |
| Build | hash map lookups, self | 9.0 % |

A census of the whole game on the RTX puts the build at 16 % of all time lost past 8.33 ms, stages in series at 13 % and
collections at 46 %, largely objects that survive young collections, some of them these per-frame rows. S1's and S2's
builders are change-driven since 2026-12-14 ([change-driven build](2026-12-14-change-driven-build-design.md)), yet both
still emit every visible object's draws in every frame. The runner prepared them in every frame as well.

## Principles

- An instance is a draw object of a pulled pass: a mesh batch of an agent with its programs, state and blocks. Its rows
  stay at places from the frame that it joins its pass to the frame that it leaves it.
- A frame's work follows its changes: the instances that joined, changed or left, the rows bound by role whose bytes
  changed and the passes whose members changed. The camera's work, the culls of every view, is on the GPU.
- The plans, the frames and the event logs stay byte-identical. A step that changes the plan on purpose proves the
  pictures with captures, the sim in its isolate byte for byte.
- Each step goes into main alone and is measured alone, the largest measured cost first.
- Per-frame code allocates nothing.

## Design

### The runner's tables

The prepare of each pulled pass keeps its instance, object and material rows at places, as prismarine's design
describes. A pass whose draws hold writes only the rows bound by role whose bytes changed, the object rows of the agents
that moved. A pass whose draws changed is walked at a few words a draw. Only the draws new to it write rows. The
frame's buffers take only the bytes written since they were filled. The culls, `compute/pulled_cull.comp` and
`compute/pulled_cull_cascades.comp` of `mcsm_look_scene`, read a pass's members, one per draw in the plan's order with
its slot, bucket and cluster base. Each cluster holds its instance's slot. The vertex stages of both seasons, the
app's and the library forms cooked into the slices, read the instance row of a cluster as before. No slice changes.

### Members that hold

A pass whose draws change in every frame is walked in every frame. S2's main pass culled and sorted its opaque draws on
the CPU. The camera of a free walk moves its visible set in nearly every frame. The G-buffer gives its unskinned opaque
batches as rows, unculled and in collection order, culled on the GPU. The main pass gives the same batches as rows of
its own draws, unculled and culled on the GPU. Its skinned opaque draws, the draws of agents that turn culling off and
its blended draws stay culled and sorted draws after the rows. The pass's members then change only when an agent's draws
change. The builder's camera cull and sort of the main pass cover only those draws.

The main pass tests depth for equality against the G-buffer's. Of two coincident surfaces the one drawn last wins. Its
buckets draw in the order of their first draws. The rows keep the pass's opaque order, the kind, Render Layer, program
and material of `sortMain` over all rows. They are sorted again only when the rows change. Two buckets of coincident
surfaces then draw in the order of their programs, as the sea temple's door needs it: the slot's glowOn mesh draws over
the coincident glowOff. A skinned draw of a bucket key that no row has draws after the rows. The step proves the
pictures with captures.

`agentRows` registers the roles of an agent's rows once per set of roles. A row that binds a role per material, an
animated material's blocks or a standard or library block by role, registers its own, as the main pass's draws bind
them.

### Casters kept per light

A local light's shadow pass draws its casters into each face of its map, each face with a camera of its own. The
builder tested each caster against each face in every frame (`meshDrawInShadowFaceAt`). A face's caster list depends on
the light's place and range, the face's camera and the casters' places, meshes and visibility. The builder keeps them
in `local_shadow_casters.dart`:

- The frame's env casters keep the sphere, placement, box, light groups and culling of each caster. Only a caster whose
  placement or values changed is placed again. The frame lists the places of those that changed.
- Each light keeps the casters that reach it by place in the frame's list. While the light and the frame's list hold,
  only the casters that changed are tested again. The light's list is made again only when one of them came or went. The
  light keeps the places in its list of the casters that moved.
- Each face keeps its draws with the kept draw of each. While its light's list holds, the face tests only the moved
  casters (`shadowFaceTouched`). A face that none of them was in or is in now draws last frame's draws again with their
  roles, each checked against its agent's frame, skinning and texture swaps (`shadowFaceAgain`). Otherwise the face
  tests its casters as before.
- Each view's camera block is made once per light and cell.

A face that a moving caster is in, such as a torch's face at Fred Town with people walking by, still tests its
casters and plans its draws in every frame. The passes are unculled pulled passes already. A later form gives the
cull of such a pass a camera per bucket. The GPU then tests each caster against its face and the builder lists the
light's casters once by its sphere.

### Rig volumes

A cinematic rig's shadow camera comes from its members' posed volumes, which the builder makes from each member's bones
skinned on the CPU in every frame of an animated character. The volume stays on the CPU, as the exe makes the camera
from the posed bones. A member's volume is kept by its pose version. A member that animates in every frame poses its
bone spheres in every frame.

The frame source keeps each posed agent's skinning rows in a table by joint, each joint's rows made once a frame on
first use (`SceneAgent.skinTable`, `_skinRow` in `runtime_frame_rows.dart`). A palette given by `SceneAgent.bones` is a
copy of the table's rows in the palette's order, compared bit for bit with the last copy. The rig volume reads its
bones' rows in place in the table at their joints' places. The gather's view world reads the root joint's rows the same
way. The batched skinning writes each mesh's palette from the table into its texel buffer. A place's palette holds
while its table, its joints' places and the agent's pose version hold. Each row has the bits of the copy. The plans
stay byte-identical.

### The scene table in the plan

The builder's gather already keeps each agent's draws by its versions. The scene table gives each agent's instances a
stable id and the passes that they draw in. The codec sends the instances that joined, changed or left. A pulled pass
lists its members by instance id. The frame source's changes, from the replica's deltas, give the gather the agents to
visit. The build then visits the changed agents only, the passes are sent only when their members change and the runner
walks only the changed members. This is prismarine's third step with the frame source's changes of the change-driven
build's "Next".

The parts that exist and the parts that the step needs:

- The codec sends a pass's rows by row id already. It writes the rows whose draw is another object, the ids gone and the
  order when it changed. A pass whose row lists are last frame's objects (`keptRowSet`) sends none of them.
- Each pass that makes rows (the G-buffer, the main pass, the cascades) walks every draw of the gather in every frame
  and calls `agentRows` per agent. An agent whose draws and frame hold costs a few comparisons there, then its kept
  draws register their frame roles again (`_Kept.again`). A frame's roles are made anew in every plan. An agent that
  the build does not visit binds no role. The step keeps the roles that a pass's kept rows bind by pass and registers
  them once a frame. Most of them are frame-wide, the camera, the scene and the light groups.
- The frame source's own walk sets every agent's frame values in every frame (`RuntimeFrameSource._update`). The
  placement and the pose versions are made when the gather first asks for them. The replica applies the anchors, the
  pose records and the property deltas of each frame (`GameView.apply`). Their agents, the agents attached to them, the
  agents that share a skeleton with them and every agent at a change of the agent list, the scene or the texture swaps
  are the frame's changed agents. A pose record of an agent whose pose held is a change that the versions then drop.
- The headless session runs no replica. `route_plan --replica` builds over a replica of the session as the player's
  build isolate does, which proves the player's path by `--digests`.

### One table for a frame

The pulled passes of a frame share one set of object and material rows with their layer words (prismarine's
`_SharedRows`). An agent's object row is written once a frame, not in every pass that draws it. The instance rows,
members, buckets and culls stay per pass, as each pass makes its own draw objects.

### S1

S1's builder (`LookPasses`) takes the same steps over its passes: the main pass with the plan's order, `occlusion`,
`shadow_maps` and the render textures' views. Its pulled passes keep the plan's order. The members' cluster bases keep
it in each bucket.

## Exactness

- The runner's tables: a member's rows hold the bytes that the frame's rows at its place held before. The cull's threads
  run in the members' order, the order of the draws before, with the same buckets and cluster bases. Plans are
  unchanged. D1 and the capture sets are main's byte for byte.
- The main pass's rows: the plan changes on purpose. The captures of the free walk, the courtyard, Fred Town and the
  cliffs prove the pictures, with the sim in its isolate.
- Casters kept per light: the plans are main's by `route_plan --digests --codec`.
- The scene table in the plan: the plan's form changes. The pictures and the digests of the plans as the runner reads
  them prove it.

## Measures

Each step is measured on the M2 Pro in real time through the measure lock with release-player pairs, two or three
rounds, stopping when clear:

- the build ms (`render.buildCpu`) and the record ms (`render.record`) at the median, the 90th and the 99th percentile;
- the rows sent and prepared a frame: the pulled prepare's walks, draws walked, rows written for new draws, role rows
  and bytes copied (`count.render.pulled.*`) and its time (`render.pulledPrepare`);
- the KB a frame of the isolates (`alloc_check`) and the release player's new-space bytes a frame (`gc_frames.py`).

The windows are Beacon Town (route `ep201-owner`, 435–490 s), Fred Town (`perf.md` "The worst scenes on the RTX") and
an S1 window, the courtyard (route `ep102-court`) or Ep106's mansion (route `ep106-A`, 1,093–1,135 s).

## Steps

1. **The runner's tables.** prismarine's step 1 and the culls that read members. The largest single measured cost, the
   UI thread's prepare.
2. **Casters kept per light.** The local lights' shadow maps, 5 % of the build in Beacon Town and about a fifth of it
   at Fred Town.
3. **Members that hold.** The main pass's unskinned opaque draws as rows.
4. **One table for a frame.** prismarine's step 2.
5. **The scene table in the plan.** prismarine's step 3 with the gather's instances by agent and the frame source's
   changes.
6. **Rig volumes** from the posed joint table.
7. **S1's builder** on steps 3 and 5.

## Results

Step 1 against main 54168cfb5 in release-player pairs on the M2 Pro at 1920 × 1080 with the pacer off, at loads of 6 to
14. The figures are the record ms at the median/90th/99th percentile and the rows of a frame. The evidence is in
`$MCSM_DATA/evidence/instancetables/`.

| Window | Main | Step 1 | Rows a frame with step 1, median (mean) |
|---|---|---|---|
| Beacon Town, two rounds | 3.38/5.24/9.21, 3.17/5.14/8.98 | 2.79/4.68/8.87, 2.76/4.75/8.52 | 0 (265) draws walked, 0 (2.7) new rows, 12 (14) role rows, 11 (20) KB copied |
| Fred Town | 3.47/5.04/9.81 | 3.03/4.21/6.46 | 0 (198) walked, 0 (4.7) new, 18 (20) role rows, 15 (20) KB |
| Ep102's courtyard, two rounds | 1.56/2.78/6.88, 1.64/2.35/5.02 | 1.09/1.85/3.72, 1.07/1.83/4.88 | 172 (178) walked, 1 (14) new, 4 (37) role rows, 51 (111) KB |

Main added about 430 rows and draws in each prepare of a pass in Beacon Town and copied every table whole into each
frame's buffers. A pass's prepare went from 0.138/0.493 to 0.029/0.055 ms at the median/90th percentile there. The
prepares of a frame take 0.13/0.53/1.4 ms with step 1. The player's new space a frame went from 0.52 to 0.45 MB in Beacon
Town and from 0.61 to 0.34 MB at Fred Town. The build isolate is unchanged. The captures of Beacon Town, Fred Town and the
courtyard with their events and audio and D1 are main's byte for byte.

What remains of the record at Beacon Town is the passes' draws and their kept records, the engine and the stencil
copy's walk of each pulled pass's draws. The build isolate's 4 to 9 ms at the median/90th percentile is untouched by
step 1 and is the target of steps 2, 3 and 5.

Steps 2 and 3 in release-player rounds of step 1, step 2 and step 3 back to back on the M2 Pro at 1920 × 1080 with the
pacer off, at loads of 4 to 14 (`perf.md` "The local lights' casters and the main pass's rows"). Step 2 takes 0.09 to
0.16 ms off the 90th percentile of the local shadows' group, which holds the cinematic shadows. Its median stays within
the rounds' drift. In Beacon Town two lights cast, while at Fred Town most lights have moving casters in every frame.
Step 3 takes the main pass's 90th percentile in Beacon Town from 1.6 to 1.0 ms and the build's 99th percentile from 12.4
to 11.1 ms. The build stays at 3.8/8.4/11.1 ms in Beacon Town and 4.7/6.0/11.2 ms at Fred Town. The plans of four
windows are step 1's with step 2. The captures of four windows and D1 are step 2's with step 3.

The main pass's rows cover every unskinned opaque batch of the scene. Their upkeep in each frame follows the scene and
not the view. At Fred Town, with about 217 opaque draws on screen, a headless replay builds 0.4 ms slower at the median
with step 3 than with step 2, which step 2b's faces win back. The release rounds there show neither.

Steps 6 and 4 in release-player rounds on the M2 Pro at 1920 × 1080 with the pacer off (`perf.md` "The skin tables and
the shared rows"). A macOS `sample` of the release player in Beacon Town with step 3 put the cinematic shadows at 15 %
of the build with the rigs' views at 10 %. It put the frame source's skinning rows at 11 %, half of it their copies and
lookups.
With the rows read in place the skinning's group falls by a third and the local lights' group with the rigs' views by up
to 0.3 ms at the 90th percentile. A moving agent's kept draws hold while only its world moves, which takes 0.05 to 0.15
ms off the main pass's and the G-buffer's 90th percentile in Beacon Town and 0.5 ms off the local lights' group at Fred
Town. The shared rows halve the role rows and bytes copied in the courtyard and leave Beacon Town's and Fred Town's,
which are instance rows of one pass. The plans of four windows are step 3's, as are the captures of Beacon Town, Fred
Town and the courtyard and D1.

The build's remaining work is the frame source's walk and placement of every drawn agent, the gather's visit of every
drawn agent, the main pass's and the G-buffer's upkeep of every agent's rows and the cull and sort of their skinned
draws, the posed joints of the rigs and the skinning, the key light's cascades and shadow scene, the faces with a moving
caster and the particles' buckets. Lookups by an agent's or a mesh's name are 12 % of the build. Step 5 and the GPU's
cull per face are their cuts.
