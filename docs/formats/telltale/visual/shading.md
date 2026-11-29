# Shading: probes, the Mesh effect's lighting, fog, lights and maps

This file covers how S1's GameApp.exe lights a mesh: the light probe file, the Mesh effect's lighting terms, fog, which lights an object takes, LightEnv, the light composer scripts, specular, environment maps and normal maps.
Shadows and projector lights are in [shadows](shadows.md); glow, outline and the post chain are in [post](post.md).

## LightProbeData `.probe` (S1) [EXE] [LOCAL telltale LightProbeData]

- The file is an MSV5 header, `[b]String mName` (empty), `i32 mVersion` (1), `i32 mTetrahedraCount` T, `i32 mProbeCount` P, then one blob of 72·T + 80·P bytes that ends the file. [EXE 0x6cd4b0]
  A legacy member path exists but no file uses it. [EXE 0x6ccfb0]
- The blob holds, in order:
  - T × 72-byte tetrahedra: `f32 M[3][4]` (row-major), `i32 neighbour[4]`, `u16 point[4]`;
  - P × 12-byte positions in the Telltale world frame;
  - P × 12-byte hull rays (unit and outward on hull vertices, else 0);
  - P × 56-byte ProbeSH: `i16 R[9], G[9], B[9]` and 2 pad bytes.
- In an inner cell, the 3×3 part of M is the inverse of `[v0−v3 | v1−v3 | v2−v3]`.
- An outer cell has `point[3]` = 0xffff (cubic) or 0xfffe (quadratic) and is a hull prism extruded along the hull rays.
- `neighbour[j]` is the cell across the face opposite `point[j]`.
- A ProbeSH value is i16 × 32/32767.
- The coefficient order is the shader's: (1, y, z, x, xy, yz, z², xz, x²−y²).
- The loader only points into the raw blob; nothing is post-processed. [EXE 0x6cd4b0, 0x6cc180]
- The ProbeSH scale 32/32767 is the float constant at 0xc4c358 (bits 0x3a800100). [EXE 0xc4c358]

### The walk [EXE 0x6cc200]

- The walk starts at the render object's cached cell (sample state +0xa0, which 0x6ad2d0 sets to −1). [EXE 0x6ad2d0]
- A start outside [0, T) reads as cell 0. [EXE 0x6cc21d]
- An inner cell's weights are all float32 SSE: `d = p − v3`, `w_r = (M[r][1]·dy + M[r][0]·dx) + M[r][2]·dz`, `w3 = ((1 − w0) − w1) − w2`, in that order. [EXE 0x6cc792, 0x6cc82c]
- The walk stops when all four weights are ≥ 0; otherwise it steps across the face opposite the most negative weight, ties going to the later index. [EXE 0x6cc858]
- It also stops when that step would go back to the cell it just left, or after T steps. [EXE 0x6cc888, 0x6cc89f]
- After T steps the cell is the one just stepped into, and the weights are those of the last evaluated cell.
- There is no guard for bad cells: no clamp, no renormalisation, no degenerate-cell test.
- Accumulation adds `max(w_i, 0)·SH_i`, over 3 points for an outer cell. [EXE 0x6ccaca]
- The final cell is stored back at +0xa0, so the next walk's start, and the result where a walk stops early, depend on the object's history. [EXE 0x6cce1e]
- The walk neither clamps nor renormalises a sliver cell's huge weights: its stop test ends only on all-non-negative weights or a step back to the cell just left, and the accumulation skips only negative weights. [EXE 0x6cc844, 0x6cc8aa, 0x6ccaca]
- A walk that cycles runs T steps and ends in the next cell with the last evaluated cell's weights. [EXE 0x6cc89f, 0x6cc8ad]
- An outer cell's ray-prism weights solve a quadratic (0x984eb0, returns r1, r2; the caller pre-zeroes them and ignores the flag) or a cubic a t³ + b t² + c t + d (0x984f80, arguments d, c, b, a). [EXE 0x984eb0, 0x984f80]

