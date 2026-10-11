# SP3e3 report: caster bounds, map contents, PCF sampler, gutter and viewport, glow (S1 GameApp.exe)

Saved verbatim from the RE agent's report; subagents can't write report files.

**Tags.** PROVEN means read at the cited address, shader or file. INFERRED means reasoned but not read directly.

**Outcome.**
- Q1, Q3, Q4 (viewport) and Q5 are closed.
- Q2 is partly closed: which objects produce a shadow-map batch is proven, but which views each object is submitted to is not traced.
- Two corrections to the SP3e2 report change what we build:
  - the map is drawn into texels **[1,1023)²**, not [0,1022)²;
  - there is a **1-texel sampling shift**, caused by an integer-division bug.

## Q1. Caster AABB (render object `+0x31c..+0x330`)

**Where it is computed.** 0x6a8910 is called by the shadow handlers for type 3 (0x681b46), type 4 (0x681e76) and type 9 (0x6813ee). It has an inlined twin in the per-frame render-object update 0x6aa980. A frame stamp at `+0x484` (against `[0xdd3ce8]`) makes the box compute once per frame, by whichever runs first. PROVEN.

### Skinned agent

An agent is skinned if 0x6a84a0 returns a SkeletonInstance. That is the agent's own instance, or the one from "Render Share Skeleton With Agent" (`+0x370`).

**Full mode** (render object `+0x3bd` = 1) — PROVEN, 0x6a8db4 → 0x69dac0:
```
box = empty
for every mesh in the agent's mesh list
    (mesh 0 at +0x40, then [+0x1e8] stride 0x19c, count [+0x1e0]+1;
     NO visibility test: the "Mesh X - Visible" flag +0x19a is ignored)
  for every bone palette p of the D3DMesh (mBonePalettes @ D3DMesh+0x1bc)
    for every PaletteEntry e in p with e.mNumVerts > 0          (entry stride 0x38)
      b  = skeleton index of e.mBoneName      (0x69ff30 caches it via 0x68d8d0)
      c' = S_b · e.mBoundingSphere.center     (row-vector 4x4 at SkelInst+0x14 + b*0x40)
      r  = e.mBoundingSphere.radius           (not scaled)
      box.min = min(box.min, c' - r);  box.max = max(box.max, c' + r)
if at least one entry contributed: +0x31c = box.min, +0x328 = box.max   (else keep the old box)
```
- **`S_b` is rigid (rotation and translation only)** — PROVEN, built in 0x692470 by 0x672290 from a quaternion and a translation:
  - `S_b = [agentWorld⁻¹ · boneWorld_current] · boneRestGlobal⁻¹`
  - `agentWorld` comes from 0x4ebdf0 (agent node world quaternion and position).
  - `boneRestGlobal` is bone record `+0x20` (quaternion) and `+0x30` (position).
  - `boneWorld_current` is bone record `+0x9c..+0xb4`.
  - So `S_b` is the skinning matrix in agent-root space, with no scale.
- **The spheres are in bind-pose model space.** PROVEN from data: Jesse's torso entry centres are at y = 0.82–1.32 and the head at 1.757.
  - Each sphere is the circumsphere of the entry's box: centre = box centre, radius = half-diagonal. [LOCAL]
  - Entries with nVerts = 0 have a zero sphere. The exe skips them.

**Cheap mode** (`+0x3bd` = 0) — PROVEN code, conditions partly INFERRED:
- It reads the "root" bone transform (0x6907d0, symbol "root" at 0xc38784) before and after the light skeleton update 0x693970(flag=1) → 0x693a10.
- It then moves the old min and max corners separately: `rotate(corner, q_new·conj(q_old)) + rotated Δpos`, without re-boxing. The exact product order is not verified.

