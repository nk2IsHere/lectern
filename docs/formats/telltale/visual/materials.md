# Materials, texture keys and alpha

How S1's exe draws a mesh's triangle sets beyond their shading: the per-texture-instance keys that chores and Lua animate, detail maps, render-to-texture, alpha modes and blend states, the alpha draw order and the render states that move a draw between the opaque and alpha paths.
Lighting, shadows and post effects are in [shading](shading.md), [shadows](shadows.md) and [post](post.md).

## Per-texture animated keys [EXE 0x697a60, 0x6a5920]

### UV transform keys

- Every texture instance registers `<texture stem> - Alpha` (default 1), `- Move U` / `- Move V` (0), `- Scale U` / `- Scale V` (1), `- Scale Origin U/V`, `- Shear U/V` and `- Shear Origin U/V` (0) as agent properties. [EXE 0x697b0c–0x697da1]
- The callbacks store, in order: Move U/V at instance +0x6c/+0x70 (0x69e4e0, 0x69e510), Scale U/V at +0x74/+0x78, Scale Origin U/V at +0x7c/+0x80 (0x69e5a0, 0x69e5d0; default 0, 0x697c4b), Shear U/V at +0x84/+0x88, Shear Origin U/V at +0x8c/+0x90, Rotate at +0x94 (0x69e790) and Rotate Origin U/V at +0x98/+0x9c. [EXE 0x69e4e0, 0x69e510, 0x69e5a0, 0x69e5d0, 0x697c4b, 0x69e790]
  The registration runs over 0x6a5a4e–0x6a60ae and the key strings lie at 0xc4b09c–0xc4b12c. [EXE 0x6a5a4e–0x6a60ae, 0xc4b09c–0xc4b12c]
  Move U/V's callbacks also mark the instance dirty 4 (0x6bc120). [EXE 0x6bc120]
- The draw builder copies the keys into a block, with Scale multiplied by the render object's +0x214/+0x218. [EXE 0x6a2deb–0x6a2e9c]
- The texture-matrix builder 0x67c620 multiplies, in D3D row-vector order, T(−scale origin) · Scale · T(scale origin) · Shear · T(−rotate origin) · R(Rotate) · T(rotate origin). [EXE 0x67c620]
  Shear is u += Shear U·(v − Shear Origin V), v += Shear V·(u − Shear Origin U).
  It then adds Move to the translation row, and after that the texture's own uvOffset/uvScale apply. [EXE 0x67c94d–0x67c966]
  Without shear or rotation this is uv' = (uv − o)·s + o + m.
- Rotate is in degrees: 0x67c620 takes Rotate × 0.01745329 (0xc33c6c) × 0.5 and builds the quaternion (0, 0, sin, cos). [EXE 0x67c620, 0xc33c6c]
  0xb50782 is sinf (x·k for tiny x) and 0xb5062b is cosf (1 − x²). [EXE 0xb50782, 0xb5062b]
  0x672060 turns the quaternion into the rows (cos θ, sin θ), (−sin θ, cos θ), so in row-vector order u' = u·cos − v·sin and v' = u·sin + v·cos. [EXE 0x672060]
  Rotate Origin U/V default to 0. [EXE 0x697d47–0x697e5e]
- Ep101 keys Rotate or Shear only in `adv_wilderness_burningTree_fireShear`, `adv_wilderness_wildernessBushReuben_chicken` and the account-linking menu's `ui_menu_connectActive_idle`. [LOCAL]
- `ui_peek_arrow.chore` scales V by 0.67–0.75 about the origin 0.5. [LOCAL]
- Whether lightmap or emissive slots move with the keys is untraced. [INF]
- The draw builder hands the diffuse instance's keys to the texture-matrix builder. [EXE 0x6a2e1b, 0x67c620]
- The registration's defaults (Scale 1, every other transform key 0) are written over 0x697b0c–0x697eac. [EXE 0x697b0c, 0x697eac]

### Flipbooks keyed by Move V

- `fx_blockBreak_breakGeneric.chore` steps `fx_mcBlockBreak - Move V` from 0 to 0.5625 by 0.0625 every 0.1 s. [LOCAL fx_blockBreak]
  `fx_blockBreak.d3dmesh`'s UVs span V ∈ [0, 0.0625], one cell of the 16×256 crack atlas (10 stages, 6 empty). [LOCAL fx_blockBreak]
