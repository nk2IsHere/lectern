---
name: goals
description: Open goals for mcsm in the owner's order — mods first (mods that players add, fixes of the original games, the choice flowchart, smooth transitions, Vibrant Visuals, mods not compiled in), then the rest of performance (a stable 120 fps on the RTX, audio pools; the Mac parked); the editor far off
type: project
---

# Goals

Open goals with the status of each, in the owner's order (2026-12-21): mods, then the rest of performance. Work in flight is in [state.md](state.md).
Done goals leave this page: their results are in the area docs and their choices in [decisions.md](decisions.md). Production grade is done, and its open checks are in state.md "Next".

## Mods

### Mods that players add

- A player adds a mod to the shipped app without a build ([decisions](decisions.md) "Code in mods, two tiers"): its Lua over PrismUI and the game's API, its screens as `rfw` files bound to the UI model, its assets and precompiled shader bundles as overlay files.
- Status: built and on main, not released. A mod is a zip or a folder that the Mods page in Settings adds, switches, orders and removes. It holds Lua, `rfw` screens, options, texture packs and declarations ([guide](../modding.md), [design](../superpowers/specs/2026-12-21-player-mods-design.md)). The release waits for the owner's own try of the page.
- Missing: the tool for shader bundles.

### Mods that change the player

- A mod changes Lectern itself: the drawn camera and the look, keys and the game's speed, the main menu's pages and our own screens, saves and episode starts (owner, 2026-12-22). Lua comes first, as a `player.lua` with a Player API ([design](../superpowers/specs/2026-12-22-player-scripts-design.md)).
- Status: built and on main, not released, with a [guide](../modding.md) and an example mod.
- Beside it an experiment with Dart modules loaded into the released app gives the numbers for "Mods not compiled into the player".

### Fixes of the original games (a mod)

- The mod Original Game Fixes comes with Lectern, is on by default and has one switch (owner, 2026-12-27: "we fix it", of
  the Nether train that stands across its elevator in the shipped game too). It takes up every fault of the
  [quirks](../quirks/README.md) and of the owner's wishlist that a player sees or hears: jumps and snaps, lines and sounds
  that are cut or missing, controls and labels, drawing. With it off, and in every comparison with the exe, the game is the shipped one.
- Story, new lines and new gameplay are not in it. The owner decides on each of those.
- Status: built, on main and in no release. The pages of the quirks say which faults it corrects and why it leaves the
  others. Open: the portal network's missing shot in Ep107, which needs a new conversion, and the poses that step without
  a cut.

### A choice flowchart per episode (a mod)

- In the style of Detroit: Become Human's (owner, 2026-11-20; a mod, owner 2026-12-02): the choices taken, the branches that they open and the scene and cutscene variants of each. It starts after the first release of the system above (owner, 2026-12-22).
- The owner picked the mockup of one wide chart (2026-12-22). It also shows the later episodes that ask for a choice (owner, 2026-12-22).
- Status: built as the mod `mods/flowchart` for all 13 episodes ([design](../superpowers/specs/2026-12-22-story-mods-design.md)),
  comes with Lectern (owner, 2026-12-28: the example becomes a proper mod). A choice plays again from the last save before
  it, in a copy of the playthrough. Scene and cutscene variants without a choice are not in it.

### A dialog log worth reading (a mod)

- The last lines of dialog from the pause menu, with a design of its own like the flowchart's (owner, 2026-12-22): "we will really need to work on ui of flowcharts and dialog logs". The owner picked the mockup of a transcript with the choices in it (2026-12-22).
- Status: built as the mod `mods/dialog_log`, comes with Lectern (owner, 2026-12-28). It keeps its lines after Lectern
  ends and opens with a key. Open: a line that plays its voice again.

### Smooth transitions (a mod)

- An opt-in mod that eases the shipped game's snaps at cuts and chore hand-overs at presentation only. The sim stays exact.
- Status: a first try (2026-12-28) eased poses over 0.2 s. It held in the headless session and showed twisted poses in the
  player, so it was taken out. Most changes of a pose are at frames that the game holds, thus nobody sees them. About 30
  moments in view are left in an episode such as Ep106.

### A Vibrant Visuals look (a mod)

- An opt-in look modelled on Minecraft's [Vibrant Visuals](https://minecraft.wiki/w/Vibrant_Visuals) (owner, 2026-11-04): physically based materials, sun and moon light with shadows, volumetric fog and light shafts, water reflections, emissive blocks as lights, bloom and grading. It is another effect set over the same glTF scenes, with the faithful look as the default.
- Everything in the look steps by the texels of the blocks, on characters too (owner, 2026-12-22): shadows, highlights, caustics and light on faces have no soft gradients. Indoor air is clear. Black stays dark and bluish.
- Status: built as the mod `mods/vibrant`, off by default
  ([design](../superpowers/specs/2026-12-22-vibrant-visuals-design.md),
  [moods and bounce light](../superpowers/specs/2026-12-22-vibrant-moods-and-bounce-design.md),
  [how it works](../areas/look.md)): materials, a sun that a mood can place, blocky shadows, painted skies, air with
  rays, water, caustics, glass, reflections, block lights, bounce light by probes and a grading of its own. All of
  Season Two and nearly all of Season One has moods, the latter with a real sun in the place of its baked light. The owner's
  order of 2026-12-23: the best look first, then speed, the stalls of the first run and presets.
- Missing: a steady 120 fps in the towns above the preset Medium, bounce light that beats the lightmaps in every room, a
  preset picked by the machine's speed and moods from players' mods.

### Mods not compiled into the player

- Build-time mods (`mods/ui`, `mods/hdr`) are Dart packages compiled into the player. Every build carries the code of all of them, and a change to one needs a new build; the game folder's pointer only turns a compiled-in mod on or off (owner, 2026-12-02: "definitely a problem", no good solution known yet). Candidates: more of a mod's work in the runtime tier, a mod compiled against a stable player API and loaded as its own isolate group, a plugin boundary in prismarine.
- Status: an experiment with Dart's dynamic modules is planned in the [design of the player scripts](../superpowers/specs/2026-12-22-player-scripts-design.md). The owner decides with its numbers. The screens of mods that players add come first and show how much Dart the build-time mods still need.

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
