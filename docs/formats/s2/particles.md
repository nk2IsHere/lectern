# S2 particles: Minecraft2.exe's emitters, buckets and draws

How Minecraft2.exe spawns, simulates and draws its particles, and where that differs from S1's ([particles](../telltale/visual/particles.md)).
The port is `packages/mcsm_particles/lib/src/minecraft2/` and `packages/mcsm_look/lib/src/render/builder/particle_state.dart`, `particle_draws.dart` ([s2](../../areas/s2.md) "The look").
Tools: `research/2026-11-10/particles/` (`particle_programs.dart`, `shader_effects.dart`, `particle_maps.dart`).

## Files [LOCAL particle_maps.dart]

- `.particle` and `.sprite` keep S1's classes (ParticleProperties: per animation 1024 × 12 baked floats; ParticleSprite: the atlas grid, sprite size, blend mode, frame runs).
- The 161 S2 `.particle` files embed their maps as 1024-wide R8G8B8A8 (surface format 0x0a) or RGBA16F (0x22) textures, one row per animation: every 8-bit texel is round(clamp(f, 0, 1) · 255) of its float, every half the float rounded, so the maps can be made from the floats given each map's format.
- 127 files carry a fourth map (Rotation 3D) whose texels are all (0, 0, 0, 255); 7 carry none.
- Every Ep201 sprite has blend mode 1.

## Keys [EXE2 0x140625f50, setters 0x140629190–0x14062bff0]

- `module_particleemitter.prop` has 181 keys (S1: 79), each name a string the exe hashes at start (static initialisers `lea rdx, name; lea rcx, symbol; jmp 0x140114b30`).
- Ep201's emitters set S1's keys and Velocity Turbulence Force and Speed, Global Drag by Speed, Time Scale, LOD Platform Low, Inherit Agent Rotation, Lighting Enable and Contribution, Particle Group, Fade Far, Sprite Animation Type.
- The setters clamp and convert as they store: Time Scale ≥ 0; Global Life Update ≤ 0 stores 0; Global Drag ≤ 10 (negatives allowed); Drag by Speed ≥ 0; Max Particles Scale ≥ 0; Spawn Rate Scale Min ≥ 1e-4; lifespans ≥ 0.001; PP Rotation and Rotation Speed × 0.017453292; Geometry Rotation × π/180; Velocity Turbulence Speed ≥ 0.001; Velocity Timescale Modifier ≥ 0; Lighting Contribution in [0, 1].
- Any twist key set halves the spawn scale [EXE2 0x14062aba0].
- Module defaults that differ from S1's: Sprite Animation Cycles 1 (S1 0).

## VFX groups [EXE2 0x1405c7290, 0x1405c78e0, 0x1405c9150, 0x1405cba70]

