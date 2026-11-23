# S2's sound frame: when Minecraft2.exe's sounds start

Where in the frame Minecraft2.exe asks for sounds and when its audio thread starts them, so the port starts each kind of sound in the exe's frame.
S1's sound rules are in [sound-runtime](../telltale/sound-runtime.md); the port's side is in [audio](../../areas/audio.md) and [s2](../../areas/s2.md).

## The main thread's sound frame [EXE2 0x1401271f0, 0x14023c6e0, 0x14055da50]

- The frame (0x1401271f0) runs `PlaybackController::UpdateAll` (0x140123cf0, called at 0x1401273d9), then, when dt > 0, the sound system's frame (0x14023c6e0 → 0x14055da50, called at 0x1401273f8), and only then the scene processor, the scripts, the chores' values, the Periodics and the render. [EXE2 0x1401273d9, 0x1401273f8]
- So the sound frame sees this frame's controller times and contributions (chore sound and voice blocks, subtitle windows), but the property values the chores write, Lua's plays and the Periodics' requests (footsteps) of a frame only in the next frame's sound frame.
- The sound frame first handles the audio thread's replies (0x14023f520 on +0x2e8), then runs its passes (the bank and request scheduler 0x14055ddc0, the three module play lists 0x1405685d0, 0x140568d90, 0x1405689b0, the bank map pass 0x14055f850 and others) while writing their messages into the audio thread's queue (+0x3a0), and signals the audio thread once at the end (SetEvent on +0x2c0 at 0x14055dc12). [EXE2 0x14055da93, 0x14055db29, 0x14055db4e, 0x14055dc12]
- The queue is double-buffered (0x140553b90, 0x140553c50): the passes run only when the audio thread has taken the last frame's buffer; otherwise the whole sound frame waits a frame. [EXE2 0x14055db35, 0x140553b90, 0x140553c50]

## The audio thread [EXE2 0x14056dd20, 0x14056d2d0, 0x14091a460, 0x14091c020]

- The audio thread (named "Audio Thread", 0x14056d030; loop 0x14056dd20) waits on its event with a 20 ms timeout, takes the queued buffer, steps every channel's state machine (0x14091a460) and calls `Studio::System::update`. [EXE2 0x14056d030, 0x14056d320, 0x14056de6a]
- An event channel's load check is always true (EventChannel's vtable 0x140d35bd8, slots 12 and 13), so it calls `EventInstance::start` (in `EventChannel::Play`, 0x14091c020) in its first step; a voice (EventDialogChannel) waits for its sound. [EXE2 0x140d35bd8, 0x14091c218]
- Every FMOD start is on the audio thread, a few hundred microseconds into the frame whose sound frame asked for it, in the treasure room's whole run: so the frame of a start is the frame of the sound frame that sent it. [ORACLE2 ep201 Treasure Room Intro, research/2026-11-03/s2c3/treasure-probes.txt]

## The module play lists [EXE2 0x1405685d0, 0x14060d680, 0x14023d4a0]

- Each sound module instance (an event emitter, and two other module kinds with lists of their own) has a request level (+0x20: 3 set up and play, 2 play, 1 update the volume) and sits in its kind's list (head 0x1411372e0, tail 0x1411372e8, count 0x1411372d8 for the event emitters) while a request is pending; a request raises the level and appends the instance when it had none (0x14060d680). [EXE2 0x14060d680, 0x14060d090]
- The sound frame's pass over a list (0x1405685d0) handles the first instance whose turn it is, plays its event through the sound system's play (0x14023c500) and unlinks it; unlinking clears its next pointer, so the pass ends there: one request per list per frame. [EXE2 0x1405687b9, 0x140568915, 0x14056898a]
- The pass skips every instance while the sound system's bank flags say banks are loading (+0x2b4 set, +0x2b5 clear: 0x14023d4a0); the bank map pass clears +0x2b5 when it asks for banks, and the scheduler sets it when its load lists are empty again. [EXE2 0x14023d4a0, 0x14055fd39, 0x14055e93a]
- Every emitter asks for its setup and play (level 3) when its agent is set up (0x14060caa0 → 0x14060d090), whether its Play is set or not, so the list holds the open scenes' emitters in their setup order; one whose turn comes without Play set plays nothing but uses the turn. [EXE2 0x14060caa0, 0x14060cb41]
- In the treasure room's debug start the list's turns go, one per frame from the intro chore's first frame: `audio_eventEmitter01`–`03` (no Play), then the audio scene's `audioScene_eventEmitterAmbience` (`amb_TreasureRoom`, whose Event Name the intro chore has set by then) and the nine `audio_mixEvent_*` (MUS, AMBext, AMBint, Walla, SFX, Langs, LANGSalt, LANGSalt2, NV), each played in the sound frame of its start; the banks were loaded by then, so the bank flags held nothing back. [ORACLE2 ep201 Treasure Room Intro]

## An emitter's agent made again [ORACLE2 Prison Cell Xara debug start, audio2/oracle/xara frames 180–198] [INF]

