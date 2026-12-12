# Formats: traced facts about the game's files and exe

This directory holds reference facts about Minecraft: Story Mode's shipped files and executables, each with a source tag.
How our code uses a fact belongs in `docs/areas/`; the story of how a fact was found belongs in git.

## Tag legend

Every fact carries a tag, at the end of its sentence or on the heading of the section it covers.
A sentence may carry several tags, one per bracket: `[EXE 0x655f90] [ORACLE ep101 adv_forestTreehouse]`.

| tag | meaning |
|---|---|
| `[EXE 0x6df620]` | traced in S1's `GameApp.exe` (x86 virtual address, see below); several addresses are listed with commas, ranges with `–` |
| `[EXE <module> 0x…]` | traced in another S1 module, such as `[EXE fmodstudio.dll 0x…]` |
| `[EXE]` | traced in S1's exe, address not recorded |
| `[EXE2 0x1401e24e0]` | traced in S2's `Minecraft2.exe` (x64 virtual address) |
| `[ORACLE <scenario>]` | observed in the running S1 exe through the harness; the scenario names the episode and scene, chore or moment (`[ORACLE ep108 adv_arenaFinal]`) |
| `[ORACLE2 <scenario>]` | observed in the running S2 exe through the harness |
| `[ORACLE fmod]` | measured with the game's own FMOD 1.06.02 libraries (`fmod.dll`, `fmodstudio.dll`) |
| `[ORACLE fmod109]` | measured with S2's own FMOD 1.09.04 libraries (`fmod64.dll`, `fmodstudio64.dll`), the render oracle of `research/2026-11-03/s2e1` |
| `[EXE2 <module> 0x…]` | traced in another S2 module, such as `[EXE2 fmod64.dll 0x…]` (x64, preferred base 0x180000000) |
| `[LOCAL]`, `[LOCAL <what>]` | verified on our copy of the game's data, by a round trip, a sweep, a test or a script; `<what>` names the file, test or tool |
| `[SRC <name>]` | from a named community tool or published source (reference only) |
| `[FOOTAGE <what>]` | seen in public footage of the shipped game; footage is evidence only for the branch it shows |
| `[INF]` | inferred, not yet traced: an open item |

Tags carry no dates, run ids, agent names or evidence paths.
Evidence (oracle frames, side-by-sides, logs) stays in the local evidence directories and is cited by scenario only.

## Address bases

- S1 `GameApp.exe` (GOG, build "101 2015-RC 2016.05.17") is a 32-bit PE loaded at its preferred base 0x400000; the oracle runs a copy with ASLR turned off, so `[EXE]` addresses are the virtual addresses a disassembler shows. [LOCAL]
- S2 `Minecraft2.exe` (GOG, FileVersion 2017.6.29.321, MSVC 2015 x64) is a PE32+ loaded at its preferred base 0x140000000 under Wine (DYNAMIC_BASE is ignored there), so `[EXE2]` addresses are its run-time addresses. [LOCAL]
- An address in square brackets inside a sentence, such as `[0xdd3ce8]`, is a global variable read at that address.
- Code names no exe addresses; it cites the formats file and section, and the address is found here.

## Headline facts

- S1 ships 175 `.ttarch2` archives and 155 `.lua` files in `Archives/` (about 5.9 GB); S2 ships 221 and 196 (about 6.7 GB). [LOCAL]
- Archives are ECTT, ZCTT or NCTT containers of 64 KiB raw-deflate chunks; ECTT chunks use Telltale's modified Blowfish with little-endian words; see [telltale/archives.md](telltale/archives.md). [LOCAL]
- S2 ships `oo2core_5_win64.dll` and `Minecraft2.exe` imports it, but no shipped archive uses Oodle compression. [LOCAL]
- A file's name hash is the CRC-64/ECMA-182 of its lowercased name; TTA4 tables are sorted by hash. [LOCAL]
- Resource descriptors decrypt to plain Lua source; in-archive scripts are Lua 5.2 bytecode with 4-byte float numbers. [LOCAL]
- Meta files are MSV5 in S1 and MSV6 in S2, with the same 20-byte header and a (typeCrc64, versionCrc32) class table. [LOCAL]
- `.wav` files are FSB5 (S1 MPEG, S2 Vorbis); `.bank` files are FMOD Studio banks from FMOD 1.06 (S1) and 1.09 (S2). [LOCAL]
- S1 and S2 use different mesh formats (S1 D3DMesh mVersion 18, S2 mVersion 45); both compressed skeletal-animation codecs were traced in the exes. [LOCAL] [EXE] [EXE2]