- `module_vfx_group.prop` has `Emitters - …` keys for about 40 emitter keys, each at a module default that means unset (−1, 0, a zero vector, the identity).
- A group key set away from its default replaces that key of every emitter the group owns (`Emitters - Spawn Volume Offset`'s setter 0x1405c78e0 compares the vector with the unset one and pushes it as `Emitter - Spawn Volume Offset`); setting it back restores the emitters' own [INF for the keys besides the vectors traced].
- `fxg_torches.prop` sets Local Rotation (−90° about X, so the cone's +Z points up), Spawn Volume Offset (0, 0, 0.15) and Geometry Camera Bias 0.1: the recap's torch flames sit 0.15 above the group agent, 0.1 towards the camera. [ORACLE2 ep201 recap: tag disclaimer, eid 4060]
- Emitters - Enabled calls each emitter's Enabled setter; Enable Type 2 and 3 enable only picked emitters [EXE2 0x1405c7fd0]; Emitters - Effect Scale Rand, when set, takes one draw from the group's own generator [EXE2 0x1405cba70].
- `Emitters - Trigger Enable` (EnumEmitterTriggerEnable: 1 None, 2 AgentVis, 3 AgentVisInvert, 4 Default; the group's default 4, an emitter's 1) set away from 4 is pushed onto each emitter's `Emitter - Trigger Enable` and each nested group's; set back to 4 restores theirs [EXE2 0x1405cae80]. With AgentVis or AgentVisInvert an emitter's Enabled callback runs with its agent's visibility, or its inverse, whenever the visibility changes (and when the trigger is set); with None or Default with its own `Emitter - Enabled` [EXE2 0x14062a8e0, 0x14062f440, 0x140629110].
- `VFX Group Properties` lists groups the agent's group owns: each a group of its own (`module_vfx_group.prop`), on the same agent, with its own `VFX Properties` [EXE2 0x1405cab90]; the owner's Trigger Enable reaches their emitters through them. Ep201: `obj_destructibleTntBlock` (fxg_explosionTNT) and `skM0_creeper201` (fxg_explosionCreeper), both AgentVisInvert, so their explosions burst when the block or the creeper hides; the swords (`obj_swordDiamond201`, `obj_swordGold201`) are AgentVis; the treasure room's `obj_heartRedstone` sets its own emitter's AgentVisInvert. [LOCAL every Ep201 prop and scene]
- The Enabled callback runs on a change of what it is asked: a burst that finished and disabled its emitter (Respawn Delay < 0) stays off until Enabled or the trigger changes again. [EXE2 0x140629190, 0x14062f440] [INF the other owner keys pushed onto nested groups as Trigger Enable is]
- Each `VFX Properties` entry is an emitter of its own, set up on the group's agent over the entry's prop file, which holds its keys (the group's set keys pushed over them); the agent's visibility callback reaches it as an emitter's own, where `Use Agent Visibility` alone sets its render object's visible flag. [EXE2 0x1405ca9f0, 0x140625f50, 0x1406290c0]
- A hidden agent's own group's entries draw nothing, though an entry's file keeps `Use Agent Visibility` false: Ride C's `obj_sparkShulkerSnow01` (the shulker's spark, a VFX group owning `fx_shulkerTrail.prop`, Enabled and Use Agent Visibility false in the file) draws its trail while it flies and nothing where it lies parked and hidden, also after its `Emitters - Enabled` is set false and true again there.
  The entries of the groups it owns through `VFX Group Properties` keep their file's rule: the TNT block's explosion (above) draws while the block hides.
  How the exe hides them is not traced (the group's render object over its own entries' is the likely way).
  [ORACLE2 ep202 Wonderland Ride C debug start: `$MCSM_DATA/evidence/ep202t/oracle/rcpile` frames 4800–4806, `oracle/rcen` frames 6738–6762]

## Random numbers [EXE2 0x14032bdd0, 0x14032be70, 0x14032bf10, 0x140629190]

- Each emitter has its own xorshift128 (state (123456789, 362436069, 521288629, 88675123) at construction), returning the new w.
- Seed(s) sets the state to (s, s², s³, s⁴) mod 2³².
- Floats: RandRange(lo, hi) = float(u32) · 2⁻³² · (hi − lo) + lo, Rand(k) = float(u32) · 2⁻³² · k, RandInt(lo, hi) = lo + u32 mod (hi − lo + 1) [EXE2 0x1405cbee0, 0x14062f530, 0x14062f500].
- The Enabled callback fires at setup, before the first update, so the first velocity turbulence draws from the seeded generator.
- Every disabled → enabled change of `Emitter - Enabled` seeds it from `Emitter - Random Seed`, or from QueryPerformanceCounter's low dword when that is 0 (every Ep201 emitter), then resets the spawn timers, sets the accumulator to 0, adds RandRange(0, 0.99) with Randomize Initial, draws the emitter time and a sprite frame.
- So where a particle lands differs from launch to launch in the shipped game (the oracle harness pins the clock seeds; [oracle](../../areas/oracle.md)); the port seeds a 0 from the emitter's name.
- A spawn's draws, in order: life, scale (a particle rejected here takes no more), the volume (one raw draw, then box 3 + 1 + 1, sphere and cylinder 3), the cone (2), intensity, alpha, colour (only Random_Lerp and Random_Discrete with two or more colours), bounce, twist, twist speed, speed, the property animation, the sprite animation, rotation; after the loop one Rate Scale draw.

## The emitter update [EXE2 0x1406230f0]

- The render frame runs every scene's particle manager (Scene::UpdateParticles 0x1400ca7f0 from 0x140130ea0) on the main thread: particle groups, every emitter's update, the VFX groups; then each bucket's simulation and fills run as jobs.
- dt is the frame step times Scene Time Scale (0 for an inactive scene); the bucket's is clamped to 1 s [EXE2 0x1400ca80e, 0x1407ebd3b].
- The effective time scale is Time Scale plus the emitter's speed times Velocity Timescale Modifier; the spawn step is dt times it.
- The emitter world is the agent's translation, its rotation only with Inherit Agent Rotation, then Local Position and Local Rotation [EXE2 0x1406244d3, 0x1406245f6].
- MaxCount M = round(Max · LOD count · Max Particles Scale) · round(Stride · LOD stride), round(x) = floor(x + 0.5) [EXE2 0x140635440].
- Rates: with M > 0 and Spawn Rate < 0, M / Burst when 0 < Burst < the longest life, else M / life · Life Update (pool M); with Spawn Rate > 0, Rate · Life Update (pool trunc(rate · life)).
- The accumulator: a respawn wait counts down first; a finished burst (Burst ≥ 0 and its elapsed time past it) disables the emitter when Respawn Delay < 0 and nothing of it lives, else starts a respawn wait; Pre Roll adds the longest life to one step per enable; Spawn Delay holds spawning; an instant burst (Burst < 1e-6) sets the accumulator to the pool; otherwise rate · Rate Scale · step is added, capped at M for an automatic rate.
- The spawn loop takes trunc(acc) particles, each aged step − (i + 1) · step / acc, and stops when its counter reaches M; t = counter / (M − 1) shapes the sweeps and the linear scale and alpha.
- LOD keys apply only below render level 0, which the PC runs at [EXE2 0x1403db8b0] [INF the shipped level].

## The spawn [EXE2 0x14062d020, 0x14062cde0, 0x14062e980]

- life = RandRange(min, max); scale = ((RandRange(min, max) · eff − lin) · Scale Randomization + lin), lin = (min + (max − min) · t) · eff, eff = Effect Scale.
- The volume uses Size and Offset unless both are zero, then the extents ((max − min) / 2, centre); a box halves the size again, so an extents box spans ± (max − min) / 4.
- Shapes: per axis RandRange(0, sweep) · R + sweep · t′ · (1 − R) + sweep offset; a box maps each into [−1, 1] and pushes one random axis to a face by Thickness; a sphere takes acos(fmod(z, 2) − 1) as its polar angle; a cylinder's height is not wrapped.
- The cone points along local +Z: z = Rand · (1 − c) + c with c = cos(angle / 2), the ellipse factors the two angles' ratios, then pulled towards the spawn point's direction by Direction from Position (not renormalised).
- Velocity: the cone times speed through the emitter world (lerped from last frame's world by the particle's place in the frame), plus Inherit Velocity times the emitter's velocity, plus the turbulence.
- Colour: the PP Color set by type (2 lerp, 3 discrete, 4 burst life, 5 index, 6 key control), times intensity, alpha times the colour's; stored × 0.5.
- Rotation (2D): RandRange when min ≠ max, × Rotation Scalar; speed likewise, its sign flipped when Random Dir and Rand(1) > 0.5, divided by life.
- The 3D rotation path (Particle Agent 3D Rotation, a quad or strip, or an oriented streak, decided only when the Geometry Type setter runs, so not for a default sprite) keeps a quaternion per particle (the vertex's NORMAL1).
- Under Particle Agent 3D Rotation that quaternion starts from the agent's world rotation: at the sea temple's exit (`env_seaTempleExterior_cs_EXIT_1`, 2.2 s) the shockwave bucket's four quads carry fx_shockwave's (0.7071, 0, 0, 0.7071), turned 90° about X so they lie flat, and fx_shockwave01's (0.0046, 0, 0, 1.0), with no angles of their own; how the angles' rotation composes with it is not traced [INF agent first]. [ORACLE2 ep201 Sea Temple Exterior: `$MCSM_DATA/evidence/s2r/oracle/rest2-exit.zip`, eid 3307, stride 76]
- Sprite frames: an animation of the emitter's set (or of all), its rate frames · Cycles / life when Cycles > 0, else Sprite Animation Rate; Type Random takes one fixed atlas frame.
- AddParticles pre-advances a new particle by v · age0 (the Particle Group's force, none in Ep201, would add ½ G age0²), not its rotation [EXE2 0x14080ef50].

## Particle sources [EXE2 0x14062cc80, 0x14062cd60, 0x14062d7bf, 0x14062e5e3, 0x1406252e8, 0x140625950, 0x140625afa, 0x1407fdb20, 0x1407fdcb0, 0x140801dc0]

- `EnumEmitterSpawnShape`: 1 Box, 2 Sphere, 3 Cylinder, 4 ToTarget, 5 Particle, 6 ParticleInterpolate, 7 Bones, 8 BoneBoxes; `EnumEmitterParticleCountType` (`Emitter - Max Particles From`, emitter properties +0x144): 1 Max Particles, 2 SpawnVolParticleCount. [LOCAL exe strings]
- `Emitter - Spawn Volume Agent` (properties +0x150) names the source agent; its setter marks it changed, and the next update resolves it, the emitter's own agent standing in when the name finds none. The source emitter is that agent's ParticleEmitter, its bucket the emitter's (+0x38). [EXE2 0x140629840, 0x140623a98–0x140623b8d, 0x14062cc80]
- With Max Particles From 2 the source bucket's live count stands for Max Particles in MaxCount, 0 when the source agent has no emitter: an emitter with no source spawns nothing. [EXE2 0x14062cd60, 0x140635440]
- Shapes 5–8 take a volume point of three plain randoms in [−1, 1] (no sweeps), one axis (a random modulo 3) pushed to a face, ±1 by a fourth random's rounding, by Thickness. Shape 4 takes the box's. [EXE2 0x14062d7bf–0x14062d8ec]
- Shapes 5 and 6 then pick from the source bucket, p = fmod(RandRange(0, sweep x) · randomization x + sweep x · t′ · (1 − randomization x) + sweep offset x, 1): shape 5 its particle at round(p · (n − 1)), shape 6 those at floor(p · (n − 1)) and the next, blended by the fraction, failing when the next is past the end. An empty bucket fails the spawn (the particle is not made); a source agent without an emitter keeps the volume point alone. [EXE2 0x14062e5e3–0x14062e6b5, 0x1407fdcb0, 0x140801dc0]
- The picked particle's place and velocity are the bucket's (in the world, or through the bucket's own transform), its colour and size returned with them. Its place goes through a 4×3 transform of the emitter's properties (+0x50) and the emitter's local rotation and position before it joins the volume point [INF: the transform taken as the inverse of the emitter's world, so a world-space emitter's particle stands on its source particle]. [EXE2 0x14062e753–0x14062e86e]
- `Emitter - PP Inherit Particle Velocity` (+0x49c) adds that share of the source particle's velocity after the emitter's own inherited velocity and scales the cone's speed by Effect Scale + (1 − Effect Scale) · inherit in place of Effect Scale; `PP Inherit Particle Scale` (+0x4a0) takes the size to own + (source · own − own) · inherit; `PP Inherit Particle Color` (+0x4a4) blends a colour from the source particle's [INF: how 0x140630020 applies it; no Ep201 or Ep202 emitter sets it, and the port leaves it out]. [EXE2 0x1406252e8, 0x140625950, 0x140625afa, 0x14062e6b8–0x14062e74b]
- Ep202's only user is Wonderland's `fx_fireworkExplosionTrails` (shape 5, Max Particles From 2, Stride 3, Inherit Particle Velocity 0.5, its Spawn Volume Agent `fx_fireworkExplosion`): its trails follow the explosion's sparks, and it spawns nothing at its own place below the camera. Ep201's guardian beam (`fx_guardianBeamBubbles`, `fx_guardianBeamSegment`) uses shape 4.
- Shape 4's reach is the target agent's world position less the emitter's (+0x78), and the volume point takes the sweep's z share of it; the particle then stands at that point plus the emitter's position, not through the emitter's matrix, while its direction still turns with the matrix. So the guardian's bubbles lie along the line to the target whatever way the beam agent faces. [EXE2 0x140624fb2–0x140624ffa, 0x14062daf2–0x14062db65, 0x140625872–0x1406258a7]

## The simulation [EXE2 0x1408a8c10]

- Per particle with h = dt · the emitter's time scale: age += Life Update · h; a particle dies at its life (swap-removed).
- Velocity first: v += Global Acceleration · h; then p += Speed Weight · h · v (S1 moved the position first).
- Drag: v += v · (−Drag / size) · h; Drag by Speed takes m = s² · 0.615 · Drag by Speed · 0.47 · size off the speed s, without dt.
- World-space buckets add the emitter's teleport jump.
- Velocity Turbulence is the emitter's random walk between random unit directions (rate Speed · (0.5–2), magnitude Force with Force Randomization), turned by Turbulence Direction, added to new particles' velocity only [EXE2 0x14062c310].

## Affectors [EXE2 0x14061a1a0–0x14061a53d, 0x140619800, 0x1407e1e70, 0x1407e2130, 0x1407e2c40, 0x1408a8c10] [LOCAL every Ep201 scene]

- `module_particleaffector.prop` has 16 keys: `Affector - Groups` (a set of particle group symbols), `- Enabled`, `- Inherit Agent Scale`, `- Type`, `- Attachment Node`, `- Local Position`, `- Local Rotation`, `Force - Strength`, `Attractor - Strength`, `- Life Drain`, `- Max Distance`, `KillVolume - Extents`, `- Kill Inside`, `Collider - Bounce`, `- Life Drain`, `- Size`.
- `Affector - Type` (EnumParticleAffectorType) runs from 1: Force, Attractor, KillPlane, KillBox, CollisionPlane, CollisionSphere (a Size with three equal axes; otherwise an ellipsoid), CollisionBox, CollisionCylinder; the module default is 2.
- An emitter joins the group its `Emitter - Particle Group` names, and the group's buckets meet every enabled affector whose `Affector - Groups` holds it; the group keeps one list per kind (and the Forces' sum as its force), rebuilt when an affector changes.
- Ep201 has three: `fx_dripCollider` (a collision plane with Bounce 0, in the tunnels, CaveWonders and the sea temple, for the drips' group `9a176f3bcdbe8bb7`), `fx_heckmouthAttractor` (Strength 5, CaveWonders and BeaconTownOutskirts) and `fx_killBox` (the next-time trailer).
- A collision plane goes through the agent's place moved by Local Position (turned by the agent), its normal n the opposite of the agent's +Z turned by the agent and then by Local Rotation, plus Local Position as the exe adds it (zero in Ep201): `fx_dripCollider`, turned −90° about X at y 0.069, is the tunnels' floor facing down, n = (0, −1, 0); the record holds n, d = −n · place, max(Bounce, 0) and Life Drain (whose setter ignores a negative value).
- The simulation runs the affectors per particle after its age and before its velocity, kill planes first, then the collision planes; the first plane with n · p + d ≥ 0 acts: with v̂ = v / |v| (v itself when |v|² < 1e-20) and c = max(n · v̂, 1e-6), a particle more than t = (n · p + d) / c = 0.1 past along v̂ dies; otherwise p −= (1.01 t + 0.001) v̂ and v = (v − 2 (v · n) n) × the plane's bounce × the particle's PP Bounce × `Emitter - Global Bounce`; with Global Life Update above 0 the age gains life × Life Drain × h and the particle dies past its life (an emitter's event then spawns, `Event Collision Death` for a death and `Event Collision` otherwise [INF which field is which key]).
- A particle that collided this step takes no Global Acceleration, and stops when its new velocity is below 0.05, before it moves.
- The port runs collision planes (`mcsm_particles` `ParticleGroup`, `CollisionPlane`; the frame gathers each frame's groups from the source's affector agents) and keys each world-space bucket by its particle group; attractors, kill volumes, the other colliders and the collision events are not run [INF PP Bounce's draw: a range like the others; every Ep201 emitter keeps it at 1].
- At the tunnels' debug start the drips that fall past the floor die and the rest lie on it until their life ends (8 drawn drips at 4.0 s before, 5 after; the ones gone were under the floor, so the frame's pixels do not change). Where a drip falls is chance in the shipped game too (clock-seeded emitters), so the exe's frames show drips by kind only. [LOCAL route_plan.dart, mcsm_player --plan-replay]

## Buckets [EXE2 0x140632720, 0x1407e9cd0]

- World-space emitters of one setup share a bucket: sort, geometry, pivot, layer and bias, alpha ref and mode, properties, sprite, light group, mask test, particle group and the feature flags.
- Local Space, Force Unique Bucket, a count not from Max Particles, strips and the geometry, colour and target turbulences give an emitter a bucket of its own.
- In the tunnels' capture the dust emitters share one bucket: 153 particles in one draw; the port draws 151 there. [ORACLE2 ep201 Cave Wonders Tunnels, cs_wheresPetra_1 6.933 s: tag pt-mine, eid 3201]

## The vertex fill [EXE2 0x14081e8c0, 0x1407edd90, 0x140889700, 0x140812b20]

- One fill per bucket and view: the particles sorted by key descending (By Distance: far first; Youngest First and Oldest First by age; None: list order), those within (Fade Near End, Fade Far End) of the camera written, four vertices each.
- Depth d = radius + the distance along the camera's forward axis.
- The layout: POSITION f4, TANGENT f4, COLOR1 f4, COLOR0 RGBA8, then NORMAL0 f4 (streaks, Face Direction), NORMAL1 f4 (the 3D rotation path), TEXCOORD2 f1 (lighting), TEXCOORD0 f2: stride 60, 64 lit, 92 for a streak. [ORACLE2 tags pt-mine eid 3201, disclaimer eids 4053, 4060]
- POSITION: the particle's place, moved Geometry Camera Bias towards the camera; w = Global Color Correction.
- TANGENT: (sx cos r, −sy sin r, sx sin r, sy cos r), s = size × Geometry Scale, r = Geometry Rotation plus the particle's rotation (a streak takes Geometry Rotation alone).
- COLOR1: (age / life, the animation row (index + 0.5) / rows, frame + start, next frame + start), the frame fmod(age · rate, count) below count − 0.01.
- COLOR0: trunc(clamp(colour × 0.5 × Global Intensity × Tint) × 255), alpha × fade × Global Alpha.
- NORMAL0: the velocity (the streak's axis), w 0; NORMAL1: the quaternion; TEXCOORD2: Lighting Contribution; TEXCOORD0 (−1, −1), (1, −1), (1, 1), (−1, 1).
- Indices: one shared u16 list, quad q as 4q, 4q+1, 4q+2, 4q+2, 4q+3, 4q.

## Where particles draw [ORACLE2 tags pt-mine, disclaimer, shplaza, water, mbjesse, walk2-struggle] [EXE2 0x1407eab7a, 0x1407ec6fd]

- In the main pass (scene colour and glow mask, scene depth), in the blended list, one indexed draw per bucket.
- Their key is the blended one with the depth field fixed at 0x3ff and sub-index 0: after every blended mesh of their Render Layer (plus Layer Bias).
- State: no culling, depth tested greater-equal (reversed) without writing, target 0 blended by the alpha mode (the sprite's for −1; add 5 one/one) with alpha zero/zero, the glow target masked off; the alpha-test modes draw unblended.
- Program: Particle with PARTICLE_VERTEX_TEXTURE (the PC's path: the vertex shader samples the `.particle` maps), PARTICLE_FACING_3D for a streak, ENV_LIGHTING with Lighting Enable, ALPHA_TEST for the alpha-test modes; the dust draws `Particle s1000 d0`, the torches `s1400`, the recap's lit dust `s1000 d8`.
- Blocks: BufferParticle (atlas columns and rows, pivot, linear-depth alpha scale and bias), BufferObject (identity, or the emitter's world for Local Space), BufferInstance (Alpha Ref), BufferScene and BufferCamera; an unlit bucket a fixed BufferLightEnv (fog off: min opacity 1, height falloff 1e-4), a lit one its light group's light blocks.
- Textures: the sprite's atlas (sRGB view, its d3dtx sampler: point, wrap), the maps (position and orientation linear, colour point, clamped).
- The pixel shader multiplies texture and colour, mixes the light environment's fog and the scene's colour plane, and multiplies by the camera's exposure.

## Checked against the exe

- The tunnels' dust at cs_wheresPetra_1 6.933 s: one bucket, 153 particles in the exe, 152 in the port, with the exe's program, layout, state and place in the main pass (`mcsm_game` `test/s2_particles_data_test.dart`); sizes 0.010–0.050 (the exe's 0.010–0.050), colour and life spread alike, heights 0.3–8.1 m, median 4.0 (the exe's 0.8–10.1, median 4.9). [ORACLE2 tag pt-mine, eid 3201]
- The recap's portal sparkles and Petra's enchanted sword, at the oracle's captures' chore times along the new-game route: 504 and 9 particles in the exe at cs_Enter_16 45.222 s, 507 and 10 in the port; 389 and 9 at 49.277 s, 386 and 9 in the port. [ORACLE2 ep201 recap: tags shplaza, water]
- At 40.083 s the exe draws the sword's 10 streaks while the sword is off screen; the port culls that bucket by its box. The exe's simulation makes the bucket's box from each particle's place ± ((|PP Scale By Speed| + 1) · size + Render Radius Bias) · Geometry Scale · the Geometry Scale property modifier (1 unless a modifier drives it), narrower than the port's (twice the size, plus the `.particle` offsets and the camera bias), so the box's size does not explain the exe's draw; how the exe culls a bucket is not traced. [ORACLE2 tag mbjesse] [EXE2 0x1408abae0–0x1408abbb5, 0x1408abc6c, 0x14062b1b0, 0x14062b1d0, 0x14062b680, 0x14062f204]
- The tunnels' torches, smoke and dust at 887 s of the caves drive, against the exe's frame of the same moment (`$MCSM_DATA/evidence/particles/sbs/t887_torch.png`, `t887_full.png`: exe | before | after): the flames and smoke match in place, colour and size. The exe's bright white motes near the camera there are the TNT blast's light smoke (`fx_explosionSmokeLight`, with `fx_explosionPuff` and `fx_explosionSmokeDark`): `obj_destructibleTntBlock` is a VFX group whose `VFX Group Properties` own `fxg_explosionTNT`, its Trigger Enable AgentVisInvert, so the explosion bursts when the blast chore hides the block; the port ran neither nested groups nor triggers. It now draws them (`$MCSM_DATA/evidence/look2/sbs/blast_27540.png`: exe | before | after at the blast, the port's 885.8 s; where each puff flies is chance; `blast_27585.png` is the motes' frame, which the port's replay of the old route no longer reaches on the same shot). [ORACLE2 ep201 new game with the caves drive, frames 27540, 27585]
- The recap at cs_Enter_16 45.222 s: Petra's sword sparkles as the exe's (`sbs/recap56_sword.png`). [ORACLE2 tag shplaza]