- The Nether portal is the same kind of flipbook: `obj_portalNetherEffect.d3dtx` is a 16×512 strip of 32 frames. [LOCAL]
  `obj_PortalNetherEffect_idle.chore` and `obj_PortalNetherEffect1_idle.chore` step `obj_portalNetherEffect - Move V` (symbol 109c6233e4055e77) from 0 to 0.96875 by 1/32 every 1/16 s, a 2 s loop. [LOCAL]
  The scene agent has no idle of its own in `adv_theNetherTransition.scene`; it has one in `adv_magnusCourtyard.scene`. [LOCAL]
  On the Axel branch the idles play nested in `env_magnusVillage_cs_netherAxel_1` (block 0–14.09 s, cut at the chore's 11 s) and `env_theNetherTransition_cs_exitAxel_9` (0–4.8 s), not in `env_magnusCourtyard_cs_netherAxel_2`. [LOCAL]
- The Move V callback 0x69e510 writes the portal's instance every frame through netherAxel_1, writes 0 when that chore ends, writes nothing through netherAxel_2 (the portal stands still) and animates again through exitAxel_9. [EXE 0x69e510]
  [ORACLE ep102 Axel branch netherAxel_1, netherAxel_2, exitAxel_9]
- The portal draws opaque and point-sampled, not translucent; its mean colour in the exitAxel_9 shot is (130, 19, 226).
  [ORACLE ep102 env_theNetherTransition_cs_exitAxel_9]
- Scrolling water flows the way the data says, upward included: Ep104's maze water pillars scroll `fx_waterFlow - Move V` by their Walk Animation - Idle Face chore, `fx_waterFlow.chore` (0 → 1 over 60 s) or `fx_waterFlowReversed.chore` (1 → 0). [LOCAL]
  `obj_pillarLavaFarlandsMazeA` and `…C` have the same UV orientation (v rises with height), but A plays the normal chore and C (with C01) the reversed one, so C's flipbook flows upward. [LOCAL]
  In the exe C's Move V falls from 0.922 to 0.860 over 3.8 s and its pattern moves up about 15 px per 0.2 s at 1024×576.
  [ORACLE ep104 farlands maze top]

### Texture instance draw keys [EXE 0x697a60, 0x6a6100–0x6a63a0, 0x6a1ba0]

0x697a60 registers these for slot 0 (Alpha also for slot 4, Light Intensity Emissive for slot 11), their callbacks are set over 0x6a6100–0x6a63a0, and the mesh draw builder 0x6a1ba0 reads them.

| key | default | stored at | effect |
|---|---|---|---|
| `<stem> - Alpha Mode` (BlendMode) | −1 | +0x68 (0x69e7d0) | ≥ 0 replaces the set's mAlphaMode (0x6a1fa0) |
| `<stem> - Alpha` | 1 | +0xa0 (0x69e350) | multiplies sVertexAlpha: Constant Alpha × Multiply when set (else 1) × instance Alpha (0x6a2470–0x6a248a) |
| `<stem> - Alpha Ref` | −1 | +0xa4 (0x69e390) | ≥ 0 replaces the agent's Render Sorted Alpha Ref (0x6a1fb3) |
| `<stem> - Glow Intensity` | −1 | +0xa8 (0x69e3d0) | ≥ 0 replaces the set's mGlowIntensity (0x6a1fd0) |
| `<stem> - Light Intensity` | 1 | +0xbc (0x69e250) | multiplies all four channels of the diffuse constant (0x6a2211, 0x6a24d6–0x6a2558) and the specular intensity (0x6a2378–0x6a2392) |
| `<stem> - Light Intensity Diffuse` | 1 | +0xb0 (0x69e060) | multiplies all four channels of the diffuse constant, with Light Intensity (0x6a22b1, 0x6a237b) |
| `<stem> - Light Intensity Specular` | 1 | +0xb4 (0x69e1a0) | multiplies the agent's Render Specular Intensity (+0x3ac) in the specular intensity: Light Intensity × (Render Specular Intensity × it) × mfReflectivity (0x6a22ce–0x6a22d6, 0x6a2386–0x6a238a) |
| `<stem> - Light Color Specular` | white | +0xd8 (0x69e120) | multiplies the specular colour per channel (0x6a2261, 0x6a24e7–0x6a2590) |
| `<stem> - Light Intensity Emissive` (slot 11) | 1 | +0xb8 (0x69e1e0) | sMaterialEmissiveIntensity = 2 × it |

- The keys and their callbacks pair in 0x6a6100–0x6a65f7 (Light Intensity Diffuse → 0x69e060, Light Intensity Specular → 0x69e1a0, Light Color Diffuse → 0x69e0a0, Light Color Specular → 0x69e120); Light Color Diffuse and Light Color Specular default to the same colour (0xd893e4). [EXE 0x6a6100–0x6a65f7, 0x6980d1–0x698116]
- Town Fair Hall's Lydia keys `skM1_lydia - Light Intensity` 0.8 and `- Light Intensity Diffuse` 0.9 in the scene: her draws' diffuse constant is 0.72 in all four channels (pixel c56 of her per-pixel-lit program). [ORACLE ep101 adv_townFairHall cs_kickedOut_1 14.8 s, apitrace]
  Chores key Light Intensity Diffuse on the creeper's white flash, the Order medallions' glows, the command block's lights and the wither cube; scenes on dimmed tiles and props (Ep104 Soren Valley and the maze, Ep106's mansion, Ep107's construct). [LOCAL]
- In that frame the characters' per-pixel-lit program reads c0–c5, c16–c17, c20, c25–c27, c36, c54, c56, c57, c63, c64 and c66; its c60, (2.033, −1.033, 0.871, 1), is a register another program left and no input of it. [ORACLE ep101 adv_townFairHall cs_kickedOut_1 14.8 s, apitrace]
- Ep101 uses them on the light volumes, the potion, the command block, the beacon beam, the stained-glass lights, the clouds' Alpha and the UI. [LOCAL]
  `obj_spotlightCone` keys color_FFFFFF Alpha Mode 8, Alpha 0.3 and Glow 1. [LOCAL]
  The tractor-beam cones key Glow 1 with Render Constant Alpha 0.1, so 0x4f6360 turns mode 0 into 1. [EXE 0x4f6360] [LOCAL]
  `obj_bottleIvorAGlow - Glow Intensity` runs 0.2–0.6 from the potion's glow idle chore. [LOCAL]
  The command block keys `obj_blockCommandALightsBeams - Alpha Mode` 8 and its Glow from its twinkle chore. [LOCAL]
- The draw's mode is evaluated every draw, so chores and keys move a set between the opaque and alpha paths; see "Alpha mode" below for 0x4f6360. [EXE 0x6a1fa0–0x6a2107]
- The registration writes the instance keys' defaults (Alpha Mode −1, Alpha 1, Alpha Ref −1, Glow Intensity −1). [EXE 0x697f27, 0x697f5d, 0x697fa1, 0x697fe5]
- sMaterialEmissiveIntensity is twice the emissive (slot 11) texture instance's `Light Intensity Emissive` (default 1; callback 0x69e1e0 stores +0xb8). [EXE 0x668b35, 0x69e1e0]

### Visible, Texture and Light Color Diffuse keys

- `<diffuse stem> - Visible` (bool, default true) is registered per slot-0 texture instance. [EXE 0x697a60, 0x698121–0x698151]
  Its callback sets the instance's hidden byte +0x24. [EXE 0x6a6549, 0x6ad110]
  The mesh pass skips a triangle set whose diffuse instance is hidden. [EXE 0x6a1ed4–0x6a1f10]
  The shadow, glow and outline handling of a hidden set is untraced. [INF]
- The QTE prompt meshes (`ui_action_promptKeyboard*`) are layered this way: FillX, ProgressX, Text, Arrow and pointer are one disc. [LOCAL]
  The `ui_action_promptFacebutton*` props pre-hide the Progress and pointer layers, and the show chores key the rest. [LOCAL]
- `<stem> - Texture` (Handle<T3Texture>, default the instance's own) is registered per texture instance, every slot but 1. [EXE 0x697aa7–0x697ada]
  Its callback 0x6a4790 loads the handle and 0x6a0870 swaps it in when it differs from +0xf4. [EXE 0x6a4790, 0x6a0870, 0x6a5945]
  Ep101 has 61 chore keys of it. [LOCAL]
  `ui_action_arrowCurvedSucceed` sets `ui_action_arrow - Texture` to `ui_action_arrowSuccess` (the yellow fill), then back. [LOCAL]
  Other users are the water and lava flipbooks (`fx_waterStill_idleFrames`, `fx_lavaFlow*`), the creeper's white flash, the hearts' lose and regain chores and menu button states. [LOCAL]
  The key and the Shader* overrides both write through 0x6a4790, so the last writer wins. [INF]
- `<stem> - Light Color Diffuse` (Color, rgb only, default white) is registered per texture instance. [EXE 0x6980b1–0x6980de]
  Its callback stores rgb at +0xc8. [EXE 0x69e0a0]
  The draw builder multiplies it into the diffuse constant with the set's mDiffuseColor and the agent's Render Diffuse Color. [EXE 0x6a21f9, 0x6a24a2–0x6a2558]
  `ui_heartContainer.prop` sets the heart outline black, and `ui_health_heartHitFlash` flashes it white. [LOCAL]

### T3Texture chore resources (kinds 0x10–0x1f) [EXE 0x95fe95–0x95fec0, 0x6a71a0, 0x6a73cc, 0x6a6e30, 0x6a7c00, 0x6af7c0, 0x6a8298–0x6a8441]

- A chore resource whose handle is a `.d3dtx` carries a control animation whose values are all named by that texture (`obj_screenBadlandsTown_default.d3dtx`); the value's kind is its `mFlags` top byte. [EXE 0x95fe95–0x95fec0]
- AddAnimation (0x95fae0) hands kinds 0x10–0x1f to the agent's render object when it has one (0x6a71a0), whatever the resource's flags. [EXE 0x95fae0, 0x6a71a0]
- 0x6a71a0 finds the texture instance whose own texture Symbol (+0x8) is the value's name (0x6a6e30), so after a swap the instance is still known by its original texture. [EXE 0x6a71a0, 0x6a6e30]
  It adds the value to one of fifteen per-instance mixers (+0xe8, 0x3c bytes, ctor 0x69c4f0), dispatched through the jump table 0x6a73cc. [EXE 0x69c4f0, 0x6a73cc]
- The slots by kind (mixer offset → instance field):

| kind | value | mixer | instance |
|---|---|---|---|
| 0x11 | Move U | +0x00 | +0x6c |
| 0x12 | Move V | +0x04 | +0x70 |
| 0x13 | Scale U | +0x08 | +0x74 |
| 0x14 | Scale V | +0x0c | +0x78 |
| 0x1e | Scale Origin U | +0x10 | +0x7c |
| 0x1f | Scale Origin V | +0x14 | +0x80 |
| 0x18 | Shear U | +0x18 | +0x84 |
| 0x19 | Shear V | +0x1c | +0x88 |
| 0x1a / 0x1b | Shear Origin U/V | +0x20 / +0x24 | +0x8c / +0x90 |
| 0x15 | Rotate | +0x28 | +0x94 |
| 0x1c / 0x1d | Rotate Origin U/V | +0x2c / +0x30 | +0x98 / +0x9c |
| 0x16 | the texture by name | +0x34 | swap |
| 0x17 | visibility | +0x38 | +0x24 |

- The render object's update 0x6a7c00, called from the AnimationManager pass (0x95f49c, 0x96066b), mixes each slot. [EXE 0x6a7c00, 0x95f49c, 0x96066b]
  A float slot becomes `cur + (mix − cur)·weight + additive` of the instance's field.
  The texture slot's String mix (0x6af7c0) counts only at weight ≥ 0.5 (0xc2c67c). [EXE 0x6af7c0, 0xc2c67c]
  A non-empty name different from the instance's current texture (+0xf4) is loaded by name and swapped in (0x536150, 0x6a0870), the same swap as `<stem> - Texture` and ShaderOverrideTexture. [EXE 0x536150, 0x6a0870]
  The visibility slot at weight ≥ 0.5 sets the hidden byte +0x24 to its negation. [EXE 0x6a8298–0x6a8441]
  Nothing restores them when the chore ends: a mix of weight 0 leaves the instance as it is.
  [ORACLE ep107 cs_pamaChip_6]
- S1 keys only kinds 0x16 and 0x17. [LOCAL every Ep101–108 slice]
  The users are Ep107/108 PAMA's 24 `obj_screenBadlandsTown_<mood>.chore` faces (style idles of PAMA; `- Rotate` 0/180 flips in `_transition`), `bg_badlandsTown_pamaIntro_warningFlashing` and the account-linking menu's pointer (0x17). [LOCAL]
  The replacement textures are named only by those strings. [LOCAL]
- AddAnimation's branch for the texture kinds is at 0x95fe9e. [EXE 0x95fe9e]
- Within that range, the texture slot's swap is 0x6a8298–0x6a8387 and the visibility slot's write is 0x6a83e7–0x6a8441. [EXE 0x6a8298–0x6a8387, 0x6a83e7–0x6a8441]

### Shader texture overrides

- `ShaderOverrideTexture` (0x7386d0), `ShaderOverrideAllTextures` (0x73a7c0), `ShaderRestoreAllTextures` (0x73a950) and `ShaderHideTexture` (0x7383c0) work on one agent's slot-0 texture instances. [EXE 0x7386d0, 0x73a7c0, 0x73a950, 0x7383c0]
  An override swaps the instance's texture through 0x6a4790 (also the `<stem> - Texture` key's callback); restore passes an empty handle. [EXE 0x6a4790]
  Hide sets +0x24 like `- Visible`.
- Instances are matched by their own texture stem; Button.lua always passes the mesh's original texture as `old`. [INF]
- Lua names some `.d3dtx` files only in script: Reticle.lua's actionTriggerRight_keyboard, Inventory.lua's hintInputMouse and the item icons. [LOCAL]
- `Render Texture Overrides` (Map<String, String>, default empty) is keyed by texture name: its setter first restores every texture instance (0x6a0870 with its own, +0x24 = 0), then for each entry finds the instances whose name Symbol is the key's and hides them (+0x24 = 1) when the value is empty, else loads the value by name and swaps it in through 0x6a0870, the same swap as `<stem> - Texture`. [EXE 0x6a79d0, 0x6a0870]

## Detail maps (DETAIL_TEXTURE) and the enchanted glint [EXE 0x6a1ba0, 0x67c620, 0x672060]

- Only the Ep105–108 shader packs carry DETAIL_TEXTURE programs; MCSM_pc_Shaders_mem and the Ep102–104 packs have none. [LOCAL Shaders105–108 t3fxpack]
  They are always on the Mesh effect, never with LGT_TEXTURE, skinning, ENV_TEXTURE or BUMP_TEXTURE (with or without EMISSIVE_TEXTURE, ALPHA_TEST, VAR_ALPHA, MESH_BRUSH). [LOCAL Shaders105–108 t3fxpack]
  The Shaders106 programs are ps 842, 526, 586, 841 and vs 525. [LOCAL Shaders106 t3fxpack]
- The meshes with a slot-4 detail texture are all in Ep105–108 and all have a detail UV (slot 10, glTF TEXCOORD_1). [LOCAL every Ep101–108 slice mesh]
  The enchanted items use `fx_enchantedWarp_detail` (a purple X gradient, 512², alpha 2): obj_swordDiamond, obj_swordGold(_obj), obj_swordGladiatorDiamond, obj_axeDiamondA, obj_bowA_default/halfPulled/pulled, obj_shieldSlabA, obj_shovelDiamondA. [LOCAL]
  The flint and steel (obj_flintEnchanted, obj_steelEnchanted, obj_flintSteelEnchanted(Crafting)) use `fx_enchantedWarpFlintAndSteel_detail`. [LOCAL]
  Ep108's `fx_haloPortal` (alpha mode 1) uses `fx_enchantedWarpWhite_detail`, and `obj_skydomeStarsTwinkle` (mode 5) uses its own texture as the detail. [LOCAL]

### Shaders

- Pixel shader (ps 842): `d = tex(sDiffuseMap, uv0); t = tex(sDetailMap, uvD); rgb = lerp(d.rgb, t.rgb, t.a · sDetailAlpha)`, then `× sMaterialDiffuseColor` and the usual lighting, emissive (`× that albedo`), shadow, fog, FX Color and exposure. [LOCAL Shaders106 t3fxpack]
  The output alpha stays `d.a × vertex alpha` (ps 586). [LOCAL Shaders106 t3fxpack]
  sDetailAlpha is BufferMaterial offset 32 (c35.x). [LOCAL Shaders106 t3fxpack]
- Vertex shader (vs 525): `uvD = (u·c42.x + v·c42.z, u·c42.y + v·c42.w) + c41.zw` from the detail UV (texcoord3). [LOCAL Shaders106 t3fxpack]
  sTextureMatrix2 is the detail texture's 2×2 and c41.zw its translation; c40 and c41.xy are the diffuse's.

### Draw builder

- sDetailAlpha is the slot-4 texture instance's `<stem> - Alpha` (+0xa0, default 1), read from render object +0x23c's instance through the set's slot-4 index. [EXE 0x6a27a8]
- The detail matrix comes from the same 0x67c620 as the diffuse's, fed from the slot-4 instance's Move/Scale/Shear/Rotate keys (+0x6c..+0x9c). [EXE 0x67c620, 0x6a2deb–0x6a2e9c]
  Scale is multiplied by the set's detail UV scale (mesh +0x214/+0x218), always 1. [EXE 0x6a2dd9–0x6a2f07, 0x6a3022–0x6a3040]
- See "UV transform keys" above for Rotate's degrees and the sin/cos (0xb50782, 0xb5062b).

### The glint chores

- Each enchanted prop idles `obj_enchantedObjectGlowOff_idle` (`fx_enchantedWarp_detail - Alpha` 0), and Lua swaps in the item's glow idle. [LOCAL]
- `obj_enchantedDiamondSwordGlow_idle` keys Alpha 0.5, Rotate 60, Move V 0 → 1 over 3 s (looped), `obj_swordDiamond - Light Color Diffuse` white → (0.769, 0.690, 1.0) → white and `- Glow Intensity` 0 → 0.25 → 0 over 3 s. [LOCAL]
  The gold sword's keys Alpha 0.3, Move V 1 → 0, tint (0.694, 0.682, 0.518), Glow 0–0.2 and Light Intensity 1–1.2. [LOCAL]
  The bow and axe key as the diamond sword. [LOCAL]
  The flint and steel keys Alpha, Move V and Scale U/V on its own warp texture. [LOCAL]
  Ep108's atlas and halo portal key the white warp. [LOCAL]
- The value names are unresolved Symbols in the chores; the property store keys them by crc. [LOCAL]
- The glint's phase is random: the glow idle is the agent's Walk Animator idle (key 1a23907d9f49150b names `obj_enchantedDiamondSwordGlow_idle` / `obj_enchantedGoldSwordGlow_idle` on the scenes' enchanted agents), so it starts at a random time with a random time scale from the never-seeded generator 0xda3f94. [EXE 0xda3f94]
  [ORACLE ep108 arenaWalls cs_Enter_1]
  See [Q-vfx-enchanted-glint-idle-phase](../../../quirks/Q-vfx-enchanted-glint-idle-phase.md).
- Jesse's diamond sword in the Ep106 swamp tile (stage 4) is violet with lighter streaks.
  [ORACLE ep106 swamp tile stage 4]
- The Ep106 recap's flint and steel has a bright cyan sheen over 3.4–12.4 s of `env_previouslyOn_cs_orderHallTreasureRoom_1`.
  [ORACLE ep106 env_previouslyOn_cs_orderHallTreasureRoom_1]

## Render to texture and camera Exclude Agents [EXE 0x697a60, 0x69e800–0x69eb54, 0x684fc0, 0x685150, 0x4852ed, 0x481860, 0x5f9d90]

### Keys

- 0x697a60 also registers per texture instance `<stem> - Render Scene` and `- Render Camera` (Symbols), `- Render Size` (int, default 512 at 0xc4ac60) and `- Render Clear Color` (Color, default (0, 0, 0, 1) at 0xda62c0). [EXE 0x698151–0x698231, 0xc4ac60, 0xda62c0]
- Their callbacks 0x69e800 / 0x69e8d0 / 0x69e9a0 / 0x69ea70 make the instance's RenderTexture at the first non-default value. [EXE 0x69e800, 0x69e8d0, 0x69e9a0, 0x69ea70]
  The RenderTexture lives at +0xec (0x40 bytes, ctor 0x684fc0) and is registered on the owner's list by 0x495600. [EXE 0x684fc0, 0x495600]
  It stores the scene (+0x18), camera (+0x20), clear colour (+0x28) and size (+0x38).
- The textures the shipped data has for these instances are 4 × 4 white placeholders (`obj_medallionOrderGlow*_rTex`, `ui_splitScreen`). [LOCAL]

### Render

- Every frame, for each scene in the frame's list, the frame renderer walks that scene's render textures (scene +0x11c) and renders each (0x685150) before the scene's own views. [EXE 0x4852ed–0x485351, 0x685150]
- The Render Scene is looked up in the frame's scene list, the camera agent in it by name (0x498990), and its Camera component is used. [EXE 0x498990]
- The target is Render Size wide, clamped to 16..2048, and `max(size / aspect, 1)` high (truncated). [EXE 0x685150]
  The aspect is the camera's Aspect Ratio, or the window's width/height (0xdd3d58 / 0xdd3d5c, 0x489ae0) when that is 0, as in module_camera.prop's default. [EXE 0xdd3d58, 0xdd3d5c, 0x489ae0]
- The target is cleared to the Render Clear Color and the view goes into the render list like a main view (0x481860), so the scene's lights, shadows and the camera's Exclude Agents apply. [EXE 0x481860]
- The instance then samples the target in place of its texture; its other keys (Alpha, Light Intensity, the UV transform) apply as usual.
- The exe's Ep102 Next Time On frames at 17.66, 20.08, 32.16 and 43.09 s show the five render-texture panes drawn this way.
  [ORACLE ep102 adv_nextTimeOnMC102]
- A render texture's aspect comes from the camera's aspect getter 0x5f3960, which returns the camera's Aspect Ratio or, when that is 0, the window's (0x489ae0). [EXE 0x5f3960, 0x489ae0]
- A Render Camera a chore keys back to 0 leaves the RenderTexture the camera it had: `env_theEndMansion_escape_cs_gatOuttaHere_1` keys `ui_splitScreen - Render Camera` to 0 at 11.69 s, so the property reads 0 from the chore's start, and the split screen still shows cam_renderToFlat's picture at 7.18–7.52 s.
  [ORACLE ep103 theEndMansion escape gatOuttaHere_1]
  That the callbacks ignore a default value is inferred. [INF]

### Passes [EXE 0x685150, 0x65a680]

- The render-texture renderer appends the view (0x481860) and then renders only passes 3–6, the main passes, through the generic render-list executor (0x65a680 → 0x65a560, 0x65a240; the loop at 0x685490–0x685594). [EXE 0x481860, 0x65a680, 0x65a560, 0x65a240, 0x685490–0x685594]
- The Glow pass (0x4824b0 → 0x4820e0), the post chain (DOF, FX_PostColor, SMAA: 0x66e040, the post table 0x66c930) and the G-buffer belong to the frame function 0x482ba0 and run for the scene's own views only. [EXE 0x4824b0, 0x4820e0, 0x66e040, 0x66c930, 0x482ba0]
  So a render texture gets no glow, depth of field or SMAA.
- How the main passes shade shadows in a render texture without the deferred occlusion pass (0x680fa0, called from the frame) is untraced. [EXE 0x680fa0] [INF]

### FX Color stays the scene's

- Only the active camera pushes its FX Color into the scene (0x5f3990 from 0x49adf3/0x49ae6a); a render camera's own FX Color changes no pixel. [EXE 0x5f3990, 0x49adf3, 0x49ae6a]
  [ORACLE ep102 adv_nextTimeOnMC102 blocker 32.157 s]
  With the five `cam_renderToTexture_*` FX Color Enabled off the frame is the same; with the cutscene camera's FX Color on, the whole frame turns red, render textures included.

### Users

- Ep102 `adv_nextTimeOnMC102` has `fx_medallionOrderReflections`: five panes, each a `cam_renderToTexture_<colour>` looking at one member of the Order lineup placed at y 100. [LOCAL]
  The blocker's `fx_medallionOrderReflections_fade*` chores key `<stem> - Alpha` up to 0.4. [LOCAL]
- `ui_splitScreen` is a full-screen quad attached to a camera that cross-fades to another camera's view. [LOCAL]
  It has a Render Camera in Ep101/102 templeHubNight (`cam_crossFadeB`, Render Size 2048), Ep102 ellieCourtyard (`cam_renderToTexture`, 1536) and Ep103 theEndMansion (`cam_renderToFlat`, 2048, Clear Color (0.247, 0.443, 0.455, 1)). [LOCAL Ep101–108 slices]
  Only Ep101's `env_templeHubNight_cs_buildShelter_6` and `_7` (cam_crossFadeB fading in over 17.86–19.36 s) and Ep103's `env_theEndMansion_escape_cs_gatOuttaHere_1` (7.10–7.77 and 11.33–12.13 s, Constant Alpha 0.8) show it; nothing in Ep102 does. [LOCAL]
  The exe's buildShelter_6 frames at 18.58–19.75 s show the cross-fade to cam_crossFadeB's view. [ORACLE ep101 templeHubNight buildShelter_6]
- No other S1 texture instance has a Render Camera (`tile_woolBlueLight` in Ep107's badlandsTownExcavated has only a default Render Clear Color). [LOCAL]

### Exclude Agents

- Exclude Agents (camera, `Set<Symbol>`, module_camera.prop: empty) is registered when 0x598a80 returns ≥ 2 ([0xdfa078], 5 in the shipped game). [EXE 0x598a80, 0xdfa078]
- Its callback 0x5fa2c0 copies the set to Camera +0x24. [EXE 0x5fa2c0]
- 0x481860 appends a view to every render-list entry (one per agent render object) except those 0x5f9d90 finds in its camera's set. [EXE 0x481860, 0x5f9d90]
  So an excluded agent alone leaves that camera's views, not the agents attached to it.
  Its shadow maps, appended only to its own entry, are drawn as before. [EXE 0x681c47]
- Next Time On's `cam_cutscene` excludes the lineup (Axel, Ellie, Gabriel, Ivor, Jesse01, Magnus, Olivia, Petra), and the render cameras exclude the environment (the meshes, skydomes, mattes, islands and the amulet itself). [LOCAL]
  The exe's shot at 43.09 s shows no lineup in the sky.
  [ORACLE ep102 adv_nextTimeOnMC102 blocker 43.09 s]
- Other users: Ep101/102 templeHub `cam_nav_entrance` (Reuben), Ep102 ellieCourtyard `cam_station_levers` (Jesse), Ep103 theEndMansion `cam_renderToFlat` (ui_splitScreen) and Ep104 farlandsCottage `cam_nav` (a wall). [LOCAL]

## Alpha draw order within a mesh [EXE 0x6a4704–0x6a4742, 0x6a37bb–0x6a37c6, 0x67a990]

- The alpha sort key is kind · (layer + 0x8000) · n · sub, where n is 12 bits of the object's view depth (far to near, from the per-view entry +0x6c) and sub is 10 bits, clamped to 0x3ff. [EXE 0x67a990]
- The mesh-draw loop passes each triangle set's index + 2 as sub, so a mesh's blended sets draw in set order after the depth. [EXE 0x6a4704–0x6a4742, 0x6a37bb–0x6a37c6]
  That the depth sorts ascending, back to front, is inferred. [INF]
- The depth (per-view entry +0x6c) is −(view matrix column 2 · the point + its translation), a depth along the view axis, not a distance; the view matrix comes from 0x5f6fe0. [EXE 0x6ac44c–0x6ac48b, 0x5f6fe0]
  It is stored at 0x6ac52b, read by the draw builder at 0x6a3566 and passed to the key builder 0x67a990 at 0x6a3895. [EXE 0x6ac52b, 0x6a3566, 0x6a3895]
  The key takes the render object's depth, one per agent; that the point is the centre of the agent's world bounds is inferred. [INF]
- `ui_heartContainer`'s background (set 0), outline (1) and fill (2) stack in set order this way. [LOCAL]
- The dialog's two timer masks (x ±5.5, 0.07 toward the camera) are nearer by view depth than the fourth choice button in the same layer and draw after it. [LOCAL]

## Blending in display space and alpha modes [EXE]

### Display space

- S1 blends in display (gamma) space: Gamma Correct is false, the back buffer (RGBA16F) holds gamma values, and every blend mixes them. [EXE]

### Alpha mode

- The draw's alpha mode is the instance override (+0x68) when ≥ 0, else the set's mAlphaMode (+0x13c). [EXE 0x6a1fa0–0x6a1ff7]
- 0x4f6360(mode, forced, 0) maps −1/0 to 1 and 5 to 8 when alpha is forced, else −1 to 0. [EXE 0x4f6360]
  Alpha is forced when Constant Alpha is set with Constant Alpha × Multiply in [0, 1), or the set has eFlagSoftDepthTest and render object +0x454 is clear. [EXE 0x6a1cd2–0x6a1d15]
- Demotion: modes 1–3 draw opaque when alpha isn't forced, the set lacks eFlagVertexAlpha (0x400) and the diffuse T3Texture's mAlphaMode (+0xbc, 0x669400) is 0 (eTxNoAlpha). [EXE 0x6a20e2–0x6a2107, 0x669400]

### Blend states [EXE 0x4f67a0, 0x4f6eec]

- 0x4f67a0 picks the blend state through the jump table 0x4f6eec; it ends in D3D9 render-state writes. [EXE 0x4f67a0, 0x4f6eec, 0x98793f–0x9879dc]
- Blend factors index the table 0xc62fcc (index i → D3DBLEND i+1: 0 ZERO, 1 ONE, 2 SRCCOLOR, 3 INVSRCCOLOR, 4 SRCALPHA, 5 INVSRCALPHA, 8 DESTCOLOR), and the op indexes the table 0xc62fb8 (0 ADD, 1 SUBTRACT, 2 REVSUBTRACT). [EXE 0xc62fcc, 0xc62fb8]

| mode | blend (src/dst, op ADD unless named) | fixed-function alpha test (func index, ref) |
|---|---|---|
| 1 | SRCALPHA/INVSRCALPHA | none |
| 2 | SRCALPHA/INVSRCALPHA | test (4, 0x7f) |
| 3 | no blend | test (4, 0x7f) |
| 4 | no blend | inverted test (3, 0x7f) |
| 5, 8 | SRCALPHA/ONE | none |
| 6 | DESTCOLOR/ZERO | none |
| 7 | ZERO/INVSRCCOLOR | none |
| 9 | REVSUBTRACT SRCALPHA/ONE | none |
| 10 | SRCALPHA/INVSRCALPHA | inverted test |
| 11 | SRCALPHA/ONE | test |
| 12 | SRCALPHA/ONE | inverted test |
| 13 | DESTCOLOR/ZERO | test |
| 14 | DESTCOLOR/ZERO | inverted test |

- The fixed-function alpha test in those entries applies only when the caller's second argument is set; the mesh draw passes 0. [EXE 0x6a32b9]
  So in the mesh pass only the shader's ALPHA_TEST (0x200: modes 2–4, 11–14) cuts, and VAR_ALPHA (0x400: modes 1, 2, 8–10) writes tex.a · vertex alpha.
  Mode 2 is therefore blend plus shader alpha test, drawn translucent.
- Ep103/104 key `fx_mcFireLarge - Alpha Mode` 10 on 36 fire blocks (sorenValleyDestroyed and its previously-on copy), an alpha blend that hides the texture's black texels around the flames. [LOCAL]
- Ep101/102 key `fx_laserPointerSpot - Alpha Mode` 13 in templeHubInterior. [LOCAL]

### Modes 5 and 8 (add) and VAR_ALPHA [EXE 0x4f6eec, 0x4f6c04]

- The jump table 0x4f6eec sends modes 5 and 8 to 0x4f6c04, which packs blend enable 1, op 0 (→ c62fb8[0] = D3DBLENDOP_ADD), src 4 (→ c62fcc[4] = D3DBLEND_SRCALPHA) and dst 1 (→ D3DBLEND_ONE). [EXE 0x4f6eec, 0x4f6c04]
  The fields' D3D states are 0x1b ALPHABLENDENABLE, 0xab BLENDOP, 0x13 SRCBLEND and DESTBLEND. [EXE 0x98793f–0x9879d2]
- 0x4f6360 keeps mode 5 unless the draw's alpha is forced, then makes it 8. [EXE 0x4f6360, 0x6a1cd2–0x6a1d15]
- 0x4f6f90 sets template bit 0x400 for modes 1, 2, 8–10 and 0x200 for modes 2–4, 11–14 (byte table 0x4f6fd4). [EXE 0x4f6f90, 0x4f6fd4]
  The feature records (0x20 bytes from 0xdee058, VAR_DIFFUSE_LIGHT = bit 0) make 0x200 ALPHA_TEST (0xdee178) and 0x400 VAR_ALPHA (0xdee198). [EXE 0xdee058, 0x46ed55–0x46f0ba, 0xdee178, 0xdee198]
- Mode 5 has neither bit: Mesh ps 12 (program 15, VAR_SH+VAR_FOG) writes `oC0.w = 1`, and ps 82 (program 111, +VAR_ALPHA) writes `tex.a · COLOR0.w`. [LOCAL MCSM_pc_Shaders_mem.t3fxpack]
  So mode 5 adds the shaded, fogged rgb at full strength, and black texels add nothing.
- Ep101's mode-5 sets are the skydome star and twilight sets (obj_skydomeTownFair #1, obj_skydomeWildernessMine #1/#2, obj_skydomeTempleHub*/NightTownFairHall) and fx_haloWitherstormStageB; fx_laserPointerSpot is mode 8. [LOCAL]
  The stars texture (obj_skydomeStarsTownFairNight, 1024², point-sampled) is black with white stars. [LOCAL]

### Translucent draws and the glow mask

- A draw is translucent when its mode before the demotion is not 0 or 3, or Render Constant Alpha is set (+0x470), or Force As Alpha is on. [EXE 0x6a2005–0x6a2031]
  It is depth-sorted in list 2, tests z LESSEQUAL, writes z per effDWA (below) and culls back faces unless DoubleSided.
- Translucent sets are not in the G-buffer, but they do draw the glow mask. [EXE 0x6a3f2c–0x6a3f9c]
  The Glow pass entry (pass 8, 0x6a3f2c) is added for every set with a glow (> 0) or the emissive set flag, with no translucency test, and takes the draw's alpha mode, so VAR_ALPHA sets take SceneGlow's g × tex.a variant. [EXE 0x6a3f2c]
- The shadow caster list is gated by the set's CastShadows flag, not by translucency. [EXE 0x6a3cfa–0x6a3d20]

### The alpha-path flag [EXE 0x6a2005–0x6a2028]

- The draw builder sets its alpha-path byte (ebp−0x32d) when the mode from 0x4f6360 is not 0 or 3, or render object byte +0x470 is set, or Force As Alpha (+0x346) is on. [EXE 0x6a2005–0x6a2028, 0x4f6360]
- +0x470 is Constant Alpha set: the Render Constant Alpha setter 0x69be90 stores the value at +0x468 and sets +0x470 to (value ≥ 0); a negative value becomes the default −1. [EXE 0x69be90]
- The flag picks the alpha list (key kind 2 at 0x6a34b1, the alpha sort key 0x67a990 at 0x6a3eb9). [EXE 0x6a34b1, 0x67a990, 0x6a3eb9]
  So a draw with Constant Alpha set stays in the layer-sorted alpha list even at alpha exactly 1, where its mode is 0 (not forced, no VAR_ALPHA: the pixel shader writes alpha 1).
- The flag is computed before the mode 1–3 demotion at 0x6a20e2, so a demoted set keeps it. [EXE 0x6a20e2]
  The flag picks the pass, 4 + flag (5 = Main_Alpha), while the blend state follows the mode after the demotion, so a mode-0 draw in Main_Alpha blends nothing. [EXE 0x6a3671–0x6a367f]
- In Ep102's Next Time On the black `ui_nextTimeOn_fillForeground` (Render Layer 1) at Constant Alpha 1 hides the layer-0 logo; with the logo at layer 2 the logo shows over it, at layer 0 it stays hidden.
  [ORACLE ep102 ui_nextTimeOn]
- The Ep103 sorenValley Witherstorm (`WitherstormStageC`: Force As Alpha, Render Layer −2, opaque sets) draws after the clouds (`obj_cloudsForestStage`: alpha mode 1, layer −5, no depth write) and covers them where their slab (y 30–34) lies in front of it; the same frame with the Witherstorm hidden shows the clouds under it.
  [ORACLE ep103 cs_thePerfectWitherstorm_10 11.46 s]

### The alpha path's z-write (effDWA) [EXE 0x6a1ba0, 0x6a1d1c–0x6a1d6a]

- With Constant Alpha set (≥ 0), Render 3D Alpha, Render Depth Write and a = Constant Alpha × Multiply exactly 0 or 1, the draw writes depth. [EXE 0x6a1d1c–0x6a1d6a]
  Else, with Render Force As Alpha, it writes per Render Depth Write.
  Else it writes per Render Depth Write Alpha.
- ui_mask and the four face-button prompts set Depth Write Alpha: an invisible alpha-0 draw that writes depth, so the dialog timer bar drawn later fails under it. [LOCAL]

### Render 3D Alpha's depth pre-draw [EXE 0x6a2037–0x6a205e, 0x6a380f–0x6a389d]

- Render 3D Alpha is render object +0x33f (setter 0x69bc06; module_renderable default false). [EXE 0x69bc06]
- The draw builder sets a byte (ebp−0x36b) when 3D Alpha is on, the set lacks eFlagOverride3DAlpha (0x2000), the draw is on the alpha path (ebp−0x32d) and it doesn't write depth itself (effDWA, ebp−0x347). [EXE 0x6a2037–0x6a205e]
- Then, besides the set's colour draw, it adds an entry to the same pass (Main_Alpha) through the set's type-1 program, the G-buffer one (`set + 4·1 + 0x3c` via 0x695f60 → 0x660ba0), with state field 2 (depth write) = 1 and sort sub 0. [EXE 0x695f60, 0x660ba0, 0x67a990, 0x6a3895]
  So every set's pre-draw of the render object comes before its colour sets (sub = set index + 2).
  The colour draws then test LESSEQUAL without writing, and only the object's nearest surface shows through its translucency.
  [ORACLE ep105 skylandTownDestroyed potion of invisibility]
- Users are Ep105 skylandTownDestroyed, Jesse's invisibility potion: `env_skylandTownDestroyed_choredMove_potionOfInvis_1` keys Render 3D Alpha true at 1.48 s with Constant Alpha 0.5 and a blue Render Diffuse Color, and the use_maya shot keys Constant Alpha 0.84. [LOCAL]
- The exe draws him as one translucent shell: the far arm hidden behind the body, the eye whites and brows over the face.
  [ORACLE ep105 skylandTownDestroyed use_maya]

### Render Depth Test [EXE 0x69bb30, 0x69bc50, 0x6a3223, 0x6a3243]

- Render Depth Test is render object +0x33c (setter 0x69bb30) and Render Depth Test Function +0x340 (setter 0x69bc50); module_renderable.prop defaults them to true and ZTestFunction 4. [EXE 0x69bb30, 0x69bc50]
- The mesh draw builder packs +0x33c as the draw's depth enable (state field 1, 0x6a3223) and +0x340 − 1 as its compare (field 3, 0x6a3243), so false draws with no depth test and no depth write. [EXE 0x6a3223, 0x6a3243]
- S1 sets it false on the Ep103 lab's eye-blink overlay (`fx_overlayEyesBlinkTopMC`/`BottomMC`, black, Render Layer 100: Jesse's eyelids closing over the view in `env_theEndMansionLab_redux_cs_meetSoren_1`), the Ep103 lens flares (`fx_lensFlareA*`), `ui_dot`, `ui_splitScreen`, `ui_struggle_pointer` and the popup, pause and credits fills. [LOCAL]
  No scene sets another function. [LOCAL]

### Render Layer [EXE 0x6bc170, 0xdd64b0, 0x6d39f6]

- Render Layer is render object +0x20 (setter 0x6bc170, symbol "Render Layer" at 0xdd64b0). [EXE 0x6bc170, 0xdd64b0]
- It is the render list's sort key above depth for opaque and alpha draws: alpha key kind · (layer + 0x8000) · far-to-near depth · sub. [EXE]
- Text2 sorts after the alpha meshes of its layer. [EXE]
- It is authored in 3D scenes too (skydomes −100, clouds, glass) and throughout the UI scenes. [LOCAL]
- Text2 takes its layer from its own key Text Render Layer: RenderObject_Text2 registers it at 0x6d39f6 with the same setter 0x6bc170 (+0x20) and doesn't register Render Layer. [EXE 0x6d39f6, 0x6bc170]
  module_text2 and module_text default it to 0. [LOCAL]
  The closing credits' text (ui_credits_text, Text Render Layer 10) draws over the mine layers (Render Layer 7). [LOCAL]
  ui_popupButton_label has both keys (100 and 101: the text is 101), and ui_openingCredits' text is 500. [LOCAL]
- The pause menu fades in under a black fill: `ui_menuPause_fillForeground` (ui_fill, Render Layer 9999 from the scene) draws over the menu's meshes and texts (layers −2 to 0), and `ui_menuPause_show.chore` keys its Render Constant Alpha from 1 to 0 over 1 s and its Visible off at the end; `ui_menuPause_hide.chore` keys it back. [LOCAL]
  In GameApp.exe the menu's texts fade with its buttons under the fill: 0.2 s into the show chore (fill alpha 0.926) the header and the button labels are as dark as the buttons. Opened a second time, the fill draws from the open with no Constant Alpha set (−1) and covers the whole menu black until the show chore's first frame; the settings menu (`Menu_Options`) draws its header, four buttons and the Previous Menu legend button about 0.1 s after it opens. [ORACLE ep101 Forest Treehouse, pause menu at 1/30 s, `research/2026-11-29/s1ui/menus.txt`]
- The main menu's key art (adv_keyArt101) shows its sunlit glass dome behind the castle in every frame of its first seconds. [ORACLE ep101 main menu from the pause menu, `research/2026-11-29/s1ui/menus.txt`]

### Ep105 newWorld's cloud slabs [LOCAL]

- `obj_cloudsNewWorld` (five agents on `group_newWorld`, Render Axis Scale 1.4) is one 13,156-triangle mesh of white block slabs 2 m thick (local y −2.8…−0.8, about 580 × 540 m). [LOCAL]
  It has alpha mode 1 with vertex alpha, Render Layer 0, no Constant Alpha and no 3D Alpha, so Render 3D Alpha's depth pre-draw doesn't apply. [LOCAL]
- Seen from 45–65 m above or 47 m below at a grazing angle, the slabs show as thin flat-ended strips and edge-on wedges.
  [ORACLE ep105 newWorld free fall]
- Their colour, the skydome's, the fog's and the character lights' follow `lighting_newWorld_NightToDay.chore` (106 s: Render Diffuse Color, Fog Color, FX Color Opacity, Light Color), started with the scene; the free fall goes from a navy to a mauve sky in a few seconds of it. [LOCAL]

### Camera Facing [EXE 0x69bb10, 0x69bb20, 0x6ac6ca–0x6ac7d0]

- Camera Facing is render object +0x337 (setter 0x69bb10) and Camera Facing Type +0x338 (setter 0x69bb20); module_renderable.prop defaults them to false / 0. [EXE 0x69bb10, 0x69bb20]
- The mesh draw builder replaces the render object's world matrix with Scale · R · Translate(the node's world position), dropping the node's own rotation. [EXE 0x6ac6ca–0x6ac7d0]
  Scale is RO +0x35c..+0x364 = Render Global Scale × Render Axis Scale (0x69b2e0). [EXE 0x69b2e0]
  The world position is RO +0x4a0, copied from the node at 0x6a9845. [EXE 0x6a9845]
- R by type: type 0 = q_cam · q(180° about Y) through 0x674b00, a Hamilton product with the constant at 0xdd4d78 (axis (0, 1, 0) from 0xd89374, angle π from 0xc2e030, built at 0xc00cc0). [EXE 0x674b00, 0xdd4d78, 0xd89374, 0xc2e030, 0xc00cc0]
  q_cam is the view camera's world rotation (Camera +0x9c, refreshed by 0x5f42c0); the camera is the per-view item's +0x24. [EXE 0x5f42c0]
  Type 1 (0x674d10) and type 2 (0x674ed0, with RO +0x490) are untraced. [EXE 0x674d10, 0x674ed0] [INF]
- So a type-0 mesh's local X and Z are the camera's −X and −Z and its Y the camera's up: a quad in local XY faces the viewer.
- Ep101 uses only type 0: the moons (`obj_moonFullTempleHubNight` in templeHubNight and wilderness), `fx_fireballGhast` and `ui_dot`. [LOCAL]
- q_cam in R is the view camera's world rotation, read from Camera +0x9c. [EXE 0x683e70]

### TriangleSet mFlags [EXE 0x4cab50–0x4cad00]

| bit | flag |
|---|---|
| 0x1 | Selected |
| 0x2 | ToonRendering |
| 0x4 | ToonEnvLighting |
| 0x8 | VertexAnimation |
| 0x10 | DoubleSided |
| 0x20 | BumpAsNormalMap |
| 0x40 | DetailBumpAsNormalMap |
| 0x80 | ReceiveShadows |
| 0x100 | CastShadows (gates the caster list, 0x6a3d18) |
| 0x200 | SelfIlluminated |
| 0x400 | VertexAlpha |
| 0x2000 | Override3DAlpha |
| 0x4000 | UVScreenSpaceZoom |
| 0x10000 | TriangleStrips |
| 0x20000 | VertexColor |
| 0x40000 | DistanceFieldLightmap |
| 0x80000 | ShadowInvertDetailmap |
| 0x100000 | NewToonOutline |
| 0x200000 | HasToonOutline |
| 0x400000 | ViewDependentDetailMap |
| 0x800000 | SharpDetailMap |
| 0x1000000 | SingleMatrixSkinning |
| 0x2000000 | SpecularGloss |
| 0x4000000 | VertexColorSubtract |
| 0x10000000 | SoftDepthTest |

- All 7,344 Ep101 and 7,694 Ep102 triangle sets have CastShadows. [LOCAL]