- An emitter module goes with its agent: when a scene closes and opens again in one frame (`audio.scene` at the Prison Cell Xara debug start's scene change, frame 182), the old agents' instances get their immediate stops in the next sound frame (183, `audioScene_eventEmitterAmbience`'s and the mix events'), and the new agents' modules ask for their setup and play as any new agent does, so they start again one per frame in the play list's order (from 186 here, after the reopened scene's own emitters; the frames between are taken as the list held back while banks load).
- The port's bridge tells a new agent from the old one by its creation serial (`AudioBridge.entrySerial`, `GameAgent.serial`): a changed serial stops the instances and drops a waiting request, and the new agent's request goes to the list's tail. The port's banks never hold the list back, so its first restart is in the stops' sound frame.

## A chore removed after the sound frame [EXE2 0x1401271f0] [ORACLE2 s2g1 cw6]

- The sound frame runs between the controllers' update and the scripts, so a chore Lua kills in its scripts is still playing when the frame's sound frame looks at it: its due blocks start in that frame, and the stop for the kill goes out in the next frame's sound frame.
- Ep201 caves: `env_wilderness_cs_zombieHitJesse_1.chore` (played by Lua as a zombie hits Jesse) is killed by Lua two frames after its play, in the frame where its block at 0 s is first due; the exe still starts `voc_zombie_G_hit_attack` in that frame (twice in the tunnels' fights).
- A removed controller reads contribution 0, so the port takes such a chore's contribution as its controllers' own contributions before the removal.
- A chore that ends in the controllers' update itself (its natural end, a fade-out's end) is gone before the sound frame and starts nothing more.

## Music and ambience [ORACLE2 ep201 Treasure Room Intro, research/2026-11-03/s2c4/bottom-probe.txt]

- S2's music plays from `audio.scene`: in the treasure room's intro the playing track is `audioScene_musicInterfaceaudio`'s (Play true) in `audio.scene`, which is hidden, while `SceneGetBottomScene` is `adv_orderHallTreasureRoom201.scene`.
- So S1's rule that a track pauses while its scene isn't the bottom scene ([sound-runtime](../telltale/sound-runtime.md) "Pause") doesn't hold in S2, or no S2 track would ever play; the time scale test stays. The ambience manager is taken to follow the music's rule, as it does in S1. [INF]

## Values [ORACLE2 ep201 Treasure Room Intro]

- Each emitter instance gets its volume and every float of its agent named as one of the event's parameters before its start; the mix events' `Snap Volume` is one of them (an agent float, not the module's Volume, which stays the instance's volume, 1).
- From the intro chore's start to 9 s after the choice the volumes and parameters the bridge sends equal the exe's to within 1e-4 relative on the same frames (`research/2026-11-03/s2c3/compare_values.py`).

## Stops and start positions [ORACLE2 ep201 Cave Wonders debug start, grabLip]

- Every FMOD stop Minecraft2.exe makes is `stop(FMOD_STUDIO_STOP_IMMEDIATE)` (mode 1): all 2,729 stops in the S2 harness logs under `data/evidence` (treasure room, BeaconTown, the caves, CaveWonders, the rest of Ep201), chore ends and kills, emitters and music alike; S1's GameApp.exe stops with mode 0 ([sound-runtime](../telltale/sound-runtime.md) "Chore end or kill").
- At a chore's end or kill the exe sets no `Stop Trigger` before that stop: CaveWonders' `mus_riserStinger_Big01` (which has the parameter) gets only the stop when `env_caveWonders_amb_grabLip_1` ends; `Stop Trigger` values it sends come from curves and the music module.
- A one-shot with under 0.5 s left gets no FMOD stop at all, as in S1.
- The port's bridge sends these stops as immediate under `EngineRules.minecraft2` (`immediateStops`); the engine and the native mixer then stop the instance at once.
- A chore sound's start position is S1's rule: `env_caveWonders_amb_grabLip_1`'s riser (block from −1.516 s) gets `setTimelinePosition(1516)` just before its start, the frame after the chore starts.

## Footsteps [EXE2 0x1405d7b10, 0x1405d7bc0] [ORACLE2 ep201 Treasure Room Intro]

- Footsteps2 (vtable 0x140ce3010, update 0x1405d7b10) is S1's: each foot monitor (0x1405d7bc0) takes the foot node's world position into the agent node's frame and plays a step through the sound system's play when the foot falls below Min Height after rising above Max Height. [EXE2 0x140ce3010]
- The monitor reads the node's world transform as it stands (recomputing only a dirty node, 0x140090640), without mixing the skeleton first. [EXE2 0x1405d7c29, 0x1405d7c35]
  - For a drawn agent it sees the pose of the last frame.
  - For an agent off screen it sees the pose of the last frame whose render step mixed its skeleton ([frame](frame.md) "Skeletons mix only for drawn agents"); its root node is this frame's.
- Each step's play request comes from the Periodic step and starts in the next frame's sound frame; in the treasure room every one of the intro's footsteps is asked for one frame after the frame where the port's monitors see the step in this frame's pose, and starts the frame after that.

## What starts when, against the frame of the request

| Source | Asked for | Starts |
|---|---|---|
| Chore sounds and voices | the controllers' update of frame N | frame N |
| Music, emitters' volumes and parameters, and other module properties a chore writes | frame N's chore values | frame N + 1 |
| Lua's plays (`SoundPlayEventByName`, `SoundPlayEventByGuid`), sounds of chores Lua plays | frame N's scripts | frame N + 1 |
| Footsteps | frame N's Periodics, from frame N − 1's pose | frame N + 1 |
| Event emitters' plays | their agent's setup | their list's turn, one per frame |
| An event emitter's stop when its agent goes | the agent's destruction in frame N's scripts | frame N + 1 |
| A music fade-out's end | the controller reaching 0 in frame N | its end flag in frame N + 1, the stop then |
| A music fade-in's first step | its FadeIn in the sound frame of frame N | frame N + 2 (frame N + 1's update only clears the controller's update flag) |

- All rows are [EXE2] in structure (the frame and sound frame order above) and [ORACLE2 ep201 Treasure Room Intro] in their frames.
