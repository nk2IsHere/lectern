# Particles (S1)

This file covers S1's particle files (`.particle`, `.sprite`), the particle emitter's spawn and simulation, how the exe draws particles, VFX groups, and the behaviours checked against the running exe.

## `.particle` (`ParticleProperties`) [LOCAL 102/102 byte-exact]

- After its 4 members a `.particle` has a custom tail written by SerializeAsync. [EXE 0x9e63a0]
  Per animation it holds an optional embedded `Animation` (unused in S1) and optional `ParticlePropertySamples` (`i32 n`, then `n × 48` bytes).
  Then come up to 4 embedded `T3Texture` headers, whose pixels are in the async section.
- The samples are 1024 × 12 f32 per animation over normalised life, sample k at t = k/1023. [LOCAL]
  Floats 0–2 are a position offset, added before the world matrix; float 3 is unused.
  Floats 4–7 are a 2×2 corner matrix (o0, o1 | o2, o3); a plain scale s is (s, 0, 0, s).
  Floats 8–11 are an RGBA multiplier.
- The embedded textures are GPU copies of the samples, within 0.002. [LOCAL]
  Texture i, row a holds floats 4i..4i+3 of animation a.
  The exe's shader samples the textures (`sParticlePositionMap`, `sParticleOrientationMap`, `sParticleColorMap`), not the floats.
- The copies in Ep101–105 store the maps as A8, DXT1 or DXT5 beside the floats. [LOCAL]
- The copies in Ep106 have `mDataFlags` 0 (no floats) and only ARGB8 or A16B16G16R16F maps; `fx_smoke` is 13 KB there against 57 KB elsewhere. [LOCAL]
- The copies in Ep107–108 carry the floats again, with ARGB8 or 16F maps within 0.00196 of them over 202 animations. [LOCAL]

## `.sprite` (`ParticleSprite`) [LOCAL 101/101]

- A sprite is an atlas of `mTextureX × mTextureY` cells.
- `mSpriteSize` multiplies the quad size.
- `mBlendMode` is the blend that an Alpha Mode of −1 uses. [EXE 0x99f332–0x99f344]
- `mAnimations` lists (start, count) frame ranges.

## Emitter [EXE 0x7f1bd0]

The emitter's keys are the 79 of `module_particleemitter.prop`; its update is 0x7f1bd0.

### Spawn rate

- With Max > 0 and Rate < 0 the rate is Max / LifeMax × Life Update per second, and the pool is Max. [EXE]
- With Rate > 0 the rate is Rate × Life Update and the pool is trunc(LifeMax × rate); Max is ignored. [EXE]
- Both rules are at 0x7f2156–0x7f21e9. [EXE 0x7f2156–0x7f21e9]
- An accumulator gets rate × dt each frame. [EXE]
- Enabling the emitter restarts the burst and the spawn counter and adds rand × 0.99 to the accumulator (Spawn Randomize Initial). [EXE 0x7f12d0, 0xc57990]
- Particle i of a frame starts aged `t − (i+1)·t/acc`. [EXE]
- AddParticles pre-advances a new particle by `pos += vel·age0 + ½·G·age0²·SpeedWeight`; the `vel·age0` term ignores Speed Weight. [EXE 0x9a9050, 0x9a9461]

### Simulation

- The simulation step is `pos += vel·dt·SpeedWeight`, `vel += G·dt`, then `vel += vel·(−Drag/maxSize·dt)`, so a negative drag accelerates. [EXE 0x9a85b0]
- A particle is swap-removed when it reaches its life. [EXE 0x9a85b0]
- The simulation runs on the raw frame dt, not scaled by scene time, and runs through a pause. [EXE]
- `Runtime: Visible` false hides the particles but keeps simulating them. [EXE]
- `Emitter - Enabled` false stops spawning. [EXE]
- An agent move faster than Teleport Threshold (as a velocity) carries the live particles along by the jump. [EXE 0x7f1ebd]
- `Emitter - Geometry Rotation`'s setter stores radians (× π/180). [EXE 0x7f147b]
- The bucket simulation and fill run as jobs on worker threads: breakpoints on 0x9a85b0 hit threads other than the main one. [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1]

