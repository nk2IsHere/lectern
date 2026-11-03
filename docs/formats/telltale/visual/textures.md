# Textures: T3Texture (S1, S2)

This file covers the `.d3dtx` texture class of both seasons, its surface formats, types, sampler state and lightmaps.
Which mesh slot uses which texture type is in [meshes](meshes.md) "Texture slots".

## T3Texture, S1 (version 687e7952, mVersion 5) [LOCAL 250 sampled files] [SRC TelltaleToolLib T3Texture.h]

Fields, in order:
- i32 version.
- [b]u32 sampler state: bits 0–3 wrap U, 4–7 wrap V (0 clamp, 1 wrap, 2 border), bit 8 filtered, 13 gamma, 14–21 mip bias.
- [b]i32 platform (2 = PC); [b]String name; [b]String import name.
- f32 import scale, f32 import specular power; bool tool props.
- u32 mips, width, height.
- i32 surface format, layout, gamma (1 = sRGB, 0 = linear), resource usage, type, normal-map format.
- f32 specular gloss exponent, HDR lightmap scale, toon gradient cutoff.
- i32 alpha mode, colour mode; Vector2 UV offset, UV scale.
- [b] empty toon regions.
- Stream header, not blocked: `i32 nRegions; i32 nAux (0); i32 totalSize; nRegions × {i32 face; i32 mip; i32 mipCount; i32 dataSize; i32 pitch}`.
- The async section holds the region payloads in header order.
- Mips are stored smallest first.
- There is no PC swizzle; data is linear and row-major.

## T3Texture, S2 (version a730ab61, mVersion 9) [LOCAL 250 sampled files] [LOCAL research/2026-10-10/visual/tex_s2.py]

S2 differs from S1:
- Removed: import specular power, normal-map format.
- Added: u32 depth and u32 array size after height; i32 multisample after gamma; a [b]4-byte swizzle after type; [b]DCArray<Symbol> array frame names before the toon regions.
- Region headers gain a 6th field, the slice pitch.
- Every winning texture and every copy in the archives (12,228 copies) reads with this layout, decodes and writes back byte for byte. [LOCAL research/2026-11-03/s2a1 s2_sweep.dart, mcsm json --check]

### Regions and layers [LOCAL every S2 texture]

- A region is one plane: face index = cube face (0–5) or array slice, mip as in S1; mips are stored smallest first.
- A cube has 6 regions per mip, a 2D array one per slice and mip (the lightmap atlases: 3 slices, 1 mip each).
- A 3D volume has one region per mip holding all depth slices: dataSize = depth × slicePitch.
- Elsewhere the slice pitch equals the region's size.
- The swizzle is identity (0, 1, 2, 3) on 6,241 textures and (3, 2, 1, 0) on 43, among them the water normal maps (`env_waterNormal1`).
- The exe binds textures as stored and the material's compiled shader reads the channels in the swizzled order; see [s2/shaders](../../s2/shaders.md) "Texture swizzle". [EXE2] [LOCAL]
- `Gobo` and `Gobo_Window` are the only textures with array frame names (1 and 2).

### Enum values [EXE2 0x1400a3190]

- The surface-format enum description the exe builds at start-up gives: ARGB8 0, ARGB16 1, RGB565 2, ARGB1555 3, ARGB4 4, ARGB2101010 5, R16 6, RG16 7, RGBA16 8, RG8 9, RGBA8 10, A8 16, L8 17, AL8 18, L16 19, R16F 32, RG16F 33, RGBA16F 34, R32F 35, RG32F 36, RGBA32F 37, depth formats 48–54, DXT1 64, DXT3 65, DXT5 66, DXT5A 67, DXN 68, CTX1 69, BC6 70, BC7 71, then the mobile formats 80–128.
- It names no format 11, which `color_FFF` (4 × 4, bytes 00 0F 0F CC per texel) uses; the exe's DXGI table creates format 11 as R32_UINT ([s2/shaders](../../s2/shaders.md) "Surface formats to DXGI"). [EXE2 0x14017dd80]
- Layouts: 2D 0, Cube 1, 3D 2, 2DArray 3, CubeArray 4; colour modes: Full 0, Black 1, Grayscale 2, GrayscaleAlpha 3; alpha modes: none 0, test 1, blend 2.

