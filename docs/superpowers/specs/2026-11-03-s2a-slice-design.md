# S2a (slice): `mcsm slice s2 adv_orderHallTreasureRoom201`

Status: approved roadmap row S2a ([roadmap](2026-11-02-s2-roadmap-proposal.md)), its last part: the first S2 slice, built on the [textures and meshes](2026-11-03-s2a-textures-meshes-design.md) and [animations, materials and flow](2026-11-03-s2a-anim-materials-flow-design.md) halves.
No product question is open: the default look follows roadmap Q4, the slice's scene Q5, and every other ruling the fidelity rule and S1's slice format.
Done when the slice converts with 0 failures and 0 unknown classes, the runtime's loader opens it as far as S2 loading goes before S2c, and a Jesse and the treasure room interior from it render correctly beside an S2 oracle frame.

## R1. The mount is Ep201's boot

- The slicer mounts what the exe enables for Ep201, as it does for S1 ([resdesc](../../formats/telltale/resdesc.md) "Episode boot"): the constant sets, `Minecraft201`, its config prop's `SubProject - Resource Sets` (`UI`, `Menu`, inherited from `Episode.prop`) and the male-Jesse sets.
- The constant `PC_20x_*` patch sets are on, as in the shipped install; they are why the winning `PlayerChoice.lua` is `PC_205_Proj`'s.
- Never the global winners: later episodes ship re-baked copies of scene meshes that don't fit Ep201's lightmap atlas, and Ep201's `skM1_jesse201_skinA` differs from the winning copy.

## R2. What `SliceSeason.s2` holds

All traced from S2's Lua (the winning `PlayerChoice.lua`, `SaveLoad.lua`) and exe strings.

- **Jesse's voice sets:** `PlayerChoice_Set` enables `JesseMale`, `JesseMale<n>` and `JesseMaleChores<n>` for choices 7–12, `<n>` being `SubProject_GetEpisodeNumber()` (201 from `Minecraft201.prop`'s `Episode - Number`).
  S2 registers no `JesseMaleChores<n>` set, so enabling it by name does nothing; the S2 table lists `JesseMale` and `JesseMale<n>`.
- **Choice logs:** `SaveLoad_CopyGeneratedSave` reads `"generatedLog" .. <last three digits of the episode name> .. "A"|"B"`, so the prefix is `generatedLog20`; Ep201 reads none (its predecessors are S1's, imported through the menu's `exampleGameSave<nn>` outcome saves, which belong to the new-game path of S2g).
- **The default look (Q4):** male Jesse is the default ([decisions](../../memory/decisions.md)), and `Init` gives an unset slot choice 1, so the default male look is choice 7, clothes suffix `A`.
  The look is applied by the game's own Lua at run time (`OnSetPlayer`: `PlayerChoice_SetGenderSpecificMesh` and `PlayerChoice_SetAllTextures`), not by the slicer; the slice keeps the props' defaults (the female mesh set), as S1's slices do.
  The textures that Lua builds by concatenation (`"skM1_" .. propName .. "_skin" .. suffix .. ".d3dtx"`, likewise `_hair` and `_clothes`, suffixes `A`–`F`) cannot be found from string constants, so the table names them for the slicer: `skM1_jesse201_{skin,hair,clothes}{A..F}.d3dtx`, walked as extra roots, which lets S2c's picker switch looks without a reslice.
- **Files the exe loads by fixed name:** `dialog_system_settings.dss` and `LanguageLookup.llm` (exe strings beside their class names), walked as extra roots and written as records.
- S1's table gains the same fields, empty, so S1's slices stay byte-identical.

## R3. What the walk follows

S1's rules (scenes, chores, dialogs, Lua-named files, styles, props, sounds and banks, fonts) apply unchanged; these additions only fire on S2 data.

- **Mesh internal resources:** an S2 mesh's materials are PropertySets embedded in the mesh, named by `mhMaterial`.
  The walk follows each one's handles (diffuse, normal and environment textures) and treats their names as embedded, like embedded chores, so they are not reported as missing files.