### Enums [EXE]

| key | values |
|---|---|
| geometry | 1 Sprite, 2 Quad, 3 Streak |
| sort | 1 None, 2 ByDistance, 3 YoungestFirst, 4 OldestFirst (sorted descending) |
| colour | 1 Constant, 2 Random_Lerp, 3 Random_Discrete, 4 BurstLife_Lerp |

- The geometry enum is `EnumParticleGeometryType` (0x5cc540) and the sort enum `EnumParticleSortMode` (0x5cc370). [EXE 0x5cc540, 0x5cc370]
- The sort (0x9a9730) orders by its key descending. [EXE 0x9a9730]

### No live-count cap [EXE]

- The spawn loop never compares the bucket's size with Max. [EXE 0x7f23e0–0x7f3165]
- Its one compare with emitter +0x184 wraps the spawn counter. [EXE 0x7f3142]
- AddParticles grows the particle array by max(4, size). [EXE 0x9a9050]
- So pulsed bursts spawn Max per pulse while earlier chunks still live; `fx_blockBreakEmitter` (Max 2, Burst 0.02 s, Enabled 0.025 s of every 0.1 s) is one. [EXE]

### Spawn shapes [EXE 0x7f06d0] [LOCAL mcsm_particles tests]

- The spawn volume is Spawn Volume Size/Offset, or the Extent Min/Max box with centre Min + size/2, times Effect Scale.
- The box scales its unit point by half the size (the × 0.5 sits in the box branch); the sphere and cylinder scale by the whole size. [EXE 0x7f0cd7]
- With t = counter/(Max − 1), each axis k sweeps `s_k(c) = t·Sweep_k·c·(1 − Rand_k) + rand·Sweep_k·c·Rand_k`.
- Cylinder: angle a = s_x(2π), height z = s_z(2) − 1, radius r = 1 − Thickness + Thickness·frac(s_y(1)) (linear, not area-uniform), point (r·sin a, r·cos a, z). [EXE 0x7f0946]
- Sphere: the same angle, polar angle p = acos(s_z(2) − 1), the unit direction (sin a·sin p, cos a·sin p, cos p) rescaled to r. [EXE 0x7f0ac5]
- The random draws go in the order angle, height, radius.
- `fx_rainEmitter`'s 20 × 20 × 2 cylinder spawns over a 40 m disc, ±2 m high.
- The spawn direction is a cone around local +Z (0x7f0010); the setter that makes its ellipse factors (0x7f0520) is not traced. [EXE 0x7f0010]
- The spawn colour (0x7f01f0) is the colour times the intensity and alpha draws. [EXE 0x7f01f0]

### Spawn randoms come from the engine's shared generator [EXE 0x7f003b, 0x7f0341–0x7f0ebe, 0x7f1303, 0x7f2414–0x7f2ce9, 0x640aa0, 0xda3f94]