**When each mode runs** (0x6ac876–0x6ac8bc, in 0x6aa980; `+0x3bd` is written there as `[renderObj+0x10]+0x3ad`):
- The flag starts at 1 (constructor 0x6a4abc).
- It is set to 0 when the object was submitted to no view this frame, or only to views of "kind 1" (`[ebp-0xf4]`, not decoded).
- When it goes back from 0 to 1, a full recompute is forced: 0x6a0280(skel, 0, force=1).
- So a caster visible in the main view uses full mode. INFERRED.

### Rigid agent

There is no SkeletonInstance, so 0x6a8910 skips straight to the corners. The box is the static union from 0x69c080. PROVEN:
- It is the union of the mesh-entry box `+0x14..+0x28`, over every mesh with `+0x199` ("initialised"; visibility is not tested).
- The mesh-entry box is copied from **D3DMesh.mBoundingBox** (`+0x38`, metaclass 0x4e8ed1) at 0x6a0d18.
- The box is the **stored file value**, including the "max = max(vertex max, 0)" quirk. That no recompute happens at load is INFERRED (none found).
- A skinned agent whose palettes contribute nothing also keeps this static box.

### Corners and centre (0x6a8f30) — PROVEN

- Corner order:

  | Corner | Value |
  |---|---|
  | c0 | (mnx, mny, mnz) |
  | c1 | (mnx, mny, mxz) |
  | c2 | (mnx, mxy, mxz) |
  | c3 | (mnx, mxy, mnz) |
  | c4 | (mxx, mny, mnz) |
  | c5 | (mxx, mny, mxz) |
  | c6 | (mxx, mxy, mxz) |
  | c7 | (mxx, mxy, mnz) |

- World corner = `T_A + R(Q_A)·(scale ⊙ c)`, with `scale = "Render Axis Scale"(+0x350..358) × "Render Global Scale"(+0x34c)`. The matrix is built by 0x674320 as S then R, then T is added.
- C = the mean of the 8 world corners (×0.125).
- **Correction:** 0x680910 computes the eye distance as `0.7·|c0 − c7|`, and `c0 − c7 = (Δx, Δy, 0)`, the local XY diagonal.
  - Eye placement only shifts light-view z, so it only affects z snapping.
  - x and y are snapped relative to C, because right·eye = right·C.

### Treehouse values (bind pose; agent-root space; [LOCAL] episode mount)

Source: `castbounds.py`.

| Agent | Mode | min | max |
|---|---|---|---|
| Jesse | skinned | (−1.107, −0.143, −0.575) | (1.108, **2.431**, 0.535) |
| Axel | skinned | (−1.669, −0.264, −0.572) | (1.672, 2.742, 0.612) |
| Olivia | skinned | (−1.107, −0.143, −0.695) | (1.109, 2.381, 0.583) |
| Reuben | skinned | (−1.921, −1.187, −1.883) | (1.922, 2.656, 1.959) |
| obj_headDragon | skinned | (−0.600, −0.319, −0.651) | (0.600, 0.881, 0.573) |
| obj_wingsDragon | skinned | (−0.901, −1.637, −0.787) | (0.902, 0.209, 0.391) |
| obj_montageSandABlocks | rigid | **(−49, −1, −53)** | **(0, 2, 0)** |
| obj_shears | rigid | (−0.265, −0.031, −0.133) | (0.265, 0.031, 0.751) |
| obj_flintSteel | rigid | (−0.203, −0.234, −0.016) | (0.203, 0.234, 0.016) |

- **Jesse:** the box top comes from the **hidden** `skM1_jesse_helmetViking` sphere (centre y 1.911, r 0.520). Hidden helmets and mouths count.
- **obj_montageSandABlocks:** the stored-max clamp turns 1 m blocks at negative coordinates into boxes that reach the origin. This caster's map covers about 53 m, about 5 cm per texel.
- **obj_shears:** Axis Scale (0.5, 0.5, 0.55) is applied.

## Q2. What goes into caster i's map