### Probe files in the episodes [LOCAL]

- Ep101's treehouse probe (the file the episode mounts) has T = 39,127 (38,529 inner, 167 cubic, 431 quadratic) and P = 6,288.
  Another archive's `adv_forestTreehouse.probe` has T = 124,262 and P = 20,347; the mounted one is the one the scene uses.
- Ep101's `adv_townFair.probe` (PC_P_M101, T = 37,139, P = 6,051) has a west hull wall of collinear probes at x = −92.32, y = 1.5 (probes 6040, 6044, 6050…), so its cells there are slivers. [LOCAL lightenv_townfair_data_test]
  Below y ≈ 0.2 west of x ≈ −30 the ground is outside the probe hull, and walks from there end in a sliver cell with weights up to 1e5..1e7.
  For example the books booth's root (−39.77, 0, 15.5) lands in cell 21332 with weights (292628.03, −731573.5, 438945.41, 1.0625) from cell 0 and from ordinary starts; from the sliver region it stops in cell 21273 instead, with weights −26..23.
  A 2-unit sweep at y = 0 gives 496 of 1,850 such points; at y = 0.75 and at head height (1.54) it gives none.
- Ep102 onward ship a different TownFair probe (PC_P_M102, T = 14,779), which is sane at the booth.

## The Mesh effect's lighting [EXE]

### Gamma [EXE]

- "Gamma Correct" is false in `project_render_system.prop`, so there is no sRGB sampling or writing and no gamma ramp.
- All shading is in display space, and the back buffer gets `sat(col)`.
- FX_PostColor is the identity only while the scene selects none of its features; see [post](post.md) "FX_PostColor".

### Lightmapped sets [EXE]

- Lightmapped programs (ps 908/1306) compute `(lm.rgb·mHDRLightmapScale·lm.a)² + (c5 + ambient + 4 slot lights per vertex)`, times `diffuseTex·diffuseColor`, plus `emissiveTex·alb·2`, then fog, then ×2^Exposure.
- The emissive factor is the texture instance's "Light Intensity Emissive" (default 1), doubled.
- The scene's "HDR lightmaps Enabled" and "HDR lightmaps Intensity" are dead keys.

### Vertex-lit and skinned sets [EXE]

- Vertex-lit programs (12–23) compute the whole light term per vertex: `[max(SH9(N), sSHMin) if VAR_SH else c5] + Σ wrap·att·colour + ambient (+ vertex colour)`.
- Skinned sets compute the same per pixel.
- A light's diffuse term is `diff = sat(N·L̂·1/(1+w) + w/(1+w))`, with w its Light Wrap Around.
- Its attenuation is `att = sat(inv·d + min)²` with (min, inv) = (1 + Min/(Max−Min), −1/(Max−Min)).
  When Max − Min ≤ 0.01 the pair is (256, −256/Max), and when Max ≤ 0.01 it is (0, 0).
- A skinned vertex's normal goes through the same 3×3 as its position, with no inverse-transpose.
  The vertex shader first blends the bone rows by the weights, `B = Σ wᵢ·Bᵢ` (three float4 rows a bone, one bone or
  four, through `mova` and `c[a + k]`), then forms `M = W·B` with the object's world rows W.
  The position is `M·p` plus M's translation, and the normal is `nrm(M₃ₓ₃·n)`, by three `dp3` against M's rows.
  A plain mesh's normal is `nrm(W₃ₓ₃·n)` the same way.
  The G-buffer's view normal takes `M₃ₓ₃·n` times the view's 3×3 before its `nrm`.
  None of the frame's 51 shaders (23 vertex shaders, six of them skinned) has a `crs`, a determinant or a
  cofactor.
  [ORACLE ep101 Town Fair Hall frame 502, apitrace; `$MCSM_DATA/evidence/exechk/skinning/hall_frame502_skinned_vs.txt`,
  whole frame `$MCSM_DATA/evidence/s1open3/hall/trace/frame502.txt`]

### Light Wrap Around is clamped [EXE 0x6bce70, 0xc46010]