- Every random draw of the spawn calls 0x640aa0 with `ecx = 0xda3f94`: life, scale, the volume sweep, the cone, speed, colour, intensity, alpha, the animation picks and rotation. [EXE 0x7f0341–0x7f0ebe, 0x7f2414–0x7f2ce9]
- The Randomize Initial phase on enable steps the same generator. [EXE 0x7f12d0, 0x7f1303]
- 0xda3f94 is the never-seeded generator that also starts the WalkAnimator idles (see [lua-runtime](../lua-runtime.md) "Random numbers"); there is no per-emitter generator. [EXE 0xda3f94]
- So a particle's place depends on everything drawn from the generator since launch: other emitters' spawns (whose per-frame counts follow the frame's dt), idle starts and per-object seeds.
- Two fresh launches into Ep105 Jungle Fortress Night stepped at 1/30 s, one 47 frames later into the chore, are bit-identical in 25 of 30 frames at `amb_hideBehindTree_2` 7.03–8.0 s, because nothing drew from the generator in the extra frames. [ORACLE ep105 amb_hideBehindTree_2]
- A third launch that enabled `obj_swordDiamondJesse`'s emitters for 6 frames 2 s before the chore shows the sword's streaks at other places, and the sword glow and Jesse's idles at other phases. [ORACLE ep105 amb_hideBehindTree_2]
- So where an exe frame shows a given particle is chance; matching it would need every draw since launch in order (about 70 call sites) and the player's frame times.
  See [Q-vfx-particle-spawn-generator](../../../quirks/Q-vfx-particle-spawn-generator.md).

### The emitter's world lags the bones by one frame [EXE 0x7f1bd0, 0x7f201a, 0x7f74f0, 0x99dffa]

- The update reads the agent node's world when the node's `moved` flag (+0x207) is set; the node sets it and the update clears it. [EXE 0x7f201a]
- For an agent on an animated bone the flag is set every frame, but the update runs before the frame's skeleton poses reach the bone nodes, while agent roots have already moved. [ORACLE ep106 swamp tilingStageFour]
- So `obj_swordDiamondJesse` on Jesse's hand gets the hand height of the frame before, with this frame's root motion. [ORACLE ep106 swamp tilingStageFour]
- Particles draw with that world, since the local-space bucket holds the emitter state. [EXE 0x7f74f0, 0x99dffa]
- During a fast swing the streaks hang where the blade was in the frame before; the trail is one frame long, so its length depends on the frame rate. [ORACLE ep106 swamp tilingStageFour]
  See [Q-vfx-bone-emitter-frame-lag](../../../quirks/Q-vfx-bone-emitter-frame-lag.md).
- At the exe's fixed 1/30 s frames, a frame sequence lined up by controller time shows a column of streaks where the blade was in the frame after the swing (tilingStageFour 4.98 s). [ORACLE ep106 swamp tilingStageFour]
- The streak count per frame varies with the spawn's random draws.

### Spawn frame: when a new particle is first drawn [EXE 0x7f1bd0, 0x482ba0, 0x495380, 0x6b2f90, 0x9a9050, 0x9a78a0, 0x9a3420]

- The emitter update runs in the render path: 0x482ba0 → per scene 0x495380 → 0x6b2f90 → 0x7f1bd0. [EXE 0x482ba0, 0x495380, 0x6b2f90, 0x7f1bd0]
- AddParticles stores the spawn's age0 at spawn record +0x78; the fills read the bucket count at +0xfc, the particles at +0x104 and each particle's age at +0x44. [EXE 0x9a9050, 0x9a78a0, 0x9a3420]
- The bucket simulation runs after the emitter update and before the fill, so a new particle is simulated in its spawn frame and drawn one step older than AddParticles left it. [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1]
- A rate-spawned particle draws in its spawn frame: `fx_actorBurn_fire` (automatic rate, Max Particles 1, Pre Roll, Local Space, sprite `fx_mcFireLarge`) keyed Enabled at 3.127 s is added at age 0 in the frame at 3.133 s and filled there at age 0.0333, its flipbook's second frame. [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1]
- With `Emitter - Pre Roll` set false before the key, the bucket is made at the enable without a particle, and the first flame spawns 19 frames later into it and shows in that same frame. [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1]
- So neither a new bucket nor the pre-roll delays the draw; the spawn loop treats instant bursts and rates alike. [EXE 0x7f23e0–0x7f3165]
- An instant burst shows two frames after its spawn: the camera flash `fx_camFlashHitCube` (one camera-filling additive flash, Time Scale 0.533) keyed Enabled at 1.004 s is added at age 0 in the frame at 1.033 s, filled at 0.0356 in the frame at 1.067 s but not shown there, and shows from 1.100 s, three scaled steps old. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
- What holds an instant burst back is not traced. [INF]
  See [KD-ep104-preflash-frame-repeat](../../../known-differences/KD-ep104-preflash-frame-repeat.md) for the frame repeat before the flash.

## Drawing

### Draw state [EXE]

- Blended particles draw in pass 5 `Main_Alpha` with z-test on, z-write off and RGB writes.
- They are unlit and are not in the glow mask.
- The particle pixel shader has no fog term, even while the scene's fog is on (Ep104 Witherstorm Interior: Fog Enabled, near 0.01, far 100, pink). [ORACLE ep104 cs_jesseKillsWitherStorm_1]
- The torch smoke and endermite sparkles of the Ep106 graveyard also draw without fog. [ORACLE ep106 GraveyardTrapStage2 passDownLever]
- The shader pack lists VAR_FOG particle variants, but the traced frames use the variants without it. [LOCAL shader pack]
- Near fade hides particles closer than Fade Near End, 0.5 m by default.

### Colour, size and orientation [EXE]

- Colour = 2 × (spawn colour × 0.5, stored as a byte) × the colour curve × the texture.
- The fill truncates colour × 0.5 to bytes and folds Global Alpha and the fades into alpha; the instance colour is a UBYTE4N. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
  White at Global Alpha 0.767 is (127, 127, 127, 97), so the shader sees colour 0.996 and alpha 0.761.
- The flash's program is vs `mul r0.xyz, c23, v2` / `add r0, r0, r0` / × the colour map at COLOR1, and ps `texld; mul v0; mul r0.xyz, c26.z; max 0`. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
- The quad half-extent is scale × sprite size, so a side is 2 × scale.
- Streak: the long axis is the velocity D, the side is normalize(D × toCamera), and Geometry Rotation 90° puts texture up along D.
- Sprite: aligned to the view plane.
- UV = `((col + (1+cx)/2)/nx, (row + (1−cy)/2)/ny)`.
- Frame = start + fmod(rate·age, count), where rate = count × Cycles / life when Cycles > 0.

### Geometry Pivot [LOCAL shader pack] [LOCAL mcsm_particles test "a sprite pivot moves the corners"]

- Geometry Pivot X/Y is vertex constant c31.zw; c31.xy holds the atlas columns and rows.
- Where the shader adds the pivot depends on the geometry.
- Sprite, with or without Face Direction (vs 3455, 3488, 3521, 3554, 3586, 3602, 3634, 3650), moves the corner before the axes: `c' = c + |c|·pivot` (`mad r2, |r2.xxyy|, c31.zzww, r2.xxyy` on v4).
  The quad stays a square, shifted by pivot half-sizes in its own turned frame, and the particle's rotation turns it about the particle.
- Streak and Quad (FACING_3D, ROTATION_3D: vs 3504, 3570, 3618, 3666, 3682, 3722, 3762, 3802, 3842, 3858) add it to the expanded offset after the axes and the orientation sample: `(X, Y) += |X, Y|·pivot`.
- Shipped sprite pivots: `fx_fireflies` (Pivot X 5, Rotation Speed 800, scale 0.02: a 4 cm square circling 10 cm from its particle; Ep104–106), `fx_flies` (5.5; Ep105–108), `fx_dustParticlesWindy` (5, 5; Ep107–108), `fx_flintNSteelFlames` (Y 1; Ep108). [LOCAL]

### The atlas sampler

- The atlas sampler follows the texture's own T3Texture filter. [ORACLE ep106 swamp]
- Linear textures draw with MIN ANISOTROPIC, MIP LINEAR, MAG LINEAR, WRAP: `fx_fogBlurry`'s `fx_smokeCloudWDBlur` (256², 9 levels) and the fireflies' 4×4 `color_FFFFFF`. [ORACLE ep106 swamp]
- Nearest textures (`fx_mcFlameTorch`, `fx_mcSmoke`) draw with POINT/POINT/POINT. [ORACLE ep106 swamp]
- Point-sampled textures have mips too: the exe creates the shipped chain and samples the nearest level. [ORACLE ep101 treehouse]
  `fx_mcFlameTorch` (8×8 A8R8G8B8, `mNumMipLevels` 4) is created as `CreateTexture(8, 8, Levels = 4, …, D3DPOOL_DEFAULT)` and each level 3…0 is filled from the file; `fx_mcSmoke` (64×8) likewise with 4.
- The torch's instanced particle draw (4-vertex quad, stream-frequency instancing, stride 68) uses sampler 0 MINFILTER POINT, MIPFILTER POINT, MAGFILTER POINT, ADDRESSU/V WRAP, with no MAXMIPLEVEL or LOD bias. [ORACLE ep101 treehouse]
  So a far, minified point-sampled particle samples the nearest smaller level, not level 0.
- The shipped levels are not a 2×2 box filter of the level above: `fx_mcFlameTorch` mip 1 differs from the box of mip 0 in 64 of 64 channels (up to 82 levels), mip 2 in 16 (up to 28); Telltale's tool used a wider kernel. [LOCAL]
- Mesh textures are sampled the same way: 16×16 DXT1 with 3 levels, 64×64 DXT1 with 5 and 1024×1024 DXT5 with 9 all draw POINT/POINT/POINT with WRAP over their shipped chains. [ORACLE ep101 treehouse]
- Point-sampled floors shimmer as the camera steps: in Ep108 `cs_oldBuildersRollOut_18` (2.38–2.46 s) the exe's picture changes in steps every third 1/87 s frame, and the point-sampled floor and hay jump at each step by about 2 % of their luminance. [ORACLE ep108 cs_oldBuildersRollOut_18]
  See [Q-ep108-walls-floor-point-sampling](../../../quirks/Q-ep108-walls-floor-point-sampling.md); the exe's debug-started frame differs in light, see [KD-ep108-arena-walls-debug-start-light](../../../known-differences/KD-ep108-arena-walls-debug-start-light.md).

### Buckets and instancing [EXE 0x6b2ca0]

- World-space emitters of the same setup share one bucket, because the bucket key holds the agent only for Local Space. [EXE 0x6b2ca0]
- The Ep106 swamp's five `fx_fogBlurry` emitters draw as one instanced draw of 140 quads. [ORACLE ep106 swamp]
- An instance is 52 bytes on stream 1: POSITION float4, TANGENT float4 (the 2×2 corner axes), COLOR1 float4 (life fraction, animation row, …), COLOR0 UBYTE4N. [ORACLE ep106 swamp]
- The fog's bulk instance colours are (84, 111, 101, ≈25), and c23 (BufferLights) is (1, 1, 1, 0). [ORACLE ep106 swamp]
- That draw uses the soft-depth particle program without VAR_FOG; the fog particles sit inside the scene fog's near plane. [ORACLE ep106 swamp]

### Soft Depth Test [EXE 0x99dd80, 0x99ddbc–0x99ddcc, 0x67bf16, 0x67c0ad]

- `Emitter - Soft Depth Test` (6d8f6c5aa4794c52) is emitter +0x8b and bucket key +0x3b/+0x73; the module default is false. [EXE 0x99ddbc–0x99ddcc]
- The bucket's program build adds SOFT_DEPTH_TEST (0x400000) when the key's Soft Depth Test or Low Resolution byte is set, with no other condition. [EXE 0x99dd80]
- The vertex shader (shader pack vs 3594) passes z/far via `rcp c5.w`, where c5 is sCameraParams and its w is the camera's far clip: BufferCamera +0x5c ← view +0xf0 ← Camera +0x178. [EXE 0x67bf16, 0x67c0ad]
- The pixel shader (ps 3478, `def c27 = 2000`) multiplies alpha by sat((sLinearDepthMap − z/far) × 2000), where sLinearDepthMap is the opaque view depth / far in an R32F target at the frame's size. [ORACLE ep106 GraveyardTrapStage2 passDownLever]
  So a particle fades out over the last far/2000 (0.3 m at the default far of 600) in front of the opaque surface behind it.
- In the traced frame the endermite sparkles (`fx_enderMiteSparkles`, Soft Depth true, on `fx_mcSmoke`) draw with the soft program sampling the R32F 1024×576 target, while the redstone torch smoke on the same texture draws with the plain program in its own bucket. [ORACLE ep106 GraveyardTrapStage2 passDownLever]
- Emitters with Soft Depth Test set: fx_enderMiteSparkles, fx_enderPearlHit, fx_fogBlurry, fx_smokeBlaze, fx_sparksEnchantedSwords, fx_commandBlockHit_particles, fx_witherstormEyeStab_particles, fx_medallionOrderGlow*, fx_townHallSuck_Bricks, fx_witherstormA, fx_skylandCloudEmitter, fx_lightningFlashWither, fx_dustFootstep. [LOCAL]
- No shipped emitter sets Low Resolution. [LOCAL]
- At the exe's 1024×576 render area the endermite sparkles (point-sampled `fx_mcSmoke`, 64×8, 4 levels) are round 2–3 px dots with a bright centre. [ORACLE ep106 GraveyardTrapStage2 passDownLever]
  The endermites' shadows in those frames come from the type-9 shadow light, see [shadows](shadows.md).

### Visibility

- An emitter agent attached to another agent keeps drawing, and follows that agent, while that agent is hidden; only the emitter's own `Runtime: Visible` gates it. [ORACLE ep105 NewWorld adv_newWorld_mobsFall]
  With `Zombie01` hidden (transient `Runtime: Visible` false, then AgentHide), its attached `fx_actorBurn_fire04` goes on drawing its flame column where the zombie was, over 18 frames.

## VFX groups [EXE 0x817c30–0x8185c0]

`module_vfx_group.prop` has `VFX Properties` (DCArray<Handle<PropertySet>>), `Emitters - Enabled` (46686ae3c8fe15b1, default true) and `Emitters - Effect Scale` (99b055c6a2208bf9, default 1).

- An agent whose props have the module gets a group component of 0x2c bytes (ctor 0x817cb0, added by 0x8183c0): +0 Enabled, +4 Effect Scale, +8 agent, +0xc the handles, +0x1c the emitters. [EXE 0x817cb0, 0x8183c0]
- Its setup registers callbacks on the agent's own set for `VFX Properties` (0x817e80), `Emitters - Enabled` (0x817c30) and `Emitters - Effect Scale` (0x817c70), in that order, then fires them. [EXE 0x8181b0]
- Firing walks the set's callback entries in registration order. [EXE 0x42c6a0]
- `VFX Properties` first removes the old emitters' callbacks and deletes them. [EXE 0x817e80, 0x817d40]
- Then per loaded handle it sets up a `ParticleEmitter` (0x228 bytes, ctor 0x7f38a0) with 0x7f3f10(agent, &handle). [EXE 0x7f38a0, 0x7f3f10]
- That emitter registers its 79 key callbacks on the handle's property set (the shared `fx_*.prop`), not on the agent's, and fires them. [EXE 0x7f3f10]
- Its world comes from the agent's node (agent +0x50) like any emitter's. [EXE]
- The emitters are not agents and have no names; the group owns them. [EXE]
- `Emitters - Enabled` calls the `Emitter - Enabled` setter on every emitter: spawning on/off, Kill on disable, Randomize Initial on enable. [EXE 0x7f12d0]
- `Emitters - Effect Scale` calls 0x7efab0, which writes the `Emitter - Effect Scale` field at +0x188. [EXE 0x7efab0]
- Both fire after the emitters' own callbacks, so the group's values replace the file's; the file is never written at runtime. [EXE]
- Effect Scale 3 on a sword makes new streaks 3× the size and the spawn volume 3× (offset 0.5 → 1.5 m along the blade), as `Emitter - Effect Scale` does. [ORACLE ep106 swamp obj_swordDiamondJesse]
- AgentHide of the agent hides its group's particles: streaks on the blade in the frames before AgentHide(true), none after. [ORACLE ep106 swamp obj_swordDiamondJesse]
  An emitter agent attached to a hidden agent, by contrast, keeps drawing (see "Visibility").
- Local Space works as for emitter agents: the particles move with the weapon, and the emitter world follows a detached sword moved by AgentSetWorldPos in the same frame. [ORACLE ep106 swamp obj_swordDiamondJesse]
- Users of the module in the episodes: [LOCAL]
  Ep101/102 `fxg_townHallDestroy` (dust and explosions, `cs_witherSucks_7`).
  Ep104 `fxg_commandBlockHit` (Effect Scale 1.533 keyed in `cs_jesseKillsWitherStorm_1`) and `fxg_witherstormEyeStab`, plus Ep104–108's recap copies.
  Ep105–108 `obj_swordDiamond`, `obj_swordGold`, `obj_bowA` (enchanted sparkles, Enabled false in the prop, keyed by about 30–55 chores per episode).
  Ep105 `skM0_blaze` (`fx_smokeBlaze`, on by default).
  Ep106 `obj_endermite` (`fx_enderMiteSparkles`, on by default, 40 in the graveyard pit) and `obj_axeDiamondA`.
  Ep108 `obj_swordGladiatorDiamond`, `obj_pickaxeDiamondA`, `obj_hoeDiamondA`, `obj_shieldSlabA`.
- A group emitter's own key callbacks set its Enabled and Effect Scale from the prop file when the emitter is made, before the group's callbacks set them again. [EXE 0x7f5445, 0x42c6a0, 0x8181b0]

## Controller time in harness frames [EXE 0x5fdc61]

- A controller started in frame M shows time 0 in frames M and M+1, because Play's update flag makes the next UpdateAll only clear it; it advances from M+2. [EXE 0x5fdc61]
- The harness's `chore_start` event carries GetTotalTime of frame M, so a chore's controller time in a harness frame is GetTotalTime − t(chore_start) − dt(M+1), with dt = 1/30 s at the harness's fixed step. [ORACLE harness]
- Lined up that way, the sword's world height in Ep106 tilingStageFour agrees with a port capture at no shift (rms 0.05 m over 14 frames, against 0.12 m at ±1/60 s). [ORACLE ep106 swamp tilingStageFour]
- Two of the exe's 16 frames there (tilingStageFour 5.080 and 5.380 s) repeat the previous frame's pose exactly while the chore time advances. [ORACLE ep106 swamp tilingStageFour]

## Frame checks against the exe

These shots were compared frame by frame with the exe at fixed 1/30 s steps, lined up by controller time.

- Ep104 `fxg_commandBlockHit` (Effect Scale 1.533 from 1.346 s): flat `color_FFFFFF` sparks of random colour fly past the camera at 1.43–1.47 s. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
- Ep105 Jungle Fortress Night `amb_hideBehindTree_2` 7.80–7.90 s: the sword's enchanted sparkles run 9–10 live, as in the Ep106 swamp for the same file. [ORACLE ep105 amb_hideBehindTree_2]
- Ep105 Skyland Town Destroyed `amb_timerSurviveFirstBlaze_1` 3.0–3.1 s: the blaze's soft-depth smoke (grey puffs between the rods) matches, and the bright blurred box over the blaze at 3.1 s is the burn flame `fx_actorBurn_fire` (with depth of field off, the fire texture's quad). [ORACLE ep105 SkylandTownDestroyed amb_timerSurviveFirstBlaze_1]
  See [KD-ep105-blaze-burn-outline](../../../known-differences/KD-ep105-blaze-burn-outline.md).