**PROVEN:**
- Each caster gets its own render view, "ShadowMap %s" (0x680e10 → 0x65a950), with the fitted orthographic camera.
- The generic batch build 0x6a1ba0 (at 0x6a3cfa–0x6a3d8a) emits a bucket-10 (shadow-map) batch for every render object that meets three conditions:
  - the view's pass mask `[view+0x5c]` has bit 10;
  - **Cast Shadow** (`+0x40a`) is set;
  - **TriangleSet.mFlags & 0x100** is set.
- That batch has render-state field 5 (cull invert) = `[0xe06d6c]`. It is never written, so it is 0 (bss): no cull inversion, and the material's own cull mode applies.
- 0x6834e0 only checks `[pass+0x60+4·10]` for draws.
- All 226 treehouse caster sets have flag 0x100, including Axel's **alpha-blended** fishBowl (alphaMode 1), so the flag does not exclude blended sets.

**INFERRED:**
- Objects are submitted to views by the generic per-view path (0x6aa980), not by a caster-only list. So each map most likely holds **every Cast-Shadow object inside caster i's orthographic box**, near and far planes included.
- Hidden meshes are probably not drawn (visibility `+0x19a`), even though they enlarge the bounds.

**Recommendation:** submit all casters' items to every tile and let the engine frustum-cull them. When casters don't overlap, this matches both readings.

## Q3. PCF sampler and program variant

**sShadowMap is texture slot 10, not 24.** "Slot 24" is its variant bit, 14 + 10, set by 0x97ec20.

**RT sampler state** — PROVEN, 0x46cc20, usage 15 → 0x46ccfc:
- With hardware shadow maps (caps bit 0): format code 0x31 → `[0xdd3b7c]` = 0x4d **D3DFMT_D24X8**, with sampler **filter bit = 1**.
- Without them: DF24 with point filtering.
- Address U and V are 0 → `[0xdd3aa8]` = **CLAMP** (3) (0x47f016).

**Apply to the device** — PROVEN, 0x67def0:
- filter = 1 → MAGFILTER = LINEAR.
- MINFILTER = LINEAR, or ANISOTROPIC only when slot-type == 1 and caps bit 9.
- MIPFILTER = LINEAR if caps bit 8, otherwise POINT (the map has 1 mip).
- So it is a **bilinear hardware compare: 2×2 weighted PCF per tap**. That bilinear-weighted compare is the standard vendor D3D9 behaviour (INFERRED).

**Variant flags** (0x683658–0x6836a5, passed to 0x65f8e0 for effect 48). Feature bit order is from the table at 0xdee058:

| Flag | Variant | Condition | Treehouse |
|---|---|---|---|
| 0x1000 | VAR_PCF_SAMPLE | caps bit 0 | set |
| 0x2000 | VAR_SHARP_SHADOWS | scene `+0x1ac` "FX Sharp Shadows Enabled" (setter 0x493bd0) | false |
| 0x8000 | VAR_LINEAR_DEPTH_FETCH | render feature 9 "shadowlineardepth" on, or the alpha-set pass | see below |

- Feature 9 is **not** in the internal-level-0 mask (0x46d220: level 0 = 0xff, plus 0x100 "lineardepth" if INTZ).
- **Opaque receivers on PC therefore use program 41425 (VAR_PCF_SAMPLE).** PROVEN, given hardware shadow-map caps.
- The alpha-set occlusion pass uses 41429.

## Q4. Clear, gutter and viewport

- **Viewport** — PROVEN:
  - The view struct's gutter `[pass+0x40]` = `[0xda610c]` = 1 (0x680f01).
  - 0x65a560 → 0x63b110 applies `x += g; y += g; w −= 2g; h −= 2g`.
  - So the map is drawn into **[1, 1023)²** of the 1024² target.