- The Light Wrap Around setter keeps the value at or above the float at 0xc46010, −0.99999899.
- No other light key setter clamps: Intensity, Max Distance, Min Distance, Dimmer and Diffuse store their values as given. [EXE 0x6bcbe0, 0x6bcd60, 0x6bcd90, 0x6bcd30, 0x6bcc10]
- Every Witherstorm body light authors a wrap below the clamp: `light_char_witherstorm_body` −50, `light_CHAR_Wither_Body` −30.6/−31.5/−34, Ep104's `light_char_witherstorm_Body` −11. [LOCAL]
- Read unclamped, the SH fold's DC term 4/17·(1 + w/2) goes strongly negative and the band-1 term 12/17·(2/3 − w/6) large, which lights the Witherstorm's light-facing faces blue; the exe draws the body dark.
  [ORACLE ep103 PreviouslyOn Witherstorm]

### Per-pixel N and V [LOCAL shader pack vs 1410, ps 1413, ps 18]

- The vertex shader writes nrm(N) and nrm(camera − position).
- The pixel shaders use those interpolants as they arrive, never renormalised, for the environment term and the specular.
- On big triangles this shows as a seam along the diagonal (the Ep104 ice spikes).

### Fog and alpha test [EXE]

- Fog is `f = clamp((viewDepth − near)/max(far − near, 1e-6), 0, 1)·FogColor.a` on planar view depth, applied after lighting and before exposure.
- "Fog Override settings" swaps in the agent's Fog Mesh Enabled, Near and Far.
- Alpha test discards when `tex.a·COLOR0.a·vertexAlpha ≤ alphaRef`, where alphaRef is the agent's "Render Sorted Alpha Ref" (default 0.5).

### Fog blocks and Fog Mesh Color [EXE 0x65ac08–0x65acd5, 0x6abee7–0x6abf38, 0x6ac5e6–0x6ac6b6, 0x6ac550–0x6ac56f]

- Each view builds a fog constant block (slot 1). [EXE 0x65ac08–0x65acd5]
  Its colour is the scene's Fog Color (scene +0x37c) when Fog Enabled (scene +0x378) holds, else 0.
  Its near and far (block +0x30/+0x34) are the scene's (scene +0x38c/+0x390).
- The mesh draw builder takes the agent's override (render object +0x415 Fog Override settings, +0x416 Fog Mesh Enabled, +0x428/+0x42c Near/Far) only when its enabled flag, near or far differs from the scene's. [EXE 0x6abee7–0x6abf38]
  Their setters are at 0x69b410–0x69b520. [EXE 0x69b410, 0x69b520]
- With an override (draw bit 0x2), the builder copies the view's block and replaces the colour with the agent's **Fog Mesh Color** (render object +0x418) and near/far with the mesh's, or zeroes the colour when the mesh's fog is off. [EXE 0x6ac5e6–0x6ac6b6, 0x69b470]
- So an override with the scene's own enabled, near and far keeps the scene's colour, and a skydome's override with mesh fog off draws unfogged.
- The draw sets VAR_FOG (+0x70 |= 0x40) only when fog is on and the object reaches the fog's near plane. [EXE 0x6ac550–0x6ac56f]
- Ep101's Nether lava grounds fog toward (0.69, 0.05, 0) over 10–150 (the scene: (0.25, 0, 0) over 100–220), and forestStage's clouds toward (0.84, 0.79, 1). [LOCAL]
- While an agent's fog override differs from the scene's fog, the draw takes the mesh's own fog colour (0x6ac608); mesh fog off zeroes the fog colour (0x6abee7, 0x6ac5e6–0x6ac68b). [EXE 0x6ac608, 0x6abee7, 0x6ac5e6, 0x6ac68b]

### Scene fog keyed by chores stays where the last chore left it

- A chore's keys on the scene agent's `Fog Near Plane`, `Fog Far Plane` and `Fog Color` write the scene's own values, which keep the last applied value after the chore is killed or ends, as `FX Tonemap Black Point` does.
  [ORACLE ep103 adv_theEndMansion]
