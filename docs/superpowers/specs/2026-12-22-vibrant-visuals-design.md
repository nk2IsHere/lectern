# A Vibrant Visuals look: design

An opt-in look modelled on Minecraft's Vibrant Visuals. The faithful look stays the default. The claims about our code
come from reading the source. No build and no player ran for this design. "Inferred" marks a conclusion that no source
or measurement states.

Short paths: `builder/` is `packages/mcsm_look/lib/src/render/builder/`. `effects/` is
`packages/mcsm_look_scene/shaders/effects/`. `pbr/` is `packages/prismarine_pbr/` of prismarine at the commit that mcsm
pins, `69f3e2f`.

## Summary

- S2 fits the look well. Its key light is a real-time directional light with cascades. Its lightmaps hold only bounce
  and sky light.
- S1 fits it partly. Its lightmaps hold most of the light of the sets and its shading runs in display space.
- No material in either season has metalness, roughness or subsurface data. The base textures have block names. A table
  from texture name to material values can cover most sets.
- prismarine already has a PBR renderer, `prismarine_pbr`, with GGX lighting, froxel fog with light shafts, screen-space
  reflections, bloom, auto exposure and four tone maps. It ran on Metal and Vulkan. mcsm does not use it yet.
- Recommendation: extend the forward shading of the current effects with a second lighting body. Take the fog,
  reflections and exposure passes from `prismarine_pbr`. Do S2 first.
- A mod that a player adds cannot do this today. A compiled-in mod needs seven new hooks.

## The model