- Ep108 Arena Walls `cs_Enter_1` 26.0–26.1 s: Facemeat's enchanted axe shows a streak or two. [ORACLE ep108 cs_Enter_1]
- The Ep104 explosion smoke: the pale pixel-art squares in the exe's flash frames at 1.200–1.267 s are `fx_explosionSmokeDarkEmitter`'s particles, spawned by the nested `fx_explosionCreeper_explode.chore` (Enabled 0.05–0.95 s of its time, from 0.921 s). [ORACLE ep104 cs_jesseKillsWitherStorm_1]
  The emitter is local space around `obj_blockCommandA`, Effect Scale 1.333, rate 50 over a 0.05 s burst, with dark grey alpha-blended `fx_mcSmoke` sprites that look pale against the dark interior under the flash. [LOCAL]
- The exe makes 34, then 33 of those smoke particles in the frames at 1.000 and 1.033 s, as gdb on the bucket's live count (+0xa8) shows. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
- Where those smoke particles land is a draw from the never-seeded generator 0xda3f94: with one more frame before the ChorePlay the exe has none in view at 1.2 s, with 60 more it has one at the upper left. [ORACLE ep104 cs_jesseKillsWitherStorm_1]
  See [Q-ep104-command-block-smoke](../../../quirks/Q-ep104-command-block-smoke.md) and [Q-vfx-particle-spawn-generator](../../../quirks/Q-vfx-particle-spawn-generator.md).
