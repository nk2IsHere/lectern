# Block-break crack alpha: S1 blends in display space

**Short answer:** the exe draws the crack exactly as our port does: plain SrcAlpha / InvSrcAlpha blending, the same shader maths, the texture alpha used as-is and the same Move V. The difference is where the blend happens.
- **Exe:** with "Gamma Correct" = false it blends in display (gamma) space, into an RGBA16F back buffer holding gamma values.
- **Ours:** every Tt material outputs `TtSrgbToLinear(col)` into flutter_scene's linear RGBA16F buffer. The blend runs on linear values, and the resolve sRGB-encodes the result afterwards.
- **Effect:** blending a dark overlay in linear light comes out about half as strong. Our crack has an effective alpha of about 0.48 where the exe has 0.70 on the crack lines, and about 0.11 where it has 0.20 on the shadow texels.

Nothing in the flags, blend mode, shader variant or texture accounts for the faintness. I didn't edit repo code. Scratch files are in `/Volumes/external/mcsm-data/research/2026-10-13/crack/`.

### 1. mFlags 0x1C0
The flag names come from the TriangleSet `mFlags` enum registration [EXE 0x4cab50–0x4cad00]. The class registers `mFlags` at offset 0, and the values go in each record's +4 field.

| Bit | Name | Notes |
|---|---|---|
| 0x40 | eFlagDetailBumpAsNormalMap | |
| 0x80 | eFlagReceiveShadows | |
| 0x100 | eFlagCastShadows | Gates the set's submission to shadow-caster list 0xa, together with an agent byte at +0x40a and an effect-slot bit [EXE 0x6a3d18] |

The rest of the enum, for the formats doc:

| Value | Name | Value | Name |
|---|---|---|---|
| 0x1 | Selected | 0x10000 | TriangleStrips |
| 0x2 | ToonRendering | 0x20000 | VertexColor |
| 0x4 | ToonEnvLighting | 0x40000 | DistanceFieldLightmap |
| 0x8 | VertexAnimation | 0x80000 | ShadowInvertDetailmap |
| 0x10 | DoubleSided | 0x100000 | NewToonOutline |
| 0x20 | BumpAsNormalMap | 0x200000 | HasToonOutline |
| 0x200 | SelfIlluminated | 0x400000 | ViewDependentDetailMap |
| 0x400 | VertexAlpha | 0x800000 | SharpDetailMap |
| 0x2000 | Override3DAlpha | 0x1000000 | SingleMatrixSkinning |
| 0x4000 | UVScreenSpaceZoom | 0x2000000 | SpecularGloss |
| | | 0x4000000 | VertexColorSubtract |
| | | 0x10000000 | SoftDepthTest |

0x1C0 sits on most S1 materials (for example 0x13001c0 and 0x3001c0). None of these three bits affects blending, the variant or alpha. I didn't trace where 0x40 and 0x80 are consumed.

### 2. Draw state for mAlphaMode 1
- **Mode resolution** [EXE 0x6a1fa0–0x6a1ff7, 0x4f6360]:
  - The mode is the instance override (+0x68) if it is ≥ 0, else set +0x13c (mAlphaMode).
  - 0x4f6360(mode, forceAlpha, 0) leaves 1 as 1. Only −1/0 with forced alpha become 1, and 5 becomes 8.
  - Forced alpha means eFlagSoftDepthTest, or "Render Constant Alpha" in [0, 1).
- **Demotion rule** [EXE 0x6a20e2–0x6a2107]: modes 1–3 drop to opaque (0) when all of these hold:
  - alpha isn't forced;
  - the set lacks eFlagVertexAlpha (0x400);
  - the diffuse texture's T3Texture `mAlphaMode` (+0xbc, read by 0x669400) is 0 (eTxNoAlpha).

  The crack texture's mAlphaMode is −1 (eTxAlphaUnkown, the exe's spelling), so the crack stays blended.
- **Blend states** (0x4f67a0, jump table 0x4f6eec): render-state field 9 is the enable, 10 the op, 11 the source factor, 12 the destination factor. The device apply [EXE 0x98793f–0x9879dc] maps them to D3D9 through tables 0xc62fb8 (blend op) and 0xc62fcc (blend factor):

  | Mode | Source | Destination |
  |---|---|---|
  | 1 | SRCALPHA | INVSRCALPHA |
  | 5 / 8 | SRCALPHA | ONE |
  | 6 | DESTCOLOR | ZERO |
  | 7 | ZERO | INVSRCCOLOR |

  Mode 1's op is ADD, and it matches our premultiplied (ONE, 1−a) blend.
- **Depth and culling:**
  - Translucent means mode ∉ {0, 3}, or "Force As Alpha" (+0x346) [EXE 0x6a2005].
  - Z-test is on with "Render Depth Test Function" − 1 = LESSEQUAL [0xc62f98].
  - Z-write is "Render Depth Write Alpha", default false [EXE 0x6a1d4d–0x6a1d6a, 0x6a35b7].
  - Cull is back, because 0x10 is not set.
  - The draw goes to depth-sorted list category 2 [0x6a40f8].
