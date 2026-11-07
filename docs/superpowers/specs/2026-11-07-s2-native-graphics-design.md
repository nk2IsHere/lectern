# S2 native graphics

Status: design draft; N0 measured; N1 matches the ten most used materials; N2's first step draws the treasure room with them on a branch; nothing in the shipped path yet.
Decision: [graphics in native, editable formats](../../memory/decisions.md); goal: [one set of shaders for both seasons](../../memory/goals.md).
Research: [`research/2026-11-07/s2native/`](../../../research/2026-11-07/s2native/README.md), results in `$MCSM_DATA/evidence/s2native/`.

S2's look works today by replaying the exe: DXBC translated to GLSL, keyed by the exe's program keys, filled through the exe's constant-buffer layouts.
That proved the picture can be matched, but nothing in it can be read or edited.
This design replaces it with a small readable shader set and standard materials, and keeps the translated programs as the test oracle.

## What the packs really hold

- 68,865 distinct shaders; 68,602 after renaming registers and naming slots by parameter; 46,971 with literals left out. They are not accidental duplicates.
- Mesh is 65,641 of them (95%): 303 material CRCs, 14 live feature bits, about 230 combinations per material.
- Everything else is about 3,200 shaders from 77 `.fx` source files; FX_PostColor (1,474, 15 live bits) and Particle (784, 6 live bits) are most of it.
- At one feature key, 281 material CRCs give 272 distinct programs, 195 ignoring literals.
- A material's own code is small and lighting is shared:

| Feature key | Median length | Material's own (median) | Shared |
|---|---|---|---|
| ALLOW_HBAO, ENL_TEXTURE | 115 | 27 | about 70% |
| + ENV_LIGHTING | 1,169 | 47 | about 96% |
| + CIN_LIGHTING, ENV_KEY_LIGHT | 1,460 | 50 | about 96% |

The worst materials own 130–240 instructions and sample up to 26–34 textures.
T3MaterialData holds no node graph, so a material's logic exists only in its compiled shaders.

## The shape of a Mesh shader

Read from the interior material 0x6d31eeed94d31b31 and a second material at the same key (`dump_material.dart`):