### Decoding [LOCAL research/2026-11-03/s2a1 tex_reference_check.py]

- Every format S2 uses decodes texel-exact against a reference: ffmpeg's DDS decoder for RGBA8, ARGB8 and L8; a decoder written from the D3D block-compression spec for DXT1 and DXT5 (endpoints widened by bit replication, interpolants rounded to nearest); IEEE half for RGBA16F; D3D's channel rules for A8 (0, 0, 0, a) and RG8 (r, g, 0, 1).
- ffmpeg's own DXT decode differs from the spec decode by at most 2 levels, from its endpoint widening.

### Lightmap atlases [LOCAL adv_orderHallTreasureRoom201]

- Slice 0 holds the lightmap's colour as RGBM (`(rgb · a · 6)²`): RGB zero where no baked light arrives (70–80 % of texels) and a small alpha (1–63).
- Slice 1 holds its direction as normalised L1 spherical harmonics and slice 2's alpha the key light's baked visibility; both cover every chart (neutral grey (126, 127, 126) where empty); the decode is in [s2/lighting](../../s2/lighting.md) "Lightmaps". [EXE2] [LOCAL]
- A mesh's lightmap UV (texture coordinate set 5) maps into its scene's atlas page as uv × `mTextureScale` + `mTextureOffset` of its `MeshSceneLightmapData` entry, with no flip: the chandelier's charts land on its chart blocks in atlas 00, and the interior's lighting is continuous across its UV seams.
- That holds for the scene's own episode copy of the mesh: Ep201's `adv_orderHallTreasureRoom201_meshesAInterior.d3dmesh` (1,386,631 bytes) is a different mesh from the winning Ep202–205 copy (598,043 bytes), whose UVs don't fit Ep201's atlas.

### Every S2 texture header [LOCAL research/2026-11-02/s2survey/tex_survey.dart]

All 6,284 S2 texture files (the archive winners) were read with the layout above.
- Every file is mVersion 9, platform 2.
- Surface formats:
  - 0x42 DXT5: 3,021;
  - 0x0A RGBA8: 2,228, mostly tiny colour placeholders, 34 MB in all;
  - 0x40 DXT1: 993;
  - 0x10 A8: 24, UI masks;
  - 0x00 ARGB8: 14, 16×16 blocks and normal-gloss tiles;
  - one file each: 0x09 RG8 (`smaa_area_lookup`), 0x0B R32 (`color_FFF`), 0x11 L8 (`smaa_search_lookup`) and 0x22 RGBA16F (`tetrahedral_lookup`, a cube).
  - No BC4, BC5, BC6H or BC7.
- Layouts (the i32 after the surface format):
  - 0 = 2D: 4,284;
  - 1 = cube: 11, the type-35 `adv_<scene>_module_lightprobe` textures (DXT1, 128² or 256²) and `tetrahedral_lookup`;
  - 2 = 3D volume: 3, type 36 `adv_<scene>_sv_{mq,lq}` (RGBA8, e.g. 100×32×56);
  - 3 = 2D array: 1,986, the 1,984 type-37 lightmap atlases of 3 slices, and `Gobo_Window` (2 slices).
- Types: 15 standard 3,938 · 37 lightmap atlas 1,984 · 39 flat lightmap atlas 301 · 22 normal-gloss 29 · 3 normal map 14 · 35 cube probe 10 · 23 lookup 4 · 36 volume 3 · 8 detail 1.
- The lightmap atlases are 13.7 of the 14.3 GB of uncompressed texture data.
- 7 textures are 4096² (scene atlases and the wrist-rocket screen).

## Surface formats (S1) [LOCAL all 6,185 S1 textures]

- 0x00 ARGB8, stored B, G, R, A.
- 0x0A RGBA8, stored R, G, B, A.
- 0x10 A8, alpha only, in 5 UI and alpha-tile masks.
  D3D9 samples D3DFMT_A8 as (0, 0, 0, a), so an A8 texture is black with alpha.
  `ui_dialog_mouse` (the PC choice buttons) and `tile_trackMinecartBlack` are A8.
  `ui_dialog_mouse` is half-alpha black, which shows as dark grey in the game.
