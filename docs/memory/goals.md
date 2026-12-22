---
name: goals
description: Open goals for mcsm in the owner's order — mods first (mods that players add, the choice flowchart, smooth transitions, Vibrant Visuals, mods not compiled in), then the rest of performance (a stable 120 fps on the RTX, audio pools; the Mac parked); the editor far off
type: project
---

# Goals

Open goals with the status of each, in the owner's order (2026-12-21): mods, then the rest of performance. Work in flight is in [state.md](state.md).
Done goals leave this page: their results are in the area docs and their choices in [decisions.md](decisions.md). Production grade is done, and its open checks are in state.md "Next".

## Mods

### Mods that players add

- A player adds a mod to the shipped app without a build ([decisions](decisions.md) "Code in mods, two tiers"): its Lua over PrismUI and the game's API, its screens as `rfw` files bound to the UI model, its assets and precompiled shader bundles as overlay files.
- Status: partly there. The [design](../superpowers/specs/2026-12-21-player-mods-design.md) is written, with a Mods page in Settings and texture packs in the first release.
  - Built: a mod is a folder with a `metadata.yml`, in the game folder or elsewhere with a pointer to it. Its files replace the game's, its declarations extend the base game's and its Lua runs beside the shipped scripts ([pipeline](../areas/pipeline.md) "The game folder", [runtime](../areas/runtime.md) "The UI mod and PrismUI"). Only our own two mods have used this so far.
  - Missing: `rfw` screens, the settings rows of a mod's own options, a place in the player to add, turn on and remove mods, the tool for shader bundles, the limits on a mod's Lua and a guide for mod authors.

### A choice flowchart per episode (a mod)

- In the style of Detroit: Become Human's (owner, 2026-11-20; a mod, owner 2026-12-02): the choices taken, the branches that they open and the scene and cutscene variants of each. It starts after the first release of the system above (owner, 2026-12-22).
- Status: not started. The cook makes each episode's branch table (`cooked/branches.json`, [branches](../formats/port/branches.md)).
- Its design comes first, with mockups for the owner.

### A dialog log worth reading (a mod)

- The last lines of dialog from the pause menu, with a design of its own like the flowchart's (owner, 2026-12-22): "we will really need to work on ui of flowcharts and dialog logs". Mockups go to the owner first.
- Status: `mods/examples/dialog_log` works as an example of the mod system. Its screen is plain rows of buttons.

### Smooth transitions (a mod)

- An opt-in mod that eases the shipped game's snaps at cuts and chore hand-overs at presentation only. The sim stays exact.
- Status: not started.

### A Vibrant Visuals look (a mod)

- An opt-in look modelled on Minecraft's [Vibrant Visuals](https://minecraft.wiki/w/Vibrant_Visuals) (owner, 2026-11-04): physically based materials, sun and moon light with shadows, volumetric fog and light shafts, water reflections, emissive blocks as lights, bloom and grading. It is another effect set over the same glTF scenes, with the faithful look as the default.
- Status: not started.

### Mods not compiled into the player

- Build-time mods (`mods/ui`, `mods/hdr`) are Dart packages compiled into the player. Every build carries the code of all of them, and a change to one needs a new build; the game folder's pointer only turns a compiled-in mod on or off (owner, 2026-12-02: "definitely a problem", no good solution known yet). Candidates: more of a mod's work in the runtime tier, a mod compiled against a stable player API and loaded as its own isolate group, a plugin boundary in prismarine.
- Status: not started, no approach chosen. The screens of mods that players add come first and show how much Dart the build-time mods still need.

## Performance

### A stable 120 fps on the RTX

- A stable 120 fps at 3840 × 2160 on the workstation's RTX 4060 Ti (owner, 2026-12-16), with the budgets of [perf](../areas/perf.md).
- Status: near. The owner sees about 120 fps most of the time in 0.5.2 (2026-12-21). The remaining stalls are in perf.md's open items. GPU occlusion culling has a draft spec (state.md "Next").

### Audio pools

- A slice's sounds cooked into pools. A scene's audio then loads in a few large reads.
- Status: not started.

### The Mac (parked)

- Every scene at 60 fps on the reference Mac (M2 Pro), measured per scene on a quiet machine.
- Status: parked by the owner (2026-12-16) until the RTX target is met.

## Far future

### Editor

- An editor for chores and gameplay with good UX; every format readable, editable and writable back; all assets editable, Enlighten's data included (owner, 2026-11-07); edited Lua checked for equivalence with differential traces against the original.
- Status: not started.