- **Sampling matrix** — PROVEN, 0x680250:
  - `s = (size − 2g)/size = 1022/1024`.
  - The intended offset is computed as `cvtsi2ss(eax)` after `idiv`, so it is integer `1/1024 = 0`.
  - Sampled UV is therefore ∈ [0, 1022/1024] against content at [1/1024, 1023/1024]: a **1-texel shift** toward −u/−v.
  - The texel 0 row and column (the gutter) and texel 1023 (reached by clamp) hold the clear depth, so out-of-box reads come out lit.
- **Gutter colour:** shadow struct `+0xac` = 0 and `+0xb0` = 0 (constructor 0x6842b0). Type 3 never writes them. PROVEN.
- **Clear:** the pass-target struct 0x486b20 defaults to colour (0,0,0,0) at `+0x4c` and depth **1.0** at `+0x5c`; 0x680e10 changes only the flags (0xa, 2) and `+0x6c/+0x70` (0,0). Clear depth 1.0 is INFERRED from the layout.

## Q5. Glow

**BufferPost[38]/[39]** — PROVEN:
- BufferPost (slot 12) is filled by 0x97dac0 (esi = arg 2), from the struct the scene builds at 0x659500.
- [38] = struct `+0xc8` = scene `+0x27c` **"FX Bloom Threshold"** (setter 0x493f60).
- [39] = `+0xcc` = scene `+0x280` **"FX Bloom Intensity"** (setter 0x493f80).

**Glow-prepare PS 4054** — PROVEN:
```
mask = max( sat(lum − Threshold) · BloomIntensity , sGBuffer0Map.w )
out  = c² · mask · 0.5   (RGBM)
```
- With bloom 0, the luminance term is 0, but `sGBuffer0Map.w` (written by the "Glow" pass, SceneGlow `sGlowIntensity·v0.x`) still passes. That the Glow pass writes this alpha is INFERRED.
- The 5-level combine, PS 4056, has no intensity scale.

**Verdict:** obj_sunForestStage's 0.25 glow **is visible** in the treehouse. INFERRED, because the final add (post passes 6 and 1) was not traced.

## Still open

1. **View submission (Q2).** Does 0x6aa980's caller frustum-cull every Cast-Shadow object against each ShadowMap view, or restrict it to caster i? Are hidden meshes and alpha-blended sets (fishBowl) drawn into the map, and with which effect-8 variant?
2. **Cheap-mode bounds.** What view "kind 1" is (`[ebp-0xf4]`, 0x6ac4cc); the root-delta product order; and 0x693a10.
3. **Gutter clear.** Whether the clear covers the gutter or only the inset viewport, which would leave stale gutter data; and the meaning of pass flags 0xa / 2 and `+0x6c/+0x70`.
4. **Final glow composite.** How post passes 6 and 1 add the glow to the image, and how the Glow pass writes the G-buffer alpha.
5. **Oracle checks** under CrossOver: bilinear hardware PCF, and the 1-texel shift.

## Files

**Repo** (source only):
- `research/2026-10-10/sp3e3/palspheres.dart`: dumps palette spheres, stored mesh boxes and triangle-set flags, using the slice's episode mount (`--manifest`).
- `research/2026-10-10/sp3e3/castbounds.py`: the bind-pose caster AABBs.

**Drive**, `/Volumes/external/mcsm-data/research/2026-10-10/sp3e3/`:
- Data: `caster_meshes.tsv`, `caster_palspheres.tsv`, `caster_bounds_bind.txt`.
- Bounds and skeleton listings: `bounds_6a8910`, `skinbounds_69dac0`, `palmap_69ff30`, `skelupdate_692470` / `693970`, `staticbounds_69c080`, `robj_frame_6aa980`.
- Shadow pass and sampler listings: `shadowmap_pass_680e10`, `pass_viewport_65a560`, `shadowmatrix_680250`, `rt_usage_sampler_46cc20`, `sampler_apply_67def0`, `features_46d220`, `batch_shadowbucket_6a3d0f`.
- Post listings: `postparams_659500`, `bufferpost_97dac0`.
- All listings have the `.asm` extension.