- Ep103's adv_theEndMansion goes through three fog states on the player's path. [LOCAL]
  - The scene's own fog is 35–125 m in (0.67, 0.84, 1).
  - From `cs_afterYou`'s `ChoredMovement_Start()`, the ladder chore `env_theEndMansion_move_climbLadder_1` (played and paused at 0, then scrubbed by the climb) keys white over 21.42–102.5 m, down to 1–102.5 m at its end (12.2 s), and ChoredMovement_Stop's kill leaves that.
  - The trapdoor's `cs_intoTheLight_1` then keys 0 → 33.17 m and 98.9 → 288.6 m (1.01–2.63 s) in (0.71, 0.95, 1), which holds through the Wool World free walk.
- The exe reads 21.416653 / 102.5 white after the debug start's ladder setup, 12.467514 at chore time 5.13333, then 33.166668 / 288.59998 in the Wool World.
  [ORACLE ep103 adv_theEndMansion cs_intoTheLight_1]
- A Wool World shot from a debug start that never climbs the ladder therefore shows the ladder's white haze, while on the play path the exe draws the Wool World clear.

## Light selection per object and light group [EXE 0x6b8ee0, 0x688350, 0x980f10, 0x9f3070]

- Only point lights take the 4 per-object slots. [EXE 0x6b8ee0, 0x688350]
  Key lights go first, then lights by the weight `att̄·((SpecI+1)/2 + B + w)`.
  The previous slot 0's weight counts ×10.
  The 4th slot fades as the 5th light catches up.
  Slots 1..3 are ordered by the light agent's name Symbol.
- The other lights, the faded remainders and directional lights fold into L2 SH with the constants 4/17, 12/17, 60/17, 5/17 and 15/17. [EXE 0x980f10, 0x9f3070]
- The nearest local ambient and the scene ambient add to the DC term.
- A lightmapped object packs zero colour for lights without "Dynamic on LightMap"; those lights still take slots.
- A material's light group is `Render Lighting Groups[diffuse texture]`, else the agent's most frequent group (ties to the lowest Symbol), else "default". [LOCAL tests]
- The BufferLights fill sets feature bit 1 (VAR_DIFFUSE_LIGHT) and bit 4 (VAR_SH). [EXE 0x982d86]
- The ranking puts key lights first, then descending weight (0x6b9cc0); slots 1..3 are then sorted by the light agent's name Symbol (0x6895df). [EXE 0x6b9cc0, 0x6895df]
- A material's light group is its diffuse texture's `Render Lighting Groups` entry, else the agent's most frequent group (ties to the lowest Symbol), else `default`. [EXE 0x6a5197, 0x6a54ae]
- A light whose `Light Groups` is empty lights no group, `default` included, with GameApp.exe stepped at 1/30 s from the scene's start: Ep101's Next Time On minecart (group `default`) keeps its colour with `light_env_default` (ambient, no groups) at 0 or 2 (the cart's mean within 0.3 levels), where the character key at 0 drops it from 51 to 20; Town Fair Hall's `light_CHAR_spotlight`, `light_env_dome_point` and `light_env_dome_amb` (no groups) at intensity 50 leave the frame's mean within 0.2 levels, where the character key at 50 lifts it from 18 to 68; and the Wither Storm's body in Next Time On (`cs_nextTimeOn_7` 4.1 s) has the port's levels (7.6, 7.6, 18.5 against the exe's 7.6, 7.4, 18.3).
  [ORACLE ep101 adv_nextTimeOnMC101 cs_nextTimeOn_1, cs_nextTimeOn_7, adv_townFairHall]
- The slot lanes carry final.a × fade × Light Intensity Diffuse, zero when the slot is unlit. [EXE 0x98125f, 0x981572]

### The object's light sphere [EXE 0x6a5380–0x6a56c6, 0x69d9c0, 0x69bf00, 0x999ff0, 0x69b0c0, 0x688350, 0x675a00]