## Layout

- `telltale/` — the Telltale formats and S1's exe behaviour (shared with S2 where a file says so):
  - [archives.md](telltale/archives.md) — `.ttarch2`, MetaStream, extensions and root classes, shared serialization rules, event stores, symbol sources;
  - [lua.md](telltale/lua.md), [lua-runtime.md](telltale/lua-runtime.md), [lua-api.md](telltale/lua-api.md), [resdesc.md](telltale/resdesc.md) — encrypted Lua, the exe's Lua VM, the script API surface, resource descriptors and the episode boot;
  - [scene.md](telltale/scene.md), [dlg.md](telltale/dlg.md), [chore.md](telltale/chore.md) (with [chore-values.md](telltale/chore-values.md) and [chore-mixing.md](telltale/chore-mixing.md)) — the narrative and logic classes;
  - [dialog-runtime.md](telltale/dialog-runtime.md) and [dialog-choices.md](telltale/dialog-choices.md) — the exe's dialog executor, its choices, evaluation runs and ids;
  - `engine-api/` — the engine under the game's Lua: [frame](telltale/engine-api/frame.md), [properties](telltale/engine-api/properties.md), [agents](telltale/engine-api/agents.md), [scenes](telltale/engine-api/scenes.md), [saves](telltale/engine-api/saves.md), [walking](telltale/engine-api/walking.md), [combat](telltale/engine-api/combat.md), [dialog](telltale/engine-api/dialog.md), [input](telltale/engine-api/input.md);
  - `visual/` — meshes, textures, animation and how the exe draws them: [frame](telltale/visual/frame.md), [meshes](telltale/visual/meshes.md), [textures](telltale/visual/textures.md), [animation](telltale/visual/animation.md), [shading](telltale/visual/shading.md), [shadows](telltale/visual/shadows.md), [materials](telltale/visual/materials.md), [post](telltale/visual/post.md), [particles](telltale/visual/particles.md), [text](telltale/visual/text.md);
  - [presentation.md](telltale/presentation.md) — the cards, credits and end of episode: which presentation UI scenes each season opens and what animates them;
  - [pause-menu.md](telltale/pause-menu.md) — the pause menu in play: how it opens and closes, its buttons, the settings pages, the prefs each row writes and the Apply and Restore of changed settings;
  - [audio.md](telltale/audio.md), [sound-runtime.md](telltale/sound-runtime.md), [fmod-bank.md](telltale/fmod-bank.md), [fmod-runtime.md](telltale/fmod-runtime.md) — banks, voice, Telltale's sound runtime and FMOD's event model.
- `s2/` — S2-only systems: [exe.md](s2/exe.md) (`Minecraft2.exe`'s loop, tick and harness hooks), [enlighten.md](s2/enlighten.md) (the `.enl` files and the exe's per-frame GI), [materials.md](s2/materials.md) (`T3MaterialData` and its compiled tables), [shaders.md](s2/shaders.md) (the effect packs, programs and parameters), [lighting.md](s2/lighting.md) (lightmaps, the light environment, shadows, probes, volumes), [frame.md](s2/frame.md) (the passes of a frame), [data-files.md](s2/data-files.md) (class-version fixes, `.dss`, `.llm`, preload packages), [dialog.md](s2/dialog.md) (the CancelChoices and StoryBoard nodes), [lua.md](s2/lua.md) (its Lua build, UCRT text and float maths), [bindings.md](s2/bindings.md) (the engine functions the port lacks, traced and ordered), [chores.md](s2/chores.md) (float controller time, chore-sound starts, the new style idles), [overlays.md](s2/overlays.md) (the save indicator and the loading screen), [episodes.md](s2/episodes.md) (each episode's path, the keys later scenes and episodes read, its new systems and the exe's run-to-run timing).
- `port/` — our own formats: [slice.md](port/slice.md), [flow.md](port/flow.md), [route.md](port/route.md), [snapshot.md](port/snapshot.md), [corpus.md](port/corpus.md), [dumps.md](port/dumps.md), [branches.md](port/branches.md).

## Writing here

- One topic per file, at most 40 KB; a heading per structure or behaviour.
- One sentence per line; every fact tagged.
- No dates, run ids, agent or branch names, evidence paths, quotes or notes about our port's history.
- Facts about how our code reproduces a behaviour go in the area file, which links here.
- Before committing an edit here, run `dart tools/lint/formats_facts.dart`: it fails when an address or constant disappears or the number of oracle facts drops.