Vibrant Visuals exists for Bedrock only. These are its parts, from [the wiki](https://minecraft.wiki/w/Vibrant_Visuals)
and from Microsoft's [creator pages](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/).

| Part | Behaviour | Source |
|---|---|---|
| Materials | One map with metalness, emissive, roughness and an optional subsurface channel. Uniform values are allowed in its place. A global fallback covers blocks without one. | [texture sets](https://learn.microsoft.com/en-us/minecraft/creator/reference/content/texturesetsreference/texturesetsconcepts/texturesetsintroduction), [lighting](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/lightingcustomization) |
| Direct light | Cook-Torrance specular and Lambert diffuse, sun and moon in lux, point lights with a colour per block | wiki, lighting |
| Shadows | Soft, or blocky on a grid of 16 texels per block | [shadows](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/shadowscustomization) |
| Reflections | A sky cube map and screen-space reflections. Transparent surfaces other than water get no screen-space reflection. | lighting |
| Fog | Volumetric, with Henyey-Greenstein scattering for air and water | [fog](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/volumetricfoglightshaftscustomization) |
| Water | Colour from particle content, waves in the normals and caustics from a texture. The geometry does not move. | [water](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/watercustomization) |
| Sky | Rayleigh and Mie scattering with key frames over the day | [atmosphere](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/atmosphericscustomization) |
| Final colour | Bloom, auto exposure, grading for shadows, midtones and highlights, a choice of tone maps | [grading](https://learn.microsoft.com/en-us/minecraft/creator/documents/vibrantvisuals/colorgradingtonemappingcustomization) |

In Vibrant Visuals a glowing pixel blooms. It does not light the blocks around it (wiki). The light of a torch comes
from a separate point light.

## Data

### Materials in the converted scenes

The numbers come from a read-only scan of the glTF headers of all season meshes on 2026-12-22. Each cell gives the share
of materials, then the share of triangles, in percent. Base textures are on all of them.

| Input | S2 sets | S2 objects | S1 sets | S1 objects |
|---|---|---|---|---|
| Materials scanned | 11,792 | 13,075 | 7,671 | 26,335 |
| Lightmap | 99 / 99 | 32 / 66 | 89 / 97 | 32 / 79 |
| Normal map | 3 / 6 | 5 / 9 | 0 / 0 | 1 / 2 |
| Specular shading | 4 / 11 | 2 / 6 | 1 / 0 | 2 / 1 |
| Specular map | 4 / 11 | 2 / 5 | none | none |
| Gloss value | 4 / 11 | 2 / 6 | none | none |
| Emissive texture | 5 / 4 | 2 / 2 | 4 / 1 | 4 / 2 |

- For S2 the lightmap row counts materials with the lightmap's UV set.
- Characters have a base texture and diffuse shading only.
- 298 of the 11,792 S2 set materials, 2.5 %, have a real environment map. They cover 4.5 % of the set triangles. Nearly
  all others point to a black texture. The twelve maps have names such as `env_environmentMapIronOre` and
  `env_environmentMapDiamondB`. They mark surfaces that the artists wanted to shine and can check the material table.
- Light probe files exist for 18 S2 scenes (`docs/formats/s2/lighting.md:218`). S2 also has L1 ambient light and, in
  about 30 scenes, real-time indirect light from Enlighten (`effects/bodies/mesh_light.glsl:70-117`).

### Missing material inputs

Metalness, roughness and subsurface are missing in both seasons. S2's gloss can give roughness for the 11 % of set
triangles that have it. The glTF `roughnessFactor` and `metallicFactor` hold derived or constant values.

The name of the base texture identifies the block, for example `tile_ironA`, `tile_leavesBirch`, `tile_quartz` or
`fx_waterStill_greyscale`. The sets use 1,022 base textures in S2 and 875 in S1.

| Share of set triangles | S2 | S1 |
|---|---|---|
| Base texture with the prefix `tile_` or `fx_` | 82 % | 89 % |
| House atlas that mixes blocks | 11 % | about 0 % |
| Other textures, mostly props | 7 % | 11 % |

A data table from name pattern to metalness, roughness, emissive and subsurface can thus cover most of both seasons.
It has the same role as Bedrock's uniform values and global fallback. Two gaps remain.

- **Atlases.** At least 40 % of Beacon Town's set triangles use house atlases. One value per texture is wrong there.
  Such a texture needs a mask texture. A person can paint it or a tool can match its tiles to known textures (inferred).
- **Detail.** One value per block gives a flat gloss. A roughness from the brightness of the base texture adds variation
  without new files (inferred).

### Baked light

- **S2.** The lightmap holds bounce and sky light, not the key light (`docs/formats/s2/lighting.md:31`). The alpha of
  its third layer holds the baked visibility of the key light (`lighting.md:29`). Colour and strength of the sun can
  change freely. Its direction must stay, since the baked visibility is made for it.
- **S1.** A baked map lights 97 % of the set triangles and 79 % of the object triangles. It is squared, scaled and
  multiplied with the base colour (`effects/bodies/four_lights_surface.glsl:62-73`). It holds the direct light as well
  (inferred from the few dynamic lights that reach the sets). A new sun would light these surfaces twice. The map cannot
  be split into sun and sky without a new bake.
- Vertex colours in S2 hold wind and alpha data, not light. S1's sets hardly have any.

## Lights

The numbers are a count over the 128 `adv_*` scenes, 48 in S2 and 80 in S1. They count placed lights, not lights in a
frame.

| | S2 | S1 |
|---|---|---|
| Scenes with a shadowed directional light | 26 of 48 | none as a lit light |
| Scenes with any directional light | 37 of 48 | 50 of 80, mostly fill light for clouds and characters |
| Shadow-only lights | none | 73 scenes with one map, 21 with cascades |
| Point and spot lights per scene, median and maximum | 100 and 229 | 17 and 91 |

- **Sun.** Beacon Town's `light_ENV_D_Sun` has the colour (1, 0.92, 0.51) and four cascades. Other scenes call it `Key`.
  Ep205's night town has a blue-green one of the same type, which acts as the moon. The data does not separate sun and
  moon. A small table per scene can.
- **S2 shadows.** Moment shadow maps serve the key light and about 2 to 10 local lights that a frame needs.
- **S2 local lights.** The renderer keeps up to 128 lights per frame in a grid of 32-pixel tiles with 16 depth slices
  (`mesh_light.glsl:447-459`). The treasure room places 76 of them and lists about 8 per frame.
- **S1 lights.** Directional lights fold into spherical harmonics (`packages/mcsm_look/lib/src/lighting/light.dart:7`).
  A draw gets four point lights. Shadow lights darken towards a shadow colour and add no light
  (`four_lights_surface.glsl:97-102`).

The artists already placed local lights at many lamps in S2 (inferred from the counts). Emissive blocks therefore need
bloom first. New lights are needed only where a glowing block has none near it.

## Passes

### Parts that exist

S2 has all of these, in the order of `builder/effect_passes.dart:588-637`.

| Pass | State | Use for the look |
|---|---|---|
| Cascades and local shadows | Moment maps in one atlas | Reused. The fog can sample them. |
| G-buffer | RGBA8 with view normal and motion | Reused. Roughness is missing. The main pass overwrites it with the glow mask when motion blur is off (`effect_passes.dart:158-171`). The look must give the mask its own target, as motion blur does. |
| Depth, linear depth | Kept through the frame | Reused |
| Ambient occlusion | HBAO, half size at high resolutions | Reused |
| Light grid | Compute, 3D texture | Reused by the main pass and the fog |
| Fog | A height formula per pixel (`mesh_light.glsl:23-31`) | Replaced by froxel fog. Its colour and density give the start values. |
| Glow, depth of field, tone map | Keys of the scene | Extended |
| HDR output | The `hdr` mod | Kept as the last step |

S1 has a depth prepass with normals and occlusion, shadow maps, glow, depth of field and the same tone map program
(`docs/areas/look.md` "Passes"). It has no HBAO, no cluster grid and no motion vectors.

Direct light in S2 uses the exe's cheap lobe, `exp2(p·(R·L) - p)`, for all lights (`mesh_light.glsl:159-167`). The GGX
function of the same file applies only to baked light and has no base reflectance (`mesh_light.glsl:134-150`). The look
replaces both in its own lighting body. The formulas are ready in `pbr/shaders/programs/Pbr/bodies/lit_body.glsl:73-97`.

### Parts in prismarine

`prismarine_pbr` is a forward renderer with its own frame plan. Its area page, `docs/areas/pbr.md` in prismarine,
describes the passes.

| Effect | Files | Work for mcsm |
|---|---|---|
| Froxel fog with light shafts | `volume_inject.comp`, `volume_integrate.comp`, `volume_apply.frag` | It reads one shadow map and 16 lights. It must read our cascades and the light grid. |
| Reflections | `ssr.frag`, `ssr_blur.frag` | It needs normals, roughness, depth and the light of the last frame at half size. |
| Sky light | `sky_env.comp`, `sky_specular.comp` | It computes a physical sky. Our scenes have painted sky domes. A filtered capture of the dome fits better (inferred). |
| Auto exposure, bloom, tone maps | `exposure_*.comp`, `bloom_*.frag`, `tonemap_body.glsl` | Small. Exposure must respect the scene's own exposure. |

### GPU features

- **Compute and 3D images** exist. `volume_inject.comp:20` writes an `rgba16f` 3D image and ran on Metal and on the
  RTX. No engine patch is needed for the fog.
- **History across frames** exists. The runner keeps a target while its size and format hold (`prismarine_render`,
  `runner_targets.dart:16-31`). A camera cut must reset the history. S2's G-buffer has motion vectors for moving
  objects.
- **Several colour targets** per pass exist (`effects/mesh/mesh_clustered.frag:265-269`).
- **GPU time per part** exists. `MCSM_GPU_PARTS` records it in the profile (`gpu_parts.dart:3-12` in the player).

## The mod boundary

The `hdr` mod is the only mod that changes the look today. It registers one `FrameOutput` and one settings page
(`mods/hdr/packages/mcsm_hdr_mod/lib/mcsm_hdr_mod.dart:20-25`). A `FrameOutput` covers only the copy to the window. It
can also set render preferences (`packages/mcsm_look_scene/lib/src/render/frame_output.dart:13-65`). The shader of the
mod is in our package, not in the mod.

- **A compiled-in mod** is possible after new hooks. The pass sets are created directly in the player
  (`apps/mcsm_player/lib/src/app/session/frame_plan_maker.dart:19`). The shader folders are a constant list
  (`packages/mcsm_look_scene/lib/src/render/frame_programs.dart:89`).
- **A mod that a player adds** is not possible. Such mods have Lua, screens and textures. The specs leave shaders to
  this look (`2026-12-21-player-mods-design.md:249`, `2026-12-22-player-scripts-design.md:192`).

API additions, each with its reason:

| Hook | Reason |
|---|---|
| `FrameLooks.register(look)` in the build isolate, chosen by a preference | The passes are built there. The `hdr` mod registers only in the UI isolate (`apps/mcsm_player/lib/src/mods.dart:13-22`). |
| Shader entries of a mod in the app's build, plus a list of outputs in `FramePrograms` | A mod needs its own GLSL. |
| A lighting body for the mesh effects, applied to the library forms in the cook | The effects and the per-episode forms must light a surface alike. |
| Pass points: after depth, before the main pass, before post, in place of the grade | Fog, reflections and grading each need one place in the frame. |
| Frame inputs by role: depth, normals, cascades, light grid, last frame | A pass of a mod must not depend on target strings of our builder. |
| Material values by texture, from a data file | The table is content. A player's mod can later ship its own. |
| Look values per scene, from a data file | Sun strength, fog density and grade differ per scene. |

Settings rows exist already (`packages/mcsm_ui/lib/src/settings/settings_extensions.dart:24-43`). The single
`FrameOutput` is enough, since the look works before the output. The data files, the pass points and a tool for shader
bundles can later form the runtime tier, after the compiled-in mod has proven them.

## Cost

The target is 120 fps at 3840 × 2160 on the RTX 4060 Ti with a GPU budget of 7.5 ms at the worst 1 % (`perf.md:8`).

| Window | GPU p50 / p99 (`perf.md`, "The stages on the RTX") | Free at p99 |
|---|---|---|
| Beacon Town | 4.18 / 4.54 ms | 3.0 ms |
| Fred Town | 2.44 / 3.90 ms | 3.6 ms |
| Courtyard, Ep102 | 4.23 / 5.46 ms | 2.0 ms |
| Escape, Ep102 | 5.25 / 10.9 ms | none, already over |

| Effect | Estimate at 3840 × 2160 | Basis |
|---|---|---|
| Froxel fog at medium | 0.3 to 1 ms | 0.25 ms on the RTX at 1920 × 1080 (`pbr.md`, "Costs"). The grid has a fixed size and only the last step grows with the pixels. More lights per froxel cost more. |
| Exposure, bloom and tone map | up to 0.6 ms, less what they replace | 0.15 ms with temporal anti-aliasing at 1920 × 1080, scaled by four. S1's glow and grade took about 1.1 ms in recorded runs of the courtyard. |
| Reflections | no estimate alone | Occlusion, reflections and probes together cost about 1 ms at 1920 × 1080. |
| GGX in S1's main pass | a share of 0.8 to 1 ms | The recorded main pass of the courtyard and the escape, `evidence/occtiles` and `evidence/macgpu`. |
| GGX in S2's main pass | not estimated | No recorded per-part times of S2 on the RTX were found. The measurement before step 1 gives them. |

Fog and bloom together fit Beacon Town and the courtyard by these numbers. The build and the record stages also have
limits. Each new pass adds record time and must stay retained where it can.

## Options

### A. A look after the frame

Grading, bloom, a depth-based fog and screen-space light shafts over the finished 3D frame. It needs three hooks and
works for both seasons at once. It gives no materials, no reflections and no shadows in the fog.

### B. A second lighting body in the forward pass (recommended)

The mesh effects get a second form with GGX, base reflectance, metalness, subsurface and the material table. All of the
collection, culling, skinning, shadow, blending and sorting work stays. The main pass writes roughness into a third
target for the reflections. Fog, reflections and exposure come from prismarine with our shadows and lights as inputs.

- Default frames stay equal byte for byte, since the faithful programs do not change. The D1
  check proves it for S1. S2 needs the comparison of plan digests that `route_plan --digests` makes.
- The library forms are cooked per episode (`tools/mcsm/lib/src/cook/library_cook.dart:13-27`). They need a second set.
  Until then those surfaces keep the faithful light: 2 % of the set materials, 3 % of the object materials and 11 % of
  the object triangles.
- S1 gets the same body in its own effect after a conversion to linear light.

### C. A renderer of its own on `prismarine_pbr`

The glTF scenes draw with the frame plan of `prismarine_pbr`. It has all effects working today.

- It has no skinning, 16 point lights and 8 shadowed ones, a sun with one map, no lightmaps, no particles and no light
  groups. A scene of S2 has 100 local lights at the median and up to 20 light groups.
- It would duplicate most of our builder and drop the rigs that light the characters.
- Deferred light over a full G-buffer has the same problem with S2's light groups, rigs and blended surfaces (inferred).

**Recommendation: option B.** It gives up a sun that moves through the day, a physical sky, exact Bedrock values and
full parity in S1. It costs a second set of programs and a second cook output. The cook grows and the download does not,
since each player cooks from their own copy (inferred).

No option removes these limits:

- A day and night cycle does not work. Sky domes, lightmaps and cutscene light are made for one time per scene.
- S1's baked maps cannot be split into sun and sky. A new sun there means light without the baked maps.
- Reflections show only the frame's own content. The rest comes from a filtered sky.

## Season One in full

The owner asked on 2026-12-22 for the full look in S1. It is possible when the look replaces the baked light and does
not add to it. The faithful look keeps the baked maps.

### Sources of the new light

- **Sun direction.** Many outdoor scenes have a shadow light with a direction. A test compared it with the brightness of
  the baked maps on walls that face the four sides, in 19 outdoor scenes. Both agree clearly in 11 scenes and partly in
  `adv_forestStage` and `adv_jungleFortress`. They disagree in `adv_wilderness`. Five scenes show no clear side:
  `adv_magnusCourtyard`, `adv_townFair`, `adv_townFairDestroyed`, `adv_theEnd` and `adv_arenaWalls`. The test found no
  baked map for `adv_sorenValley`.
- **Sun and sky strength.** The baked brightness of lit and unlit walls gives start values per scene (inferred).
- **Lamps.** The treehouse scene has point lights at its torches and its redstone lamp. Other scenes were not checked.
- **Bounce light.** The irradiance probes of `prismarine_pbr` replace the rest of the baked light. They trace a voxel
  copy of the scene with about two million cells and at most 8,192 probes.

### Work

| Part | Work |
|---|---|
| Surface body | A form of the S1 effect in linear light, without the baked map, with the sun, the point lights and the probes |
| Shadows | Cascades for the sun that remove its light. Today's shadow lights darken towards a colour. |
| Probes | The voxel copy from our scenes, our lights and cascades as inputs, moving objects, large sets |
| Scene values | Sun, sky and exposure for the 119 `adv_*` scene files. A tool writes the start values and a person checks each. |
| Characters | Their rigs stay and get the strength and shadow of the new sun |

### Risks

- The probes were measured only in small scenes of prismarine. The cells grow with the set, and rooms inside a large set
  may get too few of them.
- The escape in Ep102 is over the GPU budget before any of this work.
- The mood of a scene changes, since the light of the artists goes.

A trial in `adv_forestTreehouse` with a sun, cascades and probes comes before the work on all scenes. It gives frame
times and a comparison for the owner.

## Steps

Before step 1, a measurement records S2's GPU parts in Beacon Town. Each step is a
landing with an on and off comparison of the scene and both checks with the look off.

| Step | Work | Visible change |
|---|---|---|
| 1 | The mod `vibrant`, its settings page, the look hook in the build isolate, mod shaders, grade, tone map and bloom | Beacon Town with a new grade and glowing lamps |
| 2 | The material table and the GGX body for the standard surfaces | Iron, gold and quartz get highlights |
| 3 | Sun strength per scene, lightmap as ambient light, shadow style | Stronger sun and clearer shadows |
| 4 | Froxel fog with cascades and the light grid | Light shafts between the houses |
| 5 | Water: waves in the normals, Fresnel, reflections | The town's water reflects the houses |
| 6 | Subsurface for leaves, sky reflections, lights at glowing blocks without one | Lit leaves and reflections on metal |
| 7 | Library forms, characters, particles and the presets | All of S2's surfaces match |
| 8 | S1: the trial in the treehouse, then the surface body, shadows, probes and the values of all scenes | The treehouse forest with a real sun and bounce light |
| 9 | The hooks and data files documented for players' mods | A sample pack changes one block's material |

- **First scene of S2: Beacon Town** (`adv_beaconTown`). It has a real sun with four cascades, lamps, water, leaves and
  metal. It is the best measured scene. Its atlases show the weak side of the table early. Its water area is small. Step
  5 needs a second scene with more water, for example `adv_seaTempleOcean`. Its water was not checked in a frame.
- **First scene of S1: the treehouse** (`adv_forestTreehouse`). It is the scene of the D1 reference. Leaves are about
  half of its set triangles. It has a shadow light, no cascades and no lava or lamps in the season's set meshes.

## Decisions for the owner

These are open. Each default holds until the owner decides.

1. **Shadow style.** Soft shadows, or blocky ones on a grid of 16 texels per block. Default: soft, with blocky as a
   setting. The blocky style is part of the Bedrock documentation and looks more like Minecraft.
2. **Distance from the original mood.** Default: the scene keeps its sun direction, exposure and character lights. The
   look changes materials, fog, reflections, bloom and grade.
3. **S1.** Default: the full look after S2, with the trial in the treehouse first.
4. **Frame rate.** Default: the look keeps the 7.5 ms budget at a preset for performance. A preset for quality may drop
   below 120 fps. The render scale stays the player's choice.
5. **Material sources.** Default: a table by texture name first. Painted masks for the house atlases follow as our own
   art, only where Beacon Town shows the need.

## Not verified

- The brightness that the GGX body gives. S2's light values are not physical units (inferred).
- The cost of the look at 3840 × 2160. All estimates scale numbers of other scenes.
- The use of `rgba16f` 3D images on other Vulkan drivers than the RTX's. The player needs a check at the start.
- Automatic matching of the house atlases' tiles.