- Each render object keeps one 0xd0-byte state per light group (render object +0x2c4 count, +0x2cc array), built at 0x6a5380–0x6a56c6.
- The state's sphere (state +0x98 centre, +0xa4 radius) is recomputed by 0x69d9c0: zeroed, then each material entry is merged in order by 0x999ff0 (call at 0x69bf00).
  The material entries are at render object +0x1f4 (count) and +0x1fc (array, stride 0x100); an entry's own sphere at +0x40 is its batches' mBoundingSpheres merged by 0x69b0c0.
- 0x999ff0 is a sphere union. [EXE 0x999ff0]
  An empty sphere (r = 0) takes the other.
  A sphere that holds the other (r·1.0001 ≥ d + r') keeps itself.
  Otherwise c += d̂·(r' + d − r)/2 and r = (r + d + r')/2.
- 0x688350 places the centre by the agent's transform (0x675a00 plus the translation) and scales the radius only, by 1.0, or by 1.1 when the deformable byte below is set.
- So the lightmapped and vertex-lit sets of one group share one sphere.
- Example: `adv_townFairDestroyed_meshesJ` (the town's streets, bridge and the grass hills out to x = −887) has the sphere (−441, −0.7, 161), r 454, so `light_char_witherstorm_colorsuck` (type 8 Local Ambient Falloff, Intensity −2, Min 16, Max 32, on the Wither's root) is out of its reach (att̄ 0). [LOCAL]
- The sphere union 0x999ff0 takes sphere b when a has a zero radius, returns a sphere that holds the other (radius × 1.0001), and else the smallest sphere holding both. [EXE 0x999ff0]

### The 1.1 radius factor for skinned agents [EXE 0x6acb9c, 0x6aa970, 0x69c080, 0x6a0ce4, 0xc4b194]

- 0x6acb9c reads byte +0x324 of the object that 0x6aa970 works on; that object is the render object + 0x10, so the byte is render object +0x334.
- 0x69c080 sets the byte when any of the object's mesh entries (stride 0x19c) has +0x197 set.
- 0x6a0ce4 copies that entry byte from D3DMesh flags bit 23 (0x800000), which skinned meshes have (0x02b40001) and static meshes lack (0x02340001); see [meshes](meshes.md).
- So an agent with a skinned mesh lights with its group spheres' radius × 1.1f (the float at 0xc4b194), and others × 1.0.
- A breakpoint at 0x6acb9c in TownFair saw the byte set on 35 of the first 60 spheres and clear on 25, and +0x31c..+0x330 of that base are not the box floats of the render object at [ebp−0x100].
  [ORACLE ep101 adv_townFair]
- The 1.0 or 1.1f radius factor is chosen and applied over 0x6acb9c–0x6acbfc. [EXE 0x6acb9c, 0x6acbfc]

## LightEnv [EXE] [LOCAL research/2026-10-10/sp3e/probe/probe.py]

- LightEnv is the probe SH (see "LightProbeData `.probe` (S1)" above) sampled at the "Render LightEnv Node" bone (default `head`), re-sampled past √0.001 of motion.
- Its coefficients go straight into c5..c13 as `C_k = (L + Sat·(s − L))·Tint·I`.
- The LightEnv part of the BufferLights fill takes, per SH coefficient, L = 0.30 r + 0.59 g + 0.11 b and C = (L + Saturation·(s − L))·Tint·I with I = LightEnv Intensity × the agent's Render LightEnv Intensity; no basis constants, slot k goes to c(5+k). [EXE 0x98207b, 0x982986]

### Sample point [EXE 0x6a8570, 0x690710]

- The agent node's object data is searched for its SkeletonInstance (type 0x4e9860).
- 0x690710 then compares each joint's Symbol (joint +0x70, stride 0xe0), then the instance's extra node list (+0x2c, next +0xe4), with the key's Symbol (render object +0x3e8).
- The node is joint +0x60.
- With no skeleton or no such joint, the agent's own node is used.
- The choice is cached at render object +0x3f0 and never looked up again.
- The point is the node's global translation (node +0x4c).
- The default node's Symbol is 65d5ebe568bb61ab (`head`), and rigs may name joints only by Symbol. [LOCAL]
- With no skeleton or no matching joint the LightEnv lookup falls back to the agent's own node. [EXE 0x6a8570, 0x6a864b]

### One sample per render object [EXE 0x6acac0, 0x6a8570]

- The sample is taken once per render object (the agent), before its light groups (0x6acac0 → 0x6a8570).
- It is gated by scene +0x329 (LightEnv Enabled) and the agent's Render LightEnv Enable.
- The cell cache, point and SH are at render object +0x3c0 and +0x3f4.
- Every group and set of the agent shares them, lightmapped sets included.

### Hidden agents take no sample [EXE 0x6aa970, 0x6acac0, 0x6a8570]

- The sample runs inside the render object's submit (0x6aa970 → 0x6acac0 → 0x6a8570), and a hidden agent's object is not submitted, so its point, cell and SH stay as they were until it shows again.
  [ORACLE ep105 adv_newWorld Cow]
- In Ep105's adv_newWorld, a walk from the lake shore into the ground goes into the bottom cell 43073 and then gets stuck between the two huge cells 42326 and 42328 (below the ground, y −37.5, x 15..75). [LOCAL]
  From 42326 it steps into 42328, whose weights (±3.7e7) point back, and stops on the step back; the next sample from 42328 steps into 42326 and stops the same way.
  From then on every sample of that object reads SH of about 2.5e6 (a white, glowing cow) wherever it is.
- The Cow, moved for 5 frames under the ground to (2.84, −39.43, −10.89) and back, comes back solid white when it stays visible and brown when it is hidden for the trip.
- The scene hides the Cow at the end of its first `adv_newWorld_cowWander1` and plays its flight under the ground and up to y ≈ 94 while hidden, so that flight leaves its sample untouched.

### Lightmapped sets get no LightEnv [EXE 0x69d2d0, 0x69d47e, 0x69d39e, 0x69d505]

- 0x69d2d0 fills a light group's two BufferLights.
- The lightmapped one (+0x14) sets fill struct +0x88 = 1 (0x69d47e), which gates lights by Dynamic on LightMap (light +0xa1), and keeps the SH pointer at 0 (0x69d39e).
- Only the other one (+0x10) gets the render object's sample (+0x3c0, at 0x69d505), when the gate byte is set.
- So lightmapped props ignore LightEnv even with Render LightEnv Enable, as the TownFair booths have (Enable, Intensity 1.3).
- The lightmapped fill's struct +0x6c..+0x84 gets other scene keys (scene +0x334..+0x344 × agent +0x404, gated by scene +0x328 and the handle at +0x32c, and 6.0), probably the LightEnv reflection. [INF]

### Faces in blackouts keep lit eyes

- With a character's `Render LightEnv Enable` false and the light rig keyed black, the face goes black but the eye quad (`skM1_<x>_eyes`, one texel, 1 mm behind the face plane) and the socket walls behind the face's eye holes stay lit. [ORACLE ep106 cs_torqueDawgDies_7]
- The same holds in Ep106 `cs_dinnerOutro_9` and the Chase's `clues2_cs_Enter_2`; see [Q-ep106-blackout-lit-eyes](../../../quirks/Q-ep106-blackout-lit-eyes.md) and [KD-ep106-blackout-eye-edges](../../../known-differences/KD-ep106-blackout-eye-edges.md). [ORACLE ep106 cs_dinnerOutro_9]

## Light composer [LOCAL script bytecode] [LOCAL CameraCutDetector.lua, LightComposerCommon.lua, LightComposerCamera.lua] [LOCAL research/2026-10-10/sp3e/composer/composer_ref.py]

- On a camera switch, `RenderDelay(4)` holds 4 frames unrendered (max-extended).
- Then, on a cut whose speed is ≥ the rig's `Cam Cut Detection Velocity` (150 u/s), `UpdateRig` runs:
  - it restores the rig's pre-adjust rotation if the rig still has the rotation it last gave it (`VectorCompare` on `AgentGetRot`'s Euler angles);
  - it moves the rig to the camera;
  - it compares the XZ forwards: `angle = acos(|c·r|)`, and `T` is the key clamp when facing the key (`c·r ≥ 0`), else the fill clamp.