- 0x11 L8, luminance, in 1 file; grey and opaque.
- 0x40 DXT1 (BC1).
- 0x42 DXT5 (BC3).

## Row pitch [LOCAL]

- An uncompressed region's `pitch` can exceed width × bytes per pixel, so `dataSize = pitch × height` and each row carries padding.
- `smaa_search_lookup` (L8, 66 × 33) has 68-byte rows.

## Texture types [LOCAL]

- 3 normal map, 8 detail, 10 HDR lightmap, 12 environment, 15 standard, 17 scaled HDR lightmap, 18 emissive, 22 normal-gloss, 37 lightmap atlas, 39 flat lightmap atlas.

## Sampling [LOCAL]

- Characters and blocks use sampler state 0x11 (wrap, point), so they are nearest-filtered.
- Lightmaps use 0x100 (clamp, filtered).

## Address modes [EXE 0x67def0, 0xdd3aa8] [LOCAL]

- The sampler apply 0x67def0 sets D3DSAMP_ADDRESSU and D3DSAMP_ADDRESSV (SetSamplerState, device vtable +0x114) from the sampler state's wrap fields through the table 0xdd3aa8 (0 → D3DTADDRESS_CLAMP).
- A texture whose sampler state says clamp therefore clamps at its edges whatever its UVs or its animated Move and Scale keys do.
- In the Ep101 slice, 845 of 1,996 textures clamp. [LOCAL Ep101 slice]
- `ui_peek_arrow` clamps, so its idle's Move U ≈ 0.35 shows no second chevron past the quad's far edge.

## Lightmaps [LOCAL]

- S1 lightmaps are per mesh: `<mesh>_000.d3dtx` (DXT1, type 17, HDR scale such as 1.6), used through mesh texture slot 1 and UV slot 9.
- How the exe applies the HDR scale is not confirmed. [INF]
- S2 lightmaps are per scene: `adv_<scene>_lm_atlasNN_{hq,mq,lq}.d3dtx`, DXT5 2D arrays of 3 slices, type 37 or 39, linear.
- S2 meshes do not reference them; the scene's `MeshSceneLightmapData` gives each mesh, per light quality, an atlas page and a scale and offset ("Lightmap atlases" above). [LOCAL]

## Episodes sample their own texture copies [LOCAL]

- The PC exe samples the copy of a texture in the sets its episode enables, not a later episode's copy. [ORACLE ep102 magnusInterior duel]
- 551 of the Ep102 slice's textures have a later-episode copy 4–8× larger (an uncompressed re-export).
- `skM1_announcer.d3dtx` in Ep102 (Minecraft102/103 archives) is DXT1 (8,461 bytes, one mip); the Minecraft104 copy is ARGB8 (65,805 bytes, BGRA in the file) and differs from the DXT1 decode in 2,166 texels.
- The announcer's lenses (`skM1_announcer_glasses` set 0: alpha mode 1 with eFlagVertexAlpha, eight vertices of colour (0, 0, 0, 0.875) with no VertexColor flag, so only the alpha is used) map to texels (80–81, 76) and (84–85, 76); set 1, the frame, maps to (79–87, 75–78).
- In the DXT1 copy the lens texels are (101, 83, 82) and (85, 87, 101), exactly palette entry 3 of their 4×4 blocks (block (20, 19): c0 (255, 251, 247), c1 (24, 0, 0), c3 = (2·c1 + c0)/3; block (21, 19): c0 white, c1 (0, 4, 24)), so the lenses are grey.
- In the ARGB8 copy the lenses are red (178, 45, 10) / (139, 30, 1) and blue (0, 70, 158) / (3, 94, 208) over a brown bridge (183, 145, 108), as the texture's own reference portrait (112–117, 89) has them. [FOOTAGE Xbox ep102 announcer]
- The PC exe in Ep102 draws the grey lenses; see [Q-ep102-announcer-glasses-texture](../../../quirks/Q-ep102-announcer-glasses-texture.md). [ORACLE ep102 magnusInterior duel]

## Open

- The texture flag bits. [INF]