1. Framework: HBAO, then the light terms (vertex light, Enlighten's irradiance and direction, or the light environment: about 1,100 lines in the rich form).
2. Surface: `albedo = texture(Input3, uv0).rgb + cb3[0].x * texture(Input4, sphereUV(reflect)).rgb`, times the object tint `cb2[8]`.
3. Combine: `colour = light * albedo + emissive (cb4)`.
4. Framework: height fog, desaturation, exposure, clamp to 4.

The second material adds a normal map (Input1, before the lighting, with the tangent frame) and alpha from Input3's alpha times `cb2[6].x`.
The surface part is the same lines at every feature key; only the framework around it grows.

## The target

### Materials are glTF

Each material becomes a glTF material in its mesh's file:

| S2 | glTF |
|---|---|
| diffuse input at its UV set | `baseColorTexture`, `KHR_texture_transform` for T3MaterialTransform2D |
| normal input | `normalTexture` |
| input alpha × object alpha | base colour alpha, `alphaMode` from Material - Blend Mode |
| emissive parameter | `emissiveFactor`, `KHR_materials_emissive_strength` |
| specular, sphere map, glow, outline, lightmap, Enlighten | our extension `MCSM_telltale_material` |

A material whose surface fits those fields needs no code.
A material that doesn't names a surface function in the extension.

### Surface functions are readable GLSL

One small file per distinct body that doesn't fit, shared by every material using it:

```glsl
// surfaces/sphere_add.glsl
void surface(in SurfaceIn s, inout SurfaceOut o) {
  o.albedo = texture(diffuse, s.uv0).rgb + param0 * texture(sphere, sphereUV(s.reflection)).rgb;
}
```

`SurfaceIn`: UV sets, vertex colour, world position, tangent frame, view and reflection vectors, material time.
`SurfaceOut`: albedo, alpha, tangent-space normal, emissive, specular, glow.
The exact fields come from the extraction below.
Pre-shaders (the small CPU programs) become plain expressions in the surface or stay as data on the material.

### Effects are readable GLSL with flags

- `effects/mesh.glsl`: the Mesh framework written once by hand, with its 14 live bits as flags, calling `surface()`.
- The other scene passes (shadow map, G-buffer, pre-Z, outlines, lines) call the same `surface()` for alpha and normal.
- Post, particle, compute and UI effects: one file per `.fx` source, about 77, most of them short.
- Flags compile as defines for the combinations a slice uses; a flag becomes a uniform branch only where measured cheap.
- Binding is by name through a small effect description, not by the exe's parameter ids or CRCs.

### The renderer reads those

The frame plan keeps its pass order (traced, and it is the look), but builds from materials and effects, not from program keys and the exe's buffer layouts.
Constant-buffer layouts become ours.
S1's .fmat shaders join as the S1 effect set in the same framework.

### The oracle stays

- The translated DXBC and `rdc_cmp`, `s2_plan_check` and the acceptance frames stay, outside the shipped path.
- A differential test compares each readable effect and surface against its translated program on random and captured inputs, per feature combination a slice uses.
- The bar is the D1 standard, not bit-exactness.

## Extraction

Surfaces are found by tool, not by reading 200 shaders:

1. Take each CRC's shortest Mesh program.
2. Slice its data flow backward from the combine step: what feeds albedo, alpha, normal and emissive, stopping at the framework's values.
3. Classify the sliced bodies: a body made only of texture reads and the field table above is a plain glTF material; the rest cluster into surface functions.
4. Emit the glTF fields or a GLSL draft; drafts are named and tidied by hand.

## N0 results (`surfaces.dart`, Episode 201's materials)

- Texture roles come from keys, not Input numbers: over Ep201's 14,932 materials 39 distinct texture sets stand behind 139 pass-0 CRCs, and five keys fill about 92%: diffuse (8648fa82d1dbee1a), `Material - Normal Map Texture`, specular (d5b57775db361670), emissive or glow (b3022ea7fd418b40), `Material - Environment Map`; unused ones hold the blank `color_000`.
- So the common material is one template of five inputs, close to glTF's own: base colour, normal, specular (`KHR_materials_specular`), emissive, plus our environment map.
- Taint from material inputs through each CRC's shortest Mesh shader: 303 CRCs give 132 bodies, median 9 material-only instructions (p90 18, max 134).
- Weighted by real use, of the 14,888 materials with programs: the top body covers 79.7% (one CRC alone, the interior's, 78.9%), five bodies 93.4% and twelve 97.5%, and Ep201 uses 55 bodies of the 132.
- The count leaves out instructions that mix in framework values (the environment map's reflection UV, normal mapping), so those roles sit in the framework's surface reads, driven by which inputs a material has.
- 44 materials name a pass-0 CRC with no program in any pack; what draws them is open.

## N1 so far (`research/2026-11-07/s2native/diff/`)

- `diff.swift` draws two fragment shaders of one interface on identical inputs and compares every pixel: random buffers and textures by name, integer textures and texture buffers as declared, and a generated light buffer of real lights (positions, radii, cones, colours, shadow info, projections).
- `sweep.py` runs a material's every feature key: the translated shader against `mesh.glsl` with that key's flags, buffers, samplers and varyings as defines.
- `mesh.glsl`, about 440 lines by hand, with ten surface files in `surfaces/`, matches all 1,312 feature keys of Ep201's ten most used materials within 1e-3; those ten are 14,282 of its 14,932 materials (95.6%).
- Mutations through the light code, the transparent ending and the alpha tail are all caught.
- The harness fills the alpha layer's texture so its tail runs; random floats never reach it, and a pass there meant nothing until a mutation showed that.
- Transparent forms have no clamp to 4, and `VAR_LINE_DEPTH_ALPHA_TEST` fades alpha by the layer in front.
- A surface that reflects normalises the normal once for every light term; the others read the interpolated normal as is. So it is a property of the surface (`SURFACE_REFLECTS`), not of the framework.
- `SurfaceIn` so far: `uv0`, `uv1`, `sphere`. `SurfaceOut` so far: `albedo`, `emissive`, `alpha`, `glow`.
- What the shaders turned out to be, in lighting terms:
  - a clustered loop over 128 environment lights (radius falloff, spot cones, gobos, moment shadows, a tetrahedral atlas for point lights);
  - the key light over four shadow cascades; a key-shadow term that also darkens the environment lights and the lightmap;
  - three cinematic rig lights sharing one moment shadow; with the rig on, scene light scales by the rig's balance and bounced light desaturates;
  - Enlighten, a lightmap and non-linear L1 ambient as independent terms.
- Random inputs can't reach every state; real frames stay the final check (N2).

## N2 so far (branch `fix-n2`)

First step, before any layout moves: `MCSM_S2_NATIVE_MESH=<dir>` makes the slicer replace a Mesh pixel shader's body with `mesh.glsl` and the material's surface, behind the translated declarations.
A slice then mixes native and translated shaders, and the existing player runs it unchanged.

Treasure room, the 90 A1 frames, same player, translated slice against native slice:

| Measure | Result |
|---|---|
| Native shaders | 269 of 3,465; 800 of 6,464 Mesh programs; both backends compile, 0 failed |
| Pixels the native shaders draw (a mutant painting them magenta) | median 87.4%, lowest 54.9% |
| Translated against itself, a second run | bit-identical, so every difference below is the shaders' |
| Pixels off by more than 2 levels of 255 | median frame 0.004%, worst frame 0.034% |
| Largest difference | 80 levels on one frame, a one-pixel line along a block's edge; 16 or less on the other worst frames |

- Vertex stages, the other passes and buffer layouts are still the exe's.
- Speed is not measured yet.
- A mutant writing a constant colour crashed the player at its first frame, and one that kept its inputs ran. The likely cause is that the compiler strips unused resources and the runner expects them; own layouts must bind only what a shader reflects.

## Phases

| Phase | Work | Proof |
|---|---|---|
| N0 | Extraction prototype; how many materials are plain glTF, how many surfaces | counts over all 303 CRCs |
| N1 | `effects/mesh.glsl` by hand for the treasure room's feature combinations; `SurfaceIn/Out` fixed | differential test against the translated programs |
| N2 | Slicer writes glTF materials, extension and surfaces; renderer draws Mesh passes from them | A1 acceptance unchanged |
| N3 | The other scene passes, post and compute effects as readable files | per-effect differential tests |
| N4 | Exe tables, program keys and DXBC bundles leave the shipped path; size and draw count measured | A1, 60 fps |
| N5 | S1's .fmat into the framework; one look pipeline | D1 and the corpus unchanged |

The renderer's open bugs (scenes that draw nothing, letterbox, the notification's background) are fixed in the new form, not the old.

## Open questions

- The names of the diffuse, specular and emissive keys (their roles are known from the textures they hold).
- What draws the materials whose pass-0 CRC has no program.
- How much of the 14 live bits' code is truly independent, or whether some combinations need their own paths.
- How close a hand-written framework gets to the translated programs before the D1 standard needs care with the order of operations.
- Vertex stages: the same split is expected, not yet measured.
