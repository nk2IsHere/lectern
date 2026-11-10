# S2 native graphics

Status: no custom format defines a treasure room slice's graphics: meshes and materials in glTF, textures in KTX2 and PNG, shaders as GLSL with the engine's bundles, no index; particles stay ours, Enlighten waits. Every shader Ep201 ships is native, every engine effect of the shared pack in all its variants, and the programs' sampler records are code. Speed work and the frames' oracle check (A1) come next.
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

Surfaces are found by tool, not by reading 200 shaders; [below](#surfaces-are-generated-gen_surfacepy-surface_gendart-in-the-slicer) is how.
A generated surface made only of texture reads and the field table above becomes a plain glTF material; the rest stay surface functions.

## N0 results (`surfaces.dart`, Episode 201's materials)

- Texture roles come from keys, not Input numbers: over Ep201's 14,932 materials 39 distinct texture sets stand behind 139 pass-0 CRCs, and five keys fill about 92%: diffuse (8648fa82d1dbee1a), `Material - Normal Map Texture`, specular (d5b57775db361670), emissive or glow (b3022ea7fd418b40), `Material - Environment Map`; unused ones hold the blank `color_000`.
- So the common material is one template of five inputs, close to glTF's own: base colour, normal, specular (`KHR_materials_specular`), emissive, plus our environment map.
- Taint from material inputs through each CRC's shortest Mesh shader: 303 CRCs give 132 bodies, median 9 material-only instructions (p90 18, max 134).
- Weighted by real use, of the 14,888 materials with programs: the top body covers 79.7% (one CRC alone, the interior's, 78.9%), five bodies 93.4% and twelve 97.5%, and Ep201 uses 55 bodies of the 132.
- The count leaves out instructions that mix in framework values (the environment map's reflection UV, normal mapping), so those roles sit in the framework's surface reads, driven by which inputs a material has.
- 44 materials name a pass-0 CRC with no program in any pack; what draws them is open.

## N1 so far (`research/2026-11-07/s2native/diff/`)

- `diff.swift` draws two fragment shaders of one interface on identical inputs and compares every pixel, by name: random buffers and textures, integer textures and texture buffers as declared, and a generated light buffer of real lights.
- Error is relative above 1, because random inputs reach values no frame does, where float rounding alone exceeds an absolute limit.
- Random inputs miss whole branches, and a pass there means nothing until a mutation shows it. The harness forces two by hand: the alpha layer's tail, and `RIG_DIM`, where visibility falls under one.
- `sweep.py` runs a material's feature keys, the translated shader against the effect with that key's flags, buffers, samplers and varyings as defines.
- `packages/mcsm_convert/lib/effects/mesh.glsl`, about 620 lines by hand, is the whole Mesh framework:
  - a clustered loop over 128 environment lights (radius falloff, spot cones, gobos, moment shadows, a tetrahedral atlas for point lights);
  - the key light over four cascades, and a key-shadow term that also darkens the environment lights and the lightmap;
  - three rig lights sharing one moment shadow, with scene light scaled by the rig's balance and bounced light desaturated;
  - Enlighten, a lightmap and non-linear L1 ambient as independent terms;
  - normal mapping and specular ([lighting](../../formats/s2/lighting.md) "Normal maps and specular"), unlit surfaces, alpha tests, transparent endings.
- `SurfaceIn`: `uv0`, `uv1`, `sphere`, `color`, `position`, `vertexNormal`, `tangent`. `SurfaceOut`: `albedo`, `emissive`, `alpha`, `glow`, `specular`, `gloss`; a surface may add `surfaceNormal()`.
- Mutations through the light, specular, transparent and alpha code are all caught.

## Surfaces are generated (`surface_gen.dart`, `surface_run.dart`, in the slicer)

Surfaces are found by running a material's translated shader symbolically: registers hold trees, anything fed by lighting is opaque, and the colour before fog splits into light × albedo + emissive + specular light × specular colour.
The trees print as GLSL, with shared values as locals. So a slice writes its own from the install, and none go in git.

- The generator takes all 303 materials. Swept on 24 keys per material, spread over each one's feature keys, the 275 plain ones hold 269 outright matches.
- Of the rest, one fails at a key that drops the position the effect needs, and the slicer keeps such a key translated; five sit at 0.00104 on 76 values, with no use in Ep201.
- Three material models beyond the plain one: GGX specular, cloth's sheen, and water's dielectric, each a flag in the effect.
- View-dependent surfaces read the view's inputs as their own. Twenty of them were swept: seven match outright, and the rest differ on sparse values, most in sun glints where an exponent of 400 amplifies rounding. One more, `4735867d68dd1426`, differs on 18 of 262,144 values, by up to 0.008, with no use in Ep201; none of these has been traced further, so real frames judge them.
- Anything the generator refuses still falls back to translation, and the slicer lists it in `shaders/not_native.txt` and says how many. A refusal is a to-do, not an end state.

## N2 so far

The slicer replaces a Mesh pixel shader's body with the effect and the material's generated surface, behind the translated declarations, and the player runs the slice unchanged. `MCSM_S2_TRANSLATED_MESH` keeps every shader translated, for comparisons.

Treasure room, the 90 A1 frames, same player, translated slice against native slice:

| Measure | Result |
|---|---|
| Native | every vertex, pixel and compute shader the slice uses; `not_native.txt` is empty |
| Bundles | 3,465 shaders, 0 failed; Metal 60 MB → 13 MB, Vulkan 97 MB → 25 MB |
| Translated against itself, a second run | bit-identical, so every difference below is the shaders' |
| Pixels off by more than 2 levels of 255 | median frame 0.015%, worst frame 0.077% |
| Largest difference | 34 levels on the median frame, 44 on the worst frames, on isolated pixels; the worst frame's are grain in soft shadow edges |
| A1 against the exe, idles pinned, at Mesh pixels only, not rerun since | 87 of 90, the same three misses with the same scores as the translated slice |

- Buffer layouts are still the exe's, and materials are not glTF yet.
- A test shader writing a constant colour crashed the player at its first frame, and one that kept its inputs ran. The likely cause is that the compiler strips unused resources and the runner expects them; own layouts must bind only what a shader reflects.

## N3 so far

- `lib/effects/post/` holds the post chain by hand, one small file per effect, and `effects.txt` names which file draws which effect: glow, Gaussian blur, depth of field, motion blur, HBAO and its passes, SMAA, the tonemap and the final resolve.
- Scene passes (shadow, pre-Z, G-buffer, linear depth, lines, outlines) are a material's alpha test around a fixed output, so `generatePassShader` prints each whole from its translated form; the line rasteriser is by hand.
- `mesh_vertex.glsl` is Mesh's vertex stage, with the material's UVs generated (`generateVertexUv`); a material that moves its vertices gets its position, normal, depth and light generated too. Other vertex stages print whole.
- Real frames found what random inputs couldn't, in three kinds: a second render target the harness didn't compare (it now folds in), texel sizes no frame has (the harness now uses real ones, which also cleared the lightmap residual), and position arithmetic that must match to the bit between passes.
- `lib/effects/compute/` holds the treasure room's compute by hand: skinning, depth reduction, light depth parameters, light clustering, cascades, caster culling, moment blurs and line generation. A third column in `effects.txt` gives a file's defines per effect. They have no differential test of their own; the frame comparison above is their check.
- Every engine effect of the shared pack has its file now, in all its variants: particles (both stages: billboards, 2D and 3D facing, 3D rotation, smooth sheets, soft depth, vertex textures, clustered lighting), FX_PostColor's 768 feature mixes, HBAO at every quality and form, the old depth of field, the new glow's kernels, the brush look, FXAA, the line resolves, the old screen-space light passes, bokeh, Enlighten's dusters and the moment blurs. A file declares the features it implements (`// Features:`), and the slicer keeps any other variant translated.
- Their check is the A/B sweep (`research/2026-11-10/s2native2/`): every shader of the effect's programs, translated and native, drawn or dispatched on the same random inputs (vertex stages as pixel stages with every output folded in; kernels with every written texture and buffer compared), integer members held small so viewports and indices land in the textures, lights within reach, and multisampled inputs filled per sample. A mutation of a light term, a blur weight or a resolution constant fails it; the duster kernels light few of their random dusters, and past four samples the line resolves read the same undefined samples in both forms. Of the 1,283 shaders swept, one differs: SMAA's blend weights, on 82 of 524,288 values by up to 0.0024, its search's rounding as the translator's own residual against the exe.
- Frames, the owner's Ep201 route on one player, the live slice against its clone with every engine effect native (two runs of the base were identical): the recap at 20, 40 and 60 s differ on 41, 62 and 311 pixels (at most 4, 4 and 16 levels, at anti-aliased edges), the treasure room at 150 and 250 s on 47 and 19 (at most 2), BeaconTown at 303.5 and 383.5 s on 14 and 20 (at most 4); the events are byte-identical. The differences are float order (fused multiply-adds where the translation multiplies then adds) that SMAA's edge thresholds sometimes tip.

## Programs by effect, as done

Measured over the treasure room's 7,890 programs (58 effects): 49 effects have one draw state and one sampler set; the rest two. Draw states were already code (`s2MeshDrawState`); every non-Mesh program's sampler set is `s2ProgramSamplers` (all 38,381 at quality 0 in the five packs; higher qualities move the shadow lookups' records), and Mesh's follow the material and go unread.

- The slice keeps the GLSL it compiled, a file per program stage named by the program's key, under its effect and bundle shard (formats/port/slice.md "shaders/"). Native bodies are kept once and included.
- The renderer reads a shader's interface from its declarations (`s2ShaderRecordFromSource`): checked against every record of a slice before the records went, all 3,465 agreed.
- Native vertex inputs are named by register and semantic; a block the compiler drops becomes a plain struct in the kept file.
- A program the renderer's fallback would draw with the same code is left out: 15,600 entries became 8,265, Metal 34 MB and Vulkan 55 MB, against 22 and 36 with an index; the kept GLSL is 63 MB.
- Frames stayed within 1 level of 255 at every step.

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

## From here to no exe tables

The goal (owner, 2026-11-07): no custom formats define S2's graphics. Particles have no standard form, so they stay ours, as readable values; light probes and Enlighten's data wait for the all-assets-editable goal.

N1 and N3 left native code behind the translated declarations. What is left, in order, each step landing with frames unchanged against the step before:

1. Own declarations. Done for the frame's buffers: `lib/effects/buffers.glsl` declares each as a plain uniform block with named fields; the exe's layouts are std140 already, and binding is by block name, so the bytes don't change. Effects read `Camera.field` instead of rows, generated code's rows are named as it is spliced (`EffectBuffers`), and frames stayed within 1 level of 255. Bundles grew with the names, Metal 13 MB → 21 MB and Vulkan 25 MB → 34 MB; left for the size work. Still the translated shader's: varyings, textures, outputs and the material buffers.
2. Records from the effects. A shader's record (blocks, textures, samplers, attributes) comes from what the composed shader declares, so a native shader needs no translation at all at slice time beyond the generated surface.
3. glTF materials (N2). Over the treasure room's 1,368 materials, a CRC fixes almost everything a compiled material holds: 80 of 81 CRCs have one parameter layout, and of 166 CRC-and-slot groups only 38 vary in their textures and 21 in their shader inputs. So a material splits in two: one template per distinct compiled body (parameters, transforms, pre-shaders, passes), shared in `materials/templates.json`, and a small glTF material in its mesh's file holding what differs, under `MCSM_telltale_material`. Done, with frames bit-identical; the slice's material files went from 33 MB to 2.3 MB. That file is a stage, not the end: no custom data stays around graphics (owner, 2026-11-07). Its contents leave for standard homes: parameter layouts into each surface's GLSL as a named block, pre-shaders into GLSL or the material's values, UV transforms into `KHR_texture_transform`, textures and alpha into glTF's own fields, passes into what the effect declares. Then `templates.json` goes, and what is left in the extension is only values no standard has a field for.
4. Meshes in glTF only. Done: the stored buffers sit in the `.glb` under a mesh no node uses, the stored position as glTF's `POSITION` (the scene importer wants one), the rest as `_S2_` attributes; frames within 1 level. Was: `.s2vtx` folds into the mesh's `.glb`: its stored buffers go in the binary chunk as they are, with accessors over them (`KHR_mesh_quantization` covers the 11 stored formats the treasure room uses), batches as primitives and the decoded copy gone, so a mesh stops being stored twice. Every glb the player loads also goes through the scene importer, which must take the packed accessors. Open: what the fourth lane of a stored normal or tangent holds, and where the 183 meshes with no `.glb` of their own go, 175 of them with skinned names.
5. Textures in a standard container. Done: 750 KTX2 files in the treasure room, `sliceTextureInfo` reading either form; frames within 1 level. Was: A slice's `textures/<stem>.json` (the exe's texture header) and `<stem>.bin` (exact texels a PNG can't hold: block-compressed formats, arrays, cubes) become KTX2, which holds those formats, mips, arrays and cubes; filter and wrap go to glTF samplers, and the few Telltale values with no field (HDR lightmap scale, toon gradient cutoff) to KTX2 key-values.
6. Programs by effect (N4). Decided (owner, 2026-11-07): no index file at all; the slice ships the GLSL it compiled and the engine's bundles, a shader's bindings come from its GLSL, and what a program adds (its stages, draw states, sampler states) becomes code in the renderer. The record a shader carries today (`shaders/programs.json`: program keys, blocks, textures, samplers, vertex inputs; `build.json`: shard and entry) is custom data; its end is none. A native shader declares its whole interface in GLSL: frame blocks from `buffers.glsl`, material parameters as a named block from its surface, textures by role, vertex inputs by semantic, so names carry what the record says. The slicer compiles each (effect, surface, flags) the draws can ask for under an entry name made of those three, and the renderer derives that name from a draw and binds by the engine's reflection. The exe's rules for which features a draw asks for stay as traced code; its per-program sampler table becomes code too, or follows from the texture's values. The translated programs leave for an oracle-only slice mode. With this the template file's last users (passes, parameter rows, texture slots) move to the surface's GLSL and the material's glTF, and it goes.

## Open questions

- The names of the diffuse, specular and emissive keys (their roles are known from the textures they hold).
- What draws the materials whose pass-0 CRC has no program.
- How much of the 14 live bits' code is truly independent, or whether some combinations need their own paths.
- Vertex stages: the same split is expected, not yet measured.