- **Shader:** effect 0 (Mesh) with VAR_ALPHA, for example program 112 (vs 55 / ps 82; dump in `crack/p112.txt`):
  ```
  oC0.w   = tex.a × (sVertexAlpha × COLOR0.w)
  oC0.rgb = max(lerp(tex.rgb × sMaterialDiffuseColor.rgb × lit, Fog, f) × sExposure, 0)
  ```
  - `lit` is computed per vertex: SH + 4 lights + ambient. The material diffuse colour includes Render Diffuse Color; its alpha is unused.
  - This is identical to our `tt_mesh_blend`.
  - That mode 1 selects VAR_ALPHA is INFERRED: 0x4f6f90 sets template bit 0x400 for modes 1, 2 and 8–10.

### 3. Texture
- Ep101 `fx_mcBlockBreak.d3dtx` is DXT5, 16×256 with 3 mips, and has mAlphaMode −1.
  - My own BC3 decode: crack texels have rgb ≈ 0.79 grey, alpha 179 (0.70) on the lines and 50 (0.20) on the shadow texels; cells 10–15 are empty. This matches our PNG.
  - The Ep106 copy is different (ARGB8, 5 mips); the slice correctly uses the 101 copy.
- The texture's alpha mode only feeds the demotion rule above. The alpha itself is used as-is.

### 4. Move U/V
- The texture-matrix builder 0x67c620 adds Move U and Move V with a positive sign to the translation, after scale, rotation and shear [EXE 0x67c94d–0x67c966].
- Its input struct is copied from instance +0x6c (Move U), +0x70 (Move V), +0x74/+0x78 (Scale U/V) [0x6a2e1b–0x6a2e47].
- So our `uv·scale + move` is right.

### Why ours is faint (gamma-space blend vs ours, lit = 1)
| Block (gamma) | Texel alpha | Exe result | Ours | Darkening exe / ours |
|---|---|---|---|---|
| 0.5 | 0.70 | 0.196 | 0.289 | 61% / 42% |
| 0.5 | 0.20 | 0.413 | 0.452 | 17% / 10% |

This affects every blended Tt draw: particles (alpha and additive), text, glass and outline blends.

### Proposed change
Store gamma-space values in the scene buffer, as the exe's RT1 does, and decode once before the resolve.
1. **All 8 materials** in `packages/mcsm_look_scene/assets/materials/`:
   - The files are `tt_mesh`, `tt_mesh_blend`, `tt_outline`, `tt_outline_2s`, `tt_outline_blend`, `tt_particle`, `tt_particle_add` and `tt_text`.
   - Replace `TtSrgbToLinear(x)` in each output with `max(x, vec3(0.0))`. The exe's pixel shaders write `max(·, 0)` into RGBA16F with no upper clamp.
   - Fix the "encoded so the resolve's sRGB encode gives back" comments to match.
2. **New decode pass** in `mcsm_look_scene`, for example `shaders/tt_display_decode.frag`:
   - Add it as a flutter_scene `PostEffect(insertion: PostInsertion.beforeTonemap)`, or as a `CustomRenderPass` at `RenderStage.afterScene`/`beforeToneMapping`.
   - Fragment: `c = texture(input_color, v_uv); a = c.a; rgb = c.rgb / max(a, 1e-6); frag_color = vec4(SRGBToLinear(clamp(rgb, 0, 1)) * a, a);`
   - The clamp stands in for the exe's final saturate.
   - Install it wherever the scene is set up, next to `toneMapping = linear` (`apps/mcsm_player/lib/src/app/session.dart:191`, and the integration tests' scene setup).
   - TtGlow (afterToneMapping) is unaffected.
3. **Docs:** update the `look_binding.dart` doc comment and `docs/formats/visual.md`. That means the blend-mode table, the demotion rule, the TriangleSet flag names, texture mAlphaMode +0xbc, and Move U/V order and sign.

Opaque output stays byte-identical, because the gamma → linear → sRGB round trip is exact within fp16. Blending, and any MSAA averaging, then happen in display space as on D3D9.

I found no local fix inside `tt_mesh_blend` alone that is exact under linear blending, so I don't recommend one.

### Test idea
Add a GPU pixel test in `apps/mcsm_player/integration_test/look_pixels_test.dart`:
- **Crack case:** an opaque TtMesh quad at gamma 0.5, then a TtMeshBlend quad in front with col = 0.065 and alpha 0.7. Expect byte(0.7·0.065 + 0.3·0.5) = byte(0.1955) = 50; today it reads about 74.
- **Additive case:** TtParticleAdd 0.3 over 0.3 should give 153; today it gives about 107.
- **Regression:** keep the existing opaque byte tests.
- **Visual check:** an F12/capture of `punchThatTree_2` at t = 3.75 should show crack lines at about 30–40% of the block brightness.

### Side notes
- **Mode 2** in the exe is blend plus alpha test, drawn translucent [0x4f6864, 0x6a2005]. `mcsm_look/materials.dart:70-71` treats it as alpha test only. I haven't checked whether any S1 material uses mode 2.
- **Missing demotion rule:** the port doesn't implement the "modes 1–3 become opaque when the texture has eTxNoAlpha and the set lacks VertexAlpha" rule.

### Still INFERRED or untraced
- That mode 1 maps to the VAR_ALPHA program bit (0x400).
- Where flag bits 0x40 and 0x80 are consumed.
- The agent byte at +0x40a.
- That the main draw's COLOR0.w is 1 on meshes without vertex colour. This follows from the default-stream behaviour proven for COLOR1, and the crack would be invisible otherwise.

