# S2's new walk animator (Walk Animator 2) and its blend graphs

How Minecraft2.exe walks the player under direct control: DirectControl.lua writes two keys, the walk animator turns them into blend-graph parameters, requests and a steering yaw, and the Mover moves the player by the playing clips' root motion.
S1's walk animator, pathing and walk boxes are in [walking](../telltale/engine-api/walking.md); the file layouts of `.bgm` and `.bgh` in [data-files](data-files.md).

## The Lua side [LOCAL DirectControl.lua, Minecraft2Navigate.lua]

- With "Player - Use New Walk Animator" (Player.prop: true) DirectControl.lua moves nothing itself: each frame of a held stick it writes "Player - Current Direction" (the signed angle in degrees from the agent's forward to the stick's camera-relative world direction, `-dirSign * DegreesBetweenVectors`) and "Player - Current Speed" (the stick vector's squared length: 1 for one key or a full stick, 2 for two keys), and 0 and 0 on the first centred frame.
- The keys are mapped by Minecraft2Navigate.lua: W/A/S/D, the arrows and the d-pad set `DirectControl_SetDPadDirection`, the left stick `DirectControl_SetJoystickDirection`, Shift and the right bumper or trigger `AgentSetRunning`.
- `DirectControl_Enable(false)` removes both keys, so the player's own defaults (−1) show through, and calls `SetFreewalkEnabled(false)`.
- `AgentSetRunning(agent, b)` sets the walk animator's running byte (+0x2cc) and nothing else. [EXE2 0x1404c4830]
- `SetFreewalkEnabled(b)` and `GetFreewalkEnabled()` write and read one global flag. [EXE2 0x140497150, 0x1404971a0]
- Measured: the keys reach the walker in the frame after the stick changes, as DirectControl's thread writes them in the script step. [ORACLE2 ep201 Beacon Town - Freewalk, `$MCSM_DATA/evidence/walkin/oracle/drive2`]

## The frame [EXE2 0x1401271f0, 0x14039b8f0, 0x14039bb70, 0x1403a07b0]

- The walk animators' pre-pass runs after the NavCams and before `Mover::UpdateAll`; the update runs after the DlgManager.
- dt is the frame time in float times the scene's time scale.
- The pre-pass steers a walker while it is active (IsActive(2), [EXE2 0x1403a3210]): "Player - Use New Walk Animator", the free-walk flag, a Locomotion controller, "Player - Current Speed" not −1 (±1e-6), no chore holding the agent's absolute placement and no path on its PathMover.
- The update, for an active walker, only fades the S1 forward clip out; otherwise it runs S1's walk animator and fades the Locomotion controller out at dt / "Walk Animation - Fade Out Time" (0.1), resetting its manager at 0.

## Steering [EXE2 0x1403a70e0, 0x1403a5100]

- dtS = dt × the manager's mfRunSpeedScale (1.8) while running, else mfWalkSpeedScale (1.333).
- The forward and desired forward velocity keys are Current Speed × "Walk Animator - WalkSpeed" (1.0805025); lateral velocity 0.
- Manual steering runs while the manager is looping, or past a start graph's "STICK CONTROL ON" point and not stopping:
  - the yaw step is −sign(dir) × lerp(mfMinManualSteeringVelocityInDegrees 100, mfMax… 700, |dir| / 180) × dtS degrees, never past dir, as a quaternion the Mover applies;
  - "Walk Animator - Lean In" moves toward −50 × clamp(dir / 90) (0 under 0.1) at lerp(mfMinLeanInPercentVelocity 50, mfMax… 100, |x|) × dtS, clamped to ±100;
  - "Walk Animator - Angular Distance" and "Angular Velocity" are 0.
- Otherwise Angular Distance is −dir in radians, Angular Velocity that over dtS clamped to "Walk Animator - Max Angular Velocity" (50°), and Lean In decays at lerp(200, 300, |lean| / 90) × dtS.
- The loop's steering yaw is checked against the exe to the frame: 11.41, 9.72, 8.28, 7.05, 6.01, 4.56° for a 47° turn. [ORACLE2 ep201 Beacon Town - Freewalk, `evidence/walkin/oracle/keys1`]
- A frame with speed ≤ 1e-6 counts toward "Walk Animator 2 - Max Frames No Input" (3); the walker keeps walking until the counter reaches it, so the stop starts on the third frame without input.
- Walking: the Locomotion controller fades in by dtS / "WA2 - Fade In Time" (0.1); from idle or a stop the manager is asked to start (start, then loop); a stop that reached its hold point is dropped when the manager's update reports its end. At full weight the walk animator's idle is paused at 0 and the manager's idle (StandA, −1001) set to 0.
- Stopping: the manager is asked to stop until it can fade out; then the Locomotion controller fades out over "WA2 - Fade Out Time" (0.5) of dtS, the state is set inactive with the held stop kept current, and the manager's idle fades in over "WA2 - Idle Fade In Time" (0.5); once idle, ResetToInactive zeroes the graphs' weights.
- The Mover flag 0x10 (the root orientation re-based, so the clips' yaw never turns the player) is set while steering. [EXE2 0x1403a7f18–0x1403a7f88]

## The blend graph manager [EXE2 0x14039f6b0, 0x1407c60c0, 0x1407c6810, 0x1407c65b0, 0x1407c7480, 0x1407c9350, 0x1407c91e0, 0x1407c94a0, 0x1407c8c30]

- The "Locomotion Blend Graph Manager" key's callback (for a shown agent) makes the owner controller (−549, looping, length 1, contribution 0), the manager instance, one controller per graph ("Jesse Freewalk Start/Loop/Stop", −549, length 1, parent the owner) and one per entry (priority 100000 − index, parent its graph), and plays the manager's idle clip at −1001.
- The state is derived after every change: 1, 3, 5 while cross-fading into a start, loop or stop; 2, 4, 6 while one plays; 0 with none (a stop the walker set inactive stays 0).
- Requests: a start clears the queue and queues the start and the loop; the loop is queued only behind a start; a stop is queued once; a later input removes queued stops.
- With no current graph the next queued one becomes current at once at weight 1.
- Otherwise a queued graph takes over only while the current graph's open ease-out window is one it eases in through (the queue scanned front first): it is put at the current priority + 1 and fades in over mfTransitionTime (0.1) of dtS, w = 1 − left / 0.1, the current one staying at 1.
- During the cross-fade the incoming graph's phase is pinned each frame to the same fraction of its ease-in window as the current graph's phase is through its ease-out window; the current graph keeps playing and its fraction keeps moving (not clamped).
- At the end the old graph is reset and the new one is current at −549.
- Checked: every hand-over, fade and stop of a scripted drive lands on the exe's frame. [ORACLE2 ep201 Beacon Town - Freewalk, `evidence/walkin/oracle/drive2`]

## A blend graph [EXE2 0x1407c0bb0, 0x1407c0280, 0x1407c4590, 0x1407c4840, 0x1407c4b10, 0x1407c5400, 0x1407c5880, 0x1407c2220, 0x1407c59b0, 0x1407c2800, 0x1407c2cc0]

- An entry's correspondence points are sorted by time; of points with one time the last stays.
- The parameter is the float key mParameters[0] read on the agent (start: Angular Distance; loop: Lean In); a looping graph reads it every update, a non-looping one once per activation (a stop request makes the stop read it again).
- Undamped (mDampen false in all three graphs), the weights interpolate linearly between the two keys of the trailing `KeyframedValue<int>` around the parameter, each key's value an entry index; past either end the end key's entry alone.
- When the weights change, the phase becomes Σ w·t over the entries and the master points' times Σ w·tᵉₖ.
- Each update the phase advances by dtS (wrapped at the last master point for the loop; held at a point with mFlags 8 or the end for start and stop) and each entry's time is the phase's place in its master segment mapped into the same segment of the entry's own points.
- Passing a point with mSteeringFlags 1 turns steering on, 2 off.
- The open ease-out window is the most recent ease-out start, walking back from the phase's segment, not closed by an ease-out end since; with no window the fraction is 1.
- The stop graph's only entry is `skM1_loco_jesseStop.chore`, four stops in one; its resources take the chore time through their `Time` curves (a fraction of the resource length) and their `contribution` curves.

## Mixing [EXE2 0x14066d9e0, 0x14066fc20, 0x1407c1162, 0x1407c12ba, 0x14093b340, 0x14093c2c0, 0x140937d90]

- A priority group mixes Σw·v / Σw at weight max w; the agent's mixers combine groups from the lowest, each higher one lerped in by its weight over the largest.
- The graphs' own mixers have flag 0x800000, which combines groups as ΣW·v / ΣW: a graph's entries (each its own group) give exactly w₀·clip₀ + w₁·clip₁, per bone and for the root.
- A graph's mix enters the agent's mixers under its controller at that controller's own contribution; the owner controller is in no mixer, so its fade only switches the graphs off below 1e-5.
- During a cross-fade the agent gets lerp(current, next, w).

## Root motion [EXE2 0x1407c0e98, 0x1403bf3d0, 0x14093b83d–0x14093b890, 0x1402c8620, 0x1402b4580, 0x1403be6b0, 0x1403a0ef0, 0x1403a2f50, 0x1403a3a80]

- The entries' controllers carry flag 0x10000000, so a clip's absoluteNode goes to the Mover's velocity mixer and is read as its derivative at the clip's time:
  - on a linear segment, velocity = rotate(conj(q_left), t_right − t_left) / (time_right − time_left) in metres a clip second, orientation slerp(q_left, q_right, s), identity exactly on a key;
  - zero before the first key, past the last and on a stepped key.
- The Mover adds rotate(node rotation, velocity) × dt × the speed scale (only while the walker is active) to the anchor, turns it by the change of the mixed root orientation since the last frame (identity while the current graph is cross-fading or flag 0x10 is set), then by the steering yaw.
- A node another writer moved since the Mover's last write keeps that place (not during a start).
- While the manager is not inactive the place is clamped onto the agent's walk boxes ("Walk Animator - Walk Boxes", else the scene's) as `WalkBoxesPosOnWalkBoxes(pos, 0, wb, 1)` does: radius 0, so the player slides along an edge and reaches half a metre further than a path (Walk Radius 0.5) stops. "Walk Radius" is not read here.
- Checked: the loop walks at 2.1790 m/s (the walk clip's 1.6346 × 1.333), runs at 2.942 m/s (× 1.8); a stop's settle at 0.8127 m/s. [ORACLE2 ep201 Beacon Town - Freewalk]

## Not traced

- "Walk Animator 2 - Use Walk Animator 2 For Pathing" (false for Jesse: paths stay on the PathMover), the Chored Movement manager and the vertical free walk (`AgentTransitionBGM`, `AgentSetBGMTransitionTarget`; no Ep201 script calls them).
- Stop On Walkbox Collision (off for Jesse) and the algorithmic head turn (off in skM1_jesse_walk.bgm).
- A start whose input arrives on the last frame of the walk's fade-out: the exe's first moving frame doesn't turn (its held stop is still current and the start begins as a cross-fade), the port's does; the turn lands a frame later in the exe. [ORACLE2 ep201 Beacon Town - Freewalk, drive2 frame 353]