- **Lightmap pages:** the scene's `T3LightSceneInternalData` lists each quality's atlas pages by handle, so they are followed as handles; each mesh agent's `Render Scene Lightmap Data` (page, scale, offset per quality) travels in the manifest's agent keys and the `.fscene`'s `telltale.keys`.
- **Preload packages:** the exe preloads `<scene>.preloadpackagerts` (and `<scene>_lowend` at low quality) for a scene and `<dlog>.preloadpackagertd` for a dialog; each lists the resources it loads by name, with their class and render qualities.
  The walk adds the packages of every walked scene and dialog and follows their resources, which brings in what no handle names: Jesse's three free-walk blend graphs (`.bgh`), the locomotion clips they play, the transition maps (`.tmap`) and the environment maps the materials sample.
  A dialog whose "Dialog to Scene Map" scene the slice lacks never runs in it (the slice ends where that scene opens), so its package stays out; otherwise every Ep201 dialog the Lua names would pull in its scene's meshes.
  S1 ships preload packages too, but its slices don't follow them (`SliceSeason.preloadPackages`): following them would move every live S1 slice, which is a reslice of its own.
  A resource whose name the boot does not know goes the way of an unnamed handle of its class: a sound event becomes a reference, anything else an unresolved handle.
- **Records:** the new kinds are written as typed JSON beside S1's: `preloadpackagerts`, `preloadpackagertd`, `dss`, `llm`, `bgh`.
- `.enl` and `.probe` are not reached from the treasure room; R5 says where they go.
- The slice command takes `--add-scenes` like S1's treehouse slice; which UI and logic scenes S2's Lua adds there is S2c's to trace, so the slice is made without them.

## R4. Conversions

- Textures: `convertTexture(t, mips: true)` and every file `ConvertedTexture.files` lists (layers of cube maps and lightmap arrays, mips, raw texels), plus the sidecar; S1's outputs are listed in the same order as before.
- Meshes: the slicer branches on the mesh's `T3MeshData` (`extra.meshData`), as `mcsm convert` does: `convertMeshS2` for rigid meshes and `convertRigS2` with `RigMeshS2` for characters, the mesh files' own symbol names added.
- Clips and flows come from the second half's converters through the slicer's existing phases (`convertAnimationS1` reads CSPK2 values, `dlogToFlow` the two new node kinds).
- Every `T3MaterialData` value of a prop or mesh is written as its typed mirror (`materialToJson`) to `materials/<file>.json`, for S2d.
- Everything converts per file; a failure never stops the slice and counts in the summary.

## R5. Layout differences from S1

- `manifest.json` says `season: s2`; the converter tag and every other key are S1's.
- Textures may add `<stem>.layer<k>[.mip<j>].png` and `<stem>.bin` ([textures](../../formats/telltale/visual/textures.md)).
- Mesh GLBs carry `uvSets`, shadow batches, lightmap members and material properties in extras.
- The Enlighten slot: a scene with `.enl` data gets `enlighten/<scene>/` per the S2h design's R3 (E1); the treasure room has none, so this slice writes no such directory and the slicer leaves an `enl` file kind it meets unconverted and listed.
- S2's `.probe` files wait for S2d; transition maps (`.tmap`) are carried as files for S2c, which owns their reader.

## Size

The roadmap's 1,135 files and 83 MB counted the scene's own closure.
A scene slice also holds what the boot's Lua can name (every dialog of the episode with its voice, the input maps, the Lua-built file families) and the banks, as S1's scene slices do (`adv_forestTreehouse` is 1.3 GB), so this slice is in the same range.

## Checks

- `mcsm slice s2 adv_orderHallTreasureRoom201` with 0 failed assets and 0 unknown classes; a report of files per kind and size.
- The runtime's `SliceIndex` opens the manifest, its scenes, records, clips and rigs; `GameSession` stops at S2's Lua profile until S2c.
- A side-by-side PNG of Jesse and the treasure room interior from the slice beside an S2 oracle frame, in `data/evidence/s2a3/`.
- S1 unchanged: treehouse and ep101 resliced and diffed equal to the live slices (apart from `RESLICE_COMMAND.txt`); the tests pass.