- **It turns the rig only when `angle ≤ T`**: bytecode pc 103 is `LT 0 T angle` then `RETURN`, so it returns when `T < angle`.
- The turn is `T − angle` degrees about the rig's local Y with `AgentIncYRot` (`q ⊗ axis`), its sign from `cross(c, r).y` and the facing, followed by the two 0.0012345° nudges. [EXE 0x77de90]
- Within one camera, a cut is a speed ≥ 25 u/s or a forward turn > (fov + lastFov)/2.
- The clamps come from the rig props (camLightComposer_rig.prop: key 60, fill 80, 150 u/s), and instances override them (treehouse key 110; townFair key 120; townFairDestroyed key 122, fill 44).
- In the treehouse opening the holds fall at 0.03, 12.83, 18.05, 25.10 and 28.87 s. [LOCAL]

### Chores move the rig [LOCAL]

- The rig is an ordinary agent, so chores move it too; the composer's restore then fails and keeps the chore's rotation as the new base.
- TownFair's `use_boothSlime_2` keys `lightrig_rig`'s absoluteNode (rotation (−0.690, 0.556, 0.340, 0.315)), so after the player uses the slime booth every later townFair cut turns the rig from that rotation.
- TownFair's authored rig is tilted (its local Z points almost straight up), and its key and fill sit at local (15, −10.3, 14.4) and (15, −35.3, −385.6), not the template's (0, 25, 200) and (0, 0, −200).
- So the XZ test there is ill-conditioned, and the result depends strongly on that history.

