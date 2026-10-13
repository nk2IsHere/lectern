# REPORT: S1 particles — formats, emitter, rendering, timing, footage targets, port plan (treehouse torches)

2026-10-13, read-only research. Off-repo: `/Volumes/external/mcsm-data/research/2026-10-13/particles/` (`raw/` the 102 `.particle` + 101 `.sprite` files; `census.txt`; `samples/` per-animation floats; `json/` sprites; `propdump.txt` the emitter props with names; `dis/` annotated disassembly and the particle shaders 8994/8418; `scripts/` `particle_census.dart`, `symglobals.py`, `ann.py`, `dd.sh`; `footage/` crops, 60 fps sequences, measurements).

Tags: `[EXE 0x…]` GameApp.exe; `[LOCAL]` game data or our files; `[footage t=…]` `ep101-gamezard-0-10m.mp4` (1920×1080, 60 fps); `[INFERRED]`.

## 0. Summary

1. **`.particle` is solved.** `ParticleProperties` has a custom SerializeAsync tail [EXE 0x9e63a0] after its 4 members: per animation an optional embedded `Animation` and an optional `ParticlePropertySamples` (i32 n, n × 48 bytes), then up to 4 embedded `T3Texture` headers whose pixels are the async section. A scratch PostCodec round-trips **102/102 `.particle` and 101/101 `.sprite` byte-exact**; no S1 file uses the embedded `Animation`.
2. **Property curves are baked samples:** per animation 1024 samples of 12 floats (offset xyz, unused, a 2×2 orientation/scale matrix, colour RGBA) over normalised life; the 3 textures are GPU copies of them (≤ 0.002); the vertex shader samples by (age/life, animation row).
3. **The emitter** is a C++ component (`ParticleEmitter`, 0x228 bytes, 79 property callbacks [EXE 0x7f3f10]); update 0x7f1bd0 spawns into a `ParticleBucket` shared by emitters with the same render key; the bucket simulates in 0x9a85b0 and fills vertices in 0x9a78a0 (streak) / 0x9a3420 (sprite).
4. **Torch fire:** geometry 3 = **Streak** (a quad whose long axis is the velocity, turned to face the camera about it); Speed Weight 0 so flames don't move; velocity 1 m/s along local +Z (world up) only orients them; Geometry Rotation 90° makes texture up follow the velocity; rate Max/LifeMax = 4/2 = **2/s, every 0.5 s** (footage confirms); two baked shrink curves (1 → 0.30, 1 → 0.27) picked at random; sort YoungestFirst (older, smaller flames on top); Alpha blend; point-sampled, unlit, fogged.
5. **Torch smoke:** screen-aligned sprites at an explicit 5/s (**Max Particles ignored with an explicit rate**); speed 0.2–0.8 m/s up; Drag −0.1 → `v *= 1 + 0.1·dt/size` (accelerates, as the footage's 1.0–1.4 m/s); grey lerped at random 0.137–0.431; baked alpha in over the first 25 % of life and out by the end; an 8-frame strip once per life; sort OldestFirst.
6. **Rendering:** blended particles in pass 5 **`Main_Alpha`** (z-test on, z-write off, RGB colour write only), effect 1 `Particle.fx` — fire `PARTICLE_FACING|PARTICLE_FACING_3D|PARTICLE_VERTEX_TEXTURE` (+`VAR_FOG`), smoke `PARTICLE_VERTEX_TEXTURE` (+`VAR_FOG`); **not** in the glow mask (the halo is the torch head's); quad half-extent = scale × sprite size (side **2 × scale**).
7. **Timing:** raw frame dt `[0xdd3cec]` × `Emitter - Time Scale` — not scene-time-scaled (particles move through a pause); simulated every frame even when culled; `Runtime: Visible` false hides but keeps simulating; `Emitter - Enabled` false stops spawning (and with `Kill Particles on disable` kills).

## 1. File formats

### 1.1 `ParticleSprite` (`.sprite`) — lossless today (101/101) [LOCAL]

Members: `String mName`, `SArray<Handle<T3Texture>,1> mhTexture`, `i32 mTextureX` (tile columns), `i32 mTextureY` (rows), `Vector2 mSpriteSize`, `BlendMode mBlendMode`, `DCArray<ParticleSprite::Animation{Symbol mName; i32 mStartFrame; i32 mFrameCount}> mAnimations`.

| Sprite | Texture | Grid | Size | Blend | Animations |
|---|---|---|---|---|---|
| `fx_fireTorchEmitter.sprite` | `fx_mcFlameTorch.d3dtx` (8×8, ARGB8 sRGB, nearest) | 1×1 | (1,1) | 1 (Alpha) | `default` 0+1 |
| `fx_smoke.sprite` | `fx_mcSmoke.d3dtx` (64×8) | 8×1 | (1,1) | 1 (Alpha) | `default` 0+8 |

Across S1: 100 sprites use blend 1, one uses 8.

### 1.2 `ParticleProperties` (`.particle`) — needs a tail codec

Registration [EXE 0x7f86a0]; MCD 0xe0f850, size 0x48. Members in order: `String mName` (0), `Flags mTextureFlags` (+0x3c), `i32 mTextureCount` (+0x40), `DCArray<Animation> mAnimations` (+0x2c), each `Animation` = `{Symbol mName; AnimationParams{Vector3 mPositionMin, mPositionMax} [blocked]; Flags mDataFlags}`. Ops 0x16 → 0x9e5fc0, 0x4a (SerializeAsync) → **0x9e63a0**, 0x4b → 0x9e6690.

0x9e63a0 [EXE 0x9e63a0–0x9e668d], after the default member serialization (0x43ef90):

```
for each anim a in mAnimations (stride 0x30):
    if (a.mDataFlags & 1): Animation (MCD 0x521750, object 0xf4; full Telltale Animation, unblocked)
                           -> a resource handle at a+0x28 (0x9e6270)
    if (a.mDataFlags & 2): ParticlePropertySamples (MCD 0x9e68e0, size 8):
                           i32 mSampleCount (unblocked), then custom op 0x4a 0x9f7ff0: raw mSampleCount × 0x30 bytes
for i in 0 .. mTextureCount-1:
    if (mTextureFlags & (1<<i)): T3Texture (ctor 0x66a280, MCD 0x47bbe0) -> +0x1c+4i
                                 (normal T3Texture members + its S1 v5 region-table tail)
```

The async section is the concatenated texture regions (exact in all 95 files with samples).

**Census** [LOCAL]: all 203 files byte-identical on re-serialization; mDataFlags always 2; mSampleCount always 1024; animations 0 (7 files: `fx_drips`, `fx_flame`, `fx_hitCritical`, `fx_mobs`, `fx_noteBlock`, `fx_splashes`, `fx_enderDragonFireBreathCollider`), 1 (most), 2 (fireTorch, furnaceFire, fireBlueBurst, dust, explosionSmokeLight, spell), 4 (golemBorn, particlesEgg, smokeCloudGOT_ui); texture count 3 or 4, 1024 × nAnims, formats 0 (ARGB8), 34 (RGBA16F), and 16 (A8) / 66 (DXT5) in 2 UI/diorama files. Animation `4da51cb93be70ba1` = `default`; the fire's two names `10cfcd08c0842f64`, `d7deef343aba74d1` are unresolved.

Codec (the scratch codec that passed):

```dart
postCodecs['ParticleProperties'] = PostCodec((r, o) {
  final out = [];
  for (final a in (o['mAnimations'] as List).cast<MetaObject>()) {
    final fl = _flagsOf(a['mDataFlags']);
    final e = <String, Object?>{};
    if (fl & 1 != 0) e['animation'] = r.readClass('Animation');
    if (fl & 2 != 0) { final n = r.i32(); e['sampleCount'] = n; e['samples'] = r.rawBytes(48 * n); }
    out.add(e);
  }
  o.extra['anim'] = out;
  final flags = _flagsOf(o['mTextureFlags']), n = o['mTextureCount'] as int;
  o.extra['textures'] = [for (var i = 0; i < n; i++) if (flags & (1 << i) != 0) r.readClass('T3Texture') else null];
}, (w, o) { /* mirror */ });
```

### 1.3 Samples: 12 × f32, sample k at t = k/1023 of normalised life

Proven by the shader's use of the maps, an exact match of tex k to floats [4k..4k+3] in all 95 files (max error 0.002 ARGB8, 0.0005 16F), and the sampler names `sParticlePositionMap`, `sParticleOrientationMap`, `sParticleColorMap`.

| floats | texture | meaning |
|---|---|---|
| 0–2 | tex0 | position offset added to the particle position (before the world matrix) |
| 3 | tex0.w | unused |
| 4–7 | tex1 | 2×2 corner matrix (o0,o1 \| o2,o3); identity × scale = (s,0,0,s) |
| 8–11 | tex2 | RGBA multiplier |

tex3 (`Rotation3D`) is identity in S1 (quad/rotation-3D only). ARGB8 when all values are in [0,1], else RGBA16F [INFERRED]. The port uses the float samples.

Treehouse [LOCAL]: `fx_fireTorchEmitter` — offset 0, colour 1; anim 0 scale 1.000 → 0.973 (t .125) → 0.933 (.25) → 0.861 (.375) → 0.766 (.5) → 0.643 (.625) → 0.507 (.75) → 0.384 (.875) → 0.300 (1); anim 1: 1 → 0.870 (.25) → 0.683 (.5) → 0.491 (.75) → 0.267 (1). `fx_smoke` — one animation, offset 0, scale 1, rgb 1; alpha 0 (0), 0.217 (.0625), 0.650 (.125), 1.0 (.25–.375), 0.894 (.5), 0.646 (.625), 0.350 (.75), 0.104 (.875), 0 (1).

## 2. The emitter component

### 2.1 Keys

`module_particleemitter.prop` declares 79 keys, all with setters in 0x7f3f10 [EXE 0x7f40e3–0x7f5445] (`0991f38122befde5` = crc64("Emitter - Enabled")).

Emitter fields: 0x58 Sort Mode; 0x5c Geometry Type; 0x60/0x64 Pivot X/Y; 0x68 Render Layer; 0x6c Alpha Mode; 0x70/0x74 Properties/Sprite; 0x88 PP Face Direction; 0x89 Sprite Animation Smooth; 0x8a Low Resolution; 0x8b Soft Depth Test; 0x8c Force Linear Depth Write; 0x90 Spawn Shape; 0x94 PP Color Type; 0x98/0xa4 Spawn Extent Min/Max; 0xb0 Spawn Volume Size; 0xbc Offset; 0xc8 Sweep; 0xd4 Randomization; 0xe0 Thickness; 0xe4 Spawn Direction from Position; 0xe8 Spawn Randomize Initial; 0xec/0xf8 PP Rotation / Rotation Speed Scalar; 0x104 → 0x1f4..0x1fc Spawn Angle; 0x120/0x12c PP Color set/count; 0x14c/0x154 property-animation table; 0x15c/0x164 sprite-animation table; 0x168/0x16c PP ScaleX/Y; 0x184 Max Particles; 0x188 Effect Scale; 0x18c Spawn Rate; 0x190 Spawn Burst Duration; 0x198/0x19c PP Speed; 0x1a0/0x1a4 PP Lifespan; 0x1a8 Sprite Animation Rate; 0x1ac Cycles; 0x1b0/0x1b4 PP Scale; 0x1b8/0x1bc PP Rotation; 0x1c0/0x1c4 Rotation Speed; 0x1c8/0x1cc Intensity; 0x1d0/0x1d4 Alpha; 0x1d8/0x1dc Bounce; 0x1e0 Teleport Threshold; 0x1e4 PP Inherit Velocity; 0x1e8 PP Scale By Speed; 0x200 Enabled; 0x201 Kill on disable; 0x202 Pre Roll; 0x203 Rotation Random Dir; 0x204 Rotation Use Emitter Dir; 0x205 Local Space; 0x206 Lighting Enable.

State (`ParticleEmitterState`, 0x110 bytes at emitter+0x1c): 0x10–0x48 world 3×4; 0x90 teleport delta; 0x9c Global Acceleration; 0xa8 live count; 0xac Time Scale; 0xb0 Global Alpha; 0xb4/0xb8 Camera Angle Alpha/Falloff; 0xbc Global Color Correction; 0xc0/0xc4/0xcc/0xd0 Fade Near Start/End, Far Start/End (0xc8/0xd4 reciprocals); 0xd8 Geometry Rotation in radians (setter × π/180 [EXE 0x7f147b]); 0xdc Global Force; 0xe0 Drag; 0xe4 Attraction; 0xe8 Bounce; 0xec Life Update; 0xf0 Speed Weight; 0xf4 Global Tint; 0x104 `Runtime: Visible` [EXE 0x7f0fb0]; 0x105 kill. A change to a render-key field (0x58–0x8c) drops the bucket.

### 2.2 Enums [EXE 0x5cc370, 0x5cc540, 0x4cb6fd, 0x5cc8f2, 0x5ccaa2]

Geometry 1 Sprite, 2 Quad, 3 Streak. Sort 1 None, 2 ByDistance, 3 YoungestFirst, 4 OldestFirst. Spawn shape 1 Box, 2 Sphere, 3 Cylinder. Colour type 1 Constant, 2 Random_Lerp, 3 Random_Discrete, 4 BurstLife_Lerp. BlendMode 0 Normal, 1 Alpha, 2 AlphaAlphaTest, 3 AlphaTest, 4 InvAlphaTest, 5 Add, 6 Multiply, 7 InvMultiply, 8 AlphaAdd, 9 AlphaSubtract, 10 AlphaInvAlphaTest; **Alpha Mode −1 = the sprite's mBlendMode** [EXE 0x99f332–0x99f344].

### 2.3 Treehouse instances [LOCAL]

Fire: `fx_torchFireEmitter`, `…01`–`…04` (`fx_torchFireEmitter.prop`; the scene sets Enabled true); rotation (−0.7071,0,0,0.7071) so local +Z is world up; y ≈ 18.0–18.3. Overrides: Max 4, Geometry Rotation 90, Speed Weight 0, Lifespan 0.8–2.0, Scale 0.15–0.17, Speed 1–1, Spawn Volume Offset (0,0,−0.05), Size (0,0.01,0), Alpha Mode −1, Sort 3, Geometry 3.

Smoke: `fx_torchSmokeEmitter`, `…01`–`…04`, each attached to its fire emitter (identity; node = crc64(fire agent name), the root). Overrides: Max 3, Drag −0.1, Life 0.2–1.5, Scale 0.10–0.17, Speed 0.2–0.8, Rate 5, Anim Cycles 1, Anim Rate 1, Enabled true, Extent ±0.075, Alpha Mode 1, Sort 4, Colour Type 2, PP Color {0.137 grey, 0.431 grey}.

Others in the slice (not the torches): `fx_blockBreakEmitter`, `fx_jesseFlowerRun01`, 3 × `fx_waterBubblesEmitter`. No `module_particleaffector` in the treehouse.

### 2.4 Emitter update 0x7f1bd0(dt), per emitter from the manager 0x6b2f90 [EXE 0x6b2fdd]

1. `dtS = dt × state.TimeScale`.
2. First frame after setup (flag 0x207): agent velocity `(pos − prevPos)/dt`; |v| > Teleport Threshold ≥ 0 → teleport delta; emitter world from the agent's world (or its skeleton node); forward `rot·(0,0,1)` [EXE 0x7f1ebd, 0xd893a4].
3. `!Enabled` → return; live particles continue [EXE 0x7f2048].
4. Rate and pool [EXE 0x7f2156–0x7f21e9]:
```
if (Max > 0 && Rate < 0): rate = (Burst > 0 && LifeMax > Burst) ? Max/Burst : Max/LifeMax*LifeUpdate; pool = Max
elif (Rate > 0):          rate = Rate*LifeUpdate; pool = trunc(LifeMax*rate)     // Max ignored
else: no spawning
```
Fire 2/s pool 4; smoke 5/s pool 7.
5. Accumulator `acc` (+0x194) [EXE 0x7f225f–0x7f2363]: `t = dtS` (+ LifeMax on the first update with Pre Roll); continuous: `acc += rate·t`; bursts: Burst < 1e-6 → `acc = pool`, else `acc += (rate or rate/Burst)·t`, `burstElapsed += t`, `burstFrac = min(elapsed/Burst, 1)`; `acc *= [0xdaf170]` (1.0); automatic mode clamps `acc ≤ Max`; `n = trunc(acc)`. On enable with Spawn Randomize Initial, `acc += rand·0.99` [EXE 0x7f12d0, 0xc57990].
6. Per new particle i (`age0 = t − (i+1)·t/acc_before`) [EXE 0x7f23e0–0x7f3162]: `acc -= 1`; `life = lerp(LifeMin, LifeMax, rand)`; `scale = lerp(ScaleMin, ScaleMax, rand)·EffectScale`; skip if `life ≤ age0` or `scale ≤ 0`.
   - Position (0x7f06d0): extents zero → `half = VolumeSize·0.5`, `centre = VolumeOffset`, else `half = (Max−Min)·0.5`, `centre = Min + (Max−Min)/2`, both × EffectScale. Box: per axis `u = t_i·Sweep·(1−Rand_k) + rand·Sweep·Rand_k` (`t_i = counter/(Max−1)`), `p = 2·frac(u) − 1`; Thickness pushes one random axis to a face `p_k = ±(1−Thick) + Thick·p_k`; `pos = centre + half∘p`. Sphere 0x7f0ac5, cylinder 0x7f0946.
   - Direction (0x7f0010): cone `c = cos(maxAngle/2)` with ellipse factors (setter 0x7f0520): `z = c + rand·(1−c)`, `φ = 2π·rand`, `r = √(1−z²)`, `d = normalize(r cosφ sx, r sinφ sy, z)`; `d += (normalize(pos) − d)·DirFromPosition` (not renormalised). Angle (0,0) → (0,0,1).
   - Velocity: world space `vel = (R_emitter·d + InheritVelocity·agentVel)·speed` (`speed = lerp(SpeedMin, SpeedMax, rand)·EffectScale`), `pos = M_emitter·pos`; local space `vel = d·speed`.
   - Colour (0x7f01f0): empty → white; Constant c[0]; Random_Lerp lerp(c[i], c[i+1], frac(rand·(n−1−1e-6))); Discrete c[round]; BurstLife by burstFrac (the set is sorted); `rgb *= lerp(IntMin, IntMax, rand)`, `a *= lerp(AlphaMin, AlphaMax, rand)`.
   - Property animation `table[rand % n]` (empty set → all); sprite animation likewise.
   - Rotation: sprite/streak `rot = lerp(RotMin, RotMax, rand)·Scalar.x`, `rotSpeed = lerp(…)·Scalar.x / life`, sign random with Random Dir; 3D buckets per axis + quaternion.
   - Sprite animation rate: Cycles > 0 → `frameCount·Cycles/life` (−1 frame if Smooth), else `Sprite Animation Rate`.
   - Size `(ScaleX, ScaleY)·scale`, × `sprite.mSpriteSize` in AddParticles.
7. `bucket->AddParticles` (Impl<2> 0x9a9050 [EXE 0x9a9050–0x9a953d]): colour stored **×0.5** (the shader × 2); size × sprite size, `maxSize = max(sx, sy)`; `V = (animIdx + 0.5)/nAnims`; pre-advance by age0: `pos += vel·age0 + ½·G·age0²·SpeedWeight`, `vel += G·age0`, `rot += rotSpeed·age0` — the `vel·age0` term ignores Speed Weight [EXE 0x9a9461].

### 2.5 Simulation 0x9a85b0(dt = [0xdd3cec]) [EXE 0x9a86ab–0x9a8e96]

```
s = dt*state.TimeScale
age += s*LifeUpdate; if (state.kill) age = life; if (age >= life) remove (swap with last)
affectors (kill boxes/planes, collision planes, attractors)
if (!localSpaceBucket) pos += state.teleportDelta
pos += vel * s * SpeedWeight
vel += (GlobalForce*groupForce + attract)*s + GlobalAcceleration*s
vel += vel * (-(Drag/maxSize) * s)
rot += rotSpeed * s
expand the bucket AABB by maxSize
```

### 2.6 Torches worked through

Fire: 2/s, pool 4, ≈ 2.8 alive (mean life 1.4 s); no motion; velocity (0,1,0) world, used for orientation; spawn 5 cm below the origin, ±5 mm along world Z. Smoke: 5/s, pool 7, ≈ 4.25 alive (mean 0.85 s); speed 0.2–0.8 up growing `exp(0.1·t/size)` (0.59–1.0 per second); box ±7.5 cm around the fire emitter.

## 3. Rendering

### 3.1 Buckets and passes

Bucket lookup 0x6b2ca0 keys on local-space agent, quality, sort, geometry, pivot, layer, alpha mode, properties, sprite, lighting group, the 4 flag bytes, force-linear-depth. Class 0x99ef60: `ParticleBucketImpl<N>`, N = bit0 (no vertex-texture fetch; caps bit 13 from VS 3.0 + `D3DUSAGE_QUERY_VERTEXTEXTURE` for A8R8G8B8, A16B16G16R16F, A32B32G32R32F [EXE 0x47e31d–0x47e3a2]) | bit1 (Streak or Face Direction) | bit2 (Quad). Fire Impl<2> (vtable 0xc637dc, vertex 0x44), smoke Impl<0> (0xc637a0, 0x34).

Blend category (table 0x99f96c over mode−1): Normal → opaque; AlphaAlphaTest, AlphaTest, InvAlphaTest, AlphaInvAlphaTest, 11–14 → alpha-tested; Alpha, Add, Multiply, InvMultiply, AlphaAdd, AlphaSubtract → blended.

| Category | Z write | Z test | Colour mask | Pass |
|---|---|---|---|---|
| Opaque | on | on | RGBA | 4 `Main_PostShadows` |
| Blended | **off** | **on** | **RGB (0x7)** | **5 `Main_Alpha`** |
| Low Resolution | off | off | — | 7 |

[EXE 0x99f75d–0x99f853; pass ids 0x4826b6, 0x482754, 0x4827d4, 0x482849]. Cull none [INFERRED]. Blend Alpha: factors 4/5 [EXE 0x4f67c1; INFERRED SrcAlpha/InvSrcAlpha]. Frame order: GBuffer → glow mask → Main_Shadows → Main_PostShadows → **Main_Alpha** → RGBM → glow chain. Particles don't submit to the Glow pass [INFERRED from 0x99e817].

### 3.2 Features 0x99dd80

Smooth → PARTICLE_SMOOTH_ANIMATION (25); soft depth / low-res → SOFT_DEPTH_TEST (22); Streak → PARTICLE_FACING + PARTICLE_FACING_3D (23+24); Quad → PARTICLE_ROTATION_3D (27) (+28); Sprite with Face Direction → PARTICLE_FACING (23); VTF → PARTICLE_VERTEX_TEXTURE (26). Fire = program 8994 (vs 3618, ps 3456), smoke = 8418 (vs 3586, ps 3456); VAR_FOG (near 50 / far 290). Lighting off: BufferLights (1,1,1,0) [EXE 0x99f521–0x99f56a], unlit [INFERRED].

### 3.3 Shader math (vs 3618 / 3586, ps 3456)

Inputs: v0 position, v1 axes (streak `(c·sx, s·sy, s·sx, −c·sy)`, sprite `(c·sx, −s·sy, s·sx, c·sy)`, angle = geometry rotation (+ particle rotation for sprites)), v2 colour (×0.5), v3 (age/life, V, frame, nextFrame), v4 corner ∈ {−1,+1}², v5 streak velocity + ScaleBySpeed.

- UV: `f = floor(frame)`, `col = f mod nx`, `row = floor(f/nx)`, `uv = ((col + (1+cx)/2)/nx, (row + (1−cy)/2)/ny)` (cy = +1 is the tile top).
- Colour: `o0 = 2·v2·colorMap(t, V)`.
- Corner: `(A,B) = (cx,cx,cy,cy)·v1`; `(X,Y) = A·(o0,o1) + B·(o2,o3)`; `(X,Y) += |X,Y|·pivot`.
- Sprite: `posView = View·World·(v0 + positionMap) + (X, Y, 0)`.
- Streak: `D = normalize(World·vel)`, `T = normalize(camPos − p)`, `S = normalize(D × T)`, `p' = p + D·X·(1 + |vel|·ScaleBySpeed) + S·Y`; with 90°, X (along D) = `sx·cy·o0`, Y (side) = `sy·cx·o3`.
- Fog: `fog = sat((−zView − near)·invRange)·fogColor.a`. PS: `c = tex·o0`; `rgb = lerp(c.rgb, fogColor, fog)·sExposure`; `a = c.a`.

### 3.4 Vertex fill (Impl<2> 0x9a78a0, Impl<0> 0x9a3420)

Sort 0x9a9730: `d = −(View·pos).z`; cull `d ≤ FadeNearEnd`, `d ≥ FadeFarEnd`, or not visible; key ByDistance d, YoungestFirst −age, OldestFirst +age; sorted **descending**. Vertex alpha = stored alpha × Tint.a × Global Alpha × fadeNear × fadeFar × camAngle; `fadeNear = sat((d − NearEnd)/(NearStart − NearEnd))` (defaults 1/0.5: hidden under 0.5 m); `fadeFar = sat((FarStart − d)/(FarEnd − FarStart))`. RGB = colour × Tint clamped. Frame `x = fmod(rate·age, count)` (< count − 0.01), `frame = start + x`, `next = start + fmod(floor(x)+1, count)`.

## 4. Timing, visibility, culling

The scene particle world 0x495380 calls the manager 0x6b2f90 with `[0xdd3cec]`: affectors, emitters (0x7f1bd0), dead buckets freed (0x99d7a0); skipped while the scene is hidden [INFERRED]; not scene-time-scaled. Bucket simulation and fill run each frame as a job from the render path 0x99dea0 (0x9b52a0 → 0x9a85b0 → fill), even when culled [EXE 0x99e1b1 → 0x99eb97]; a quality change or a missing sprite kills the bucket's particles [EXE 0x99df09, 0x99e2b9]. `Runtime: Visible` false → not drawn, still simulated. `Emitter - Enabled` false → no spawning; with Kill on disable, `state.kill` kills them next step; re-enabling resets burst and counter and adds the random phase. The per-frame stage relative to chores is not traced.

## 5. Footage targets

| # | Footage | Model | Verdict |
|---|---|---|---|
| 1 | Shot A t = 303.133–306.400 (~320–340 px/m): births every **0.500 s** at 303.600 + 0.5k; birth width ≈ 54 ± 3 px, quad ≈ 108 px ≈ 0.32–0.35 m | 2/s; side 2·scale = 0.30–0.34 m | match |
| 2 | The newest shrinks to ~0.72× in 0.48 s; no upward motion; centre fixed | SpeedWeight 0; anim 0 at 0.72 near t 0.54 → life ≈ 0.9 s | match |
| 3 | 2–3 nested flames, older (smaller) on top | YoungestFirst, descending | match |
| 4 | Camera-facing, upright, full width side-on (shot C t = 496–497.6); not mirrored; square texels; texture colours; opaque; unlit | streak about the vertical, rotation 90°; Alpha; unlit; nearest | match |
| 5 | No halo on the flame; the halo (~8–10 px) is the torch head | not in the glow mask | match |
| 6 | Smoke: 1–3 grey puffs, opaque at peak, fading both ends, behind the flame, ~11 px texels, rising 1.0–1.4 m/s accelerating, 8 frames | grey 0.137–0.431, alpha curve, 8 frames, negative drag | match |
| 7 | Smoke count 1–3 | ~4 alive predicted (Max not applied to an explicit rate) | **check** |
| 8 | Smoke behind the flame | cross-bucket order in Main_Alpha not traced | open |

## 6. Implementation checklist

- [ ] telltale: `ParticleProperties` PostCodec + typed view; `mcsm json --check '*.particle'` 102/102; golden fireTorch anim 0 sample 512 ≈ scale 0.7662
- [ ] docs: format section; narrative.md note; status memory
- [ ] slice: particle/sprite JSON with float samples for every emitter's Properties/Sprite
- [ ] sim: `EmitterParams` (79 keys, module defaults), enums, alpha mode −1 → sprite blend
- [ ] sim: rate/pool/accumulator incl. explicit-rate pool `trunc(LifeMax·rate)`, Randomize Initial, Pre Roll, bursts
- [ ] sim: box spawn (sweep, randomization, thickness), cone, DirFromPosition, world/local space, inherit velocity, EffectScale
- [ ] sim: colour types, intensity/alpha, ×0.5 storage, sprite-animation rate, property-animation pick
- [ ] sim: AddParticles pre-advance quirk; Euler step; drag/size; teleport delta; swap-remove
- [ ] sim: raw dt × Time Scale × Life Update; runs while paused; disable/kill; `Runtime: Visible` gates drawing
- [ ] fill: view-depth sort descending; near/far fades; tint; frames; curves by (t, row)
- [ ] geometry: sprite (screen-aligned, rotation) and streak (velocity axis + D×T side, rotation 90, ScaleBySpeed); side 2·size; pivot
- [ ] render: unlit, ×2 colour, fog, exposure, nearest; alpha blend; depth test on, write off; transparent pass; not in the glow mask
- [ ] acceptance: shot A births every 0.5 s, ~108 px quads, nested flames on top, upright side-on, smoke grey/rise/acceleration/behind the flame
- [ ] open: cross-bucket order; smoke count; blend factor values; PP Rotation units; property-map filtering; the stage of 0x495380; quad/rotation-3D, affectors, sphere/cylinder (unused in the treehouse)