## Light frames [EXE]

- A light's buffer position for types 0, 3 and 9 is `rot·(0,0,1)·1000`.
- For the shadow path, `rot·(0,0,1)` is the light's travel direction: the shadow camera's eye is upstream of the caster.
- A light's direction is its local +Z in the world, the direction toward the light for a directional light. [EXE 0x6bc750]
- A light's final colour is rgb = (Light Color Dark + (Light Color − Light Color Dark)·Dimmer)·Intensity, alpha = Light Color Correction. [EXE 0x6bc670]
- The buffer position of types 0, 3 and 9 (direction × 1000) is set in the light's position update. [EXE 0x6bcee0]

## Specular (VAR_SPECULAR_LIGHT) [EXE] [LOCAL pixel test]

- Per slot the term is `sat(sat(R·L̂)·A + B)²·att` with R = 2(N·V)N − V.
- It is scaled by the light's `final × fade × Light Intensity Specular`, by `sat(specColour·0.765625 − 0.015625)` and by `mfReflectivity × Render Specular Intensity`.
- It is added after the albedo multiply.
- A and B are the minimax fit of `x^(mSpecularPower/4)`; power 20 gives (1.136544, −0.136544).
- The variant needs a slot light with specular intensity and a non-black, non-zero material term, and then lights per pixel.
- FactorA, FactorB and ToonThreshold for a set's mSpecularPower are the minimax fit of x^(P/4) by sat(x·A + B)², run 0x668ce0 → 0x668ba0 → 0x668760 once when the material is built. [EXE 0x668ce0, 0x668ba0, 0x668760, 0x6a2588]
- The material build takes colour = Render Specular Color × mSpecularColor × the diffuse texture instance's Light Color Specular and intensity = the instance's Light Intensity × (Render Specular Intensity × the instance's Light Intensity Specular) × mfReflectivity ([materials](materials.md) "Texture instance draw keys"). [EXE 0x6a2588, 0x6a2375, 0x668a20]
- The variant needs a slot light with Light Intensity Specular > 1e-6 and a material not masked by zero intensity or a black specular colour. [EXE 0x9812c2, 0x6a2882]

## Environment maps (ENV_TEXTURE) [EXE 0x666d71]

- The programs are t3fxpack 1360–1504 (ps 645, 655, 716, 723) and 2720–2739 for lightmapped sets (ps 1413).
- The sampler slots come from the registration at 0x666d71: 14 sDiffuseMap, 16 sNormalMap, 20 sReflectionMap, 21 sLightMap, 25 sProjectedMap, 30 sEnvironmentMap.
- The mesh's slot-3 texture is bound to sampler slot 20, sReflectionMap.
- Per pixel, R = 2(N·V)N − V with the interpolated world normal and the vertex shader's unit view vector.
- The lookup is uv = R.xy·(0.5, −0.5) + 0.5: a 2D map using only R.xy, so a z mirror of the frame doesn't change it.
- The term is env(uv).rgb × env(diffuse UV).a × sMaterialSpecularIntensity, where sMaterialSpecularIntensity = mfReflectivity × Render Specular Intensity × the instance's factors.
- It is added after the albedo multiply.
- With VAR_SPECULAR_LIGHT it shares the intensity: (spec·sat(colour·0.765625 − 0.015625) + env·a)·intensity (ps 723).
- With VAR_SHADOW it is scaled by 1 − occ·sMaterialShadowIntensity like the lit colour (ps 1413), so it can be added before the shadow lerp.
- With VAR_ALPHA the alpha also gets dot(spec + env, sMaterialSpecularOnAlpha); every Ep101/102 set has mSpecularOnAlpha 0. [LOCAL]
- The lights stay per vertex on vertex-lit sets.
- No program has ENV_TEXTURE together with BUMP_TEXTURE.
- Ep101 has 135 such sets (glass blocks and panes, beacon pieces, the town fair windows, nether station and temple hub glass; maps env_environmentMapForestStage, NetherStation, WindowGlassTownFairB/C), and Ep102 has 211 (adding env_environmentMapGoldSorenCourtyardC). [LOCAL]

## Normal maps (BUMP_TEXTURE) [EXE]

- The programs are vs 294 / ps 295 (diffuse), ps 299 (with SH and specular) and ps 1175 (lightmapped).
- The vertex shader normalises (world tangent, w) as a 4-vector, then writes three rows (2b·B, 2b·T, 2N, −b·B − b·T − N), one per world axis.
  B = (N × T)·w, and b = sMaterialBumpDepth = mfBumpHeight × 2.6 (× the normal-map instance's +0xac, 1).
- The pixel shader dots the rows with (nm.a, nm.b, nm.g, 1) and normalises: n = b·B·(2a − 1) + b·T·(2z − 1) + N·(2g − 1).
  With a unit tangent and |w| = 1 this weights T by 1/√2 and B by 1/2.
- Every slot light and the SH take that normal per pixel.
- The specular uses it too and is × nm.r, a gloss mask.
- With a lightmap, the decoded lightmap is × sat(dot(0.57735, normalize(2b·a − b, 2b·z − b, 2g − 1))).
- The normal map is read at the diffuse UV.
- The exe does not flip the tangent sign w under a negative-determinant transform.
- Ep101 has 15 such sets and Ep102 18, all water (fx_waterStill_nm01, fx_waterFlow_nm; RGBA ≈ (255, 254, 128, 128), so red is 1 and the specular is unmasked), with bump 0.6 (b 1.56). [LOCAL]

### A set with both maps draws the normal map only

- No program has ENV_TEXTURE with BUMP_TEXTURE, so a set with both draws the normal map and drops the environment map.
- Ep104's swamp water `obj_waterFarlandsSwamp` (alpha 1, lightmap, `fx_waterStill_nm01`, `env_environmentMapForestStage`) is such a set. [LOCAL]
- Setting the water's `env_environmentMapForestStage - Texture` to white changes no pixel beyond frame-to-frame noise, while `fx_waterStill_nm01 - Texture` = black changes the water (25,034 px).
  [ORACLE ep104 farlandsSwamp cs_Enter_11]
