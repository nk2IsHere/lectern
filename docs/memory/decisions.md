---
name: decisions
description: Product and technical decisions in force for mcsm, one short paragraph each with its date and spec; superseded ones are deleted
type: project
---

# Decisions

Each entry is in force; a superseded decision is rewritten or removed, never struck through.
Specs live in `docs/superpowers/specs/`.

## Product

- **Faithful reverse engineering of both seasons (2026-10-09).** Minecraft: Story Mode S1 and S2 are ported to our own engine on Flutter GPU, built on prismarine.
  Telltale's formats are repacked into open, editable formats; our harness runs the game over our own scene/choice flow format, produced from the original data, never written by hand.
  Nothing is simplified away; when fidelity and convenience conflict, fidelity wins.
- **Desktop first (2026-10-09).** macOS, Windows and Linux first; mobile and web later without reworking the converted formats or the runtime core.
  Native libraries sit behind interfaces with a portable path; audio stays streamable; episode data stays split per episode.
- **The port is faithful by default (2026-10-23, 2026-11-02).** Shipped-game behaviour stays as the exe has it, proven with exe evidence.
  Each such finding gets a public quirk note in `docs/quirks/` (what the original does, evidence, a patch idea); the owner's own wishes live in a private wishlist.
  Patches are built later as optional mods.
- **Offline (2026-10-27, 2026-11-02).** `PlatformIsConnectedToInternet` is false: the offline popup shows at episode ends, with no DNS check.
  S2's online features (Crowd Play/TellNet, streamed Extras videos, accounts) are left out and their menu entries hidden.
  Our own stats and cross-play servers are a possible later mod.
- **S1's episode art (2026-12-01, the owner).** S1's episodes show pictures that `apps/mcsm_player/tool/episode_art/` renders in layers from S1's episode menu scene, `ui_diorama`, and grades in S2's key art look: dark surroundings in the scene's hue, bright sharp characters, a vignette, a smooth line of 1.5 pixels at 1080 lines (2 pixels on the 640 by 360 cards) outside the characters and their mobs in a light colour of each scene's hue, props in front drawn over the characters and the line, no parallax. The pictures are ours and live in the UI mod, `mods/ui/s1/textures/`; no parallax for either season.
  The characters stand right of the page's title and text with head room for a 2560 by 1048 window; the pictures are in git in the UI mod (`mods/ui/s1/textures/`).
- **Male Jesse by default.** Slices mount the male-Jesse sets unless `--jesse` says otherwise; the shipped debug menu's default is female.
- **S2 roadmap (2026-11-02, [roadmap](../superpowers/specs/2026-11-02-s2-roadmap-proposal.md)).** Enlighten's runtime GI is reimplemented from Minecraft2.exe, not baked.
  S1 → S2 choices follow both exe paths: Continue imports our own S1 save store, New uses the shipped `generatedLog20x` presets.
  Jesse gets the full 12-look picker (the first slice uses the default look).
  The first slice is `adv_orderHallTreasureRoom201` from `cs_Enter` to its first timed choice, then the recap.
  S2's look is an exact trace of its SM5 shaders and post (HBAO, Bokeh DOF), as S1's.
  Acceptance per slice is the D1 standard.
- **S2's look (2026-11-03, [design](../superpowers/specs/2026-11-03-s2d-look-design.md)).** S2's SM5 shaders are translated from the shipped bytecode by our own Dart translator at slice time, compiled by the patched engine's own impellerc (`PRISMARINE_IMPELLERC`) on the slicing machine; the Flutter SDK's impellerc refuses them.
  Bundles ship with spirv-opt on and Metal's default math, keeping only preserved invariance: neither the optimiser, safe math nor Vulkan float controls changed a pixel or cost time in the backend checks.
  The engine is patched for what S2's frame needs (texture arrays, 3D and buffer textures, formats, a larger uniform limit, compute) on Metal and Vulkan; S2 requires Metal or Vulkan, S1 keeps GLES.
  Graphics quality follows the exe's own prefs, which the player exposes (below).
- **Graphics in native, editable formats (2026-11-04, owner).** Every game material, the graphics pipeline, its shaders and the visual assets stay in the engine's native or a standard, editable form (glTF scenes, meshes and materials with extensions, standard images, readable GLSL effects), not as mirrors of the exe's tables or compiled blobs, so looks can be edited and replaced (a Vibrant Visuals mod among them, [goals](goals.md)).
  The exe's layouts and the translated DXBC stay only as the test oracle; S2's current exe-table frame plan and DXBC bundles are a stepping stone to be replaced ([goals](goals.md) "One set of shaders for both seasons").
  Our own formats stay where no standard exists (flows, chores, routes, snapshots).
  Around graphics, no custom data stays (owner, 2026-11-07): geometry and materials in glTF, shaders and parameter layouts in GLSL, a glTF extension only for values no standard has a field for.
- **Quality settings exposed and tuned for high resolutions (2026-11-12, owner).** The exe's render settings (HBAO resolution and quality, depth of field and bokeh quality, glow, shadow resolution, …) are the player's graphics options, and their defaults follow the render size: at the exe's own sizes they are the exe's desktop values (the look the captures match), at high resolutions lower notches where the measured GPU cost buys little visible difference. The exact-picture checks run at the exe's defaults.
  The ambient occlusion worked out at half the view's size from 1,800 lines up stays the default (the owner, 2026-11-19).
  A render scale is one of the options (the owner, 2026-11-19, [design](../superpowers/specs/2026-11-19-render-scale-design.md)): the 3D view worked out at a share of its size and scaled up under the UI, which keeps the window's pixels; its default is 100 %.
  Depth of field's default stays the exe's Medium at every size (the owner, 2026-11-23): Low drew distant detail blocky; it costs ~1–3 ms of GPU at 3600 × 2074.
  Frame pacing is on by default (`--pace=auto`, the owner, 2026-11-23): a scene that cannot hold the display's rate plays at a steady half of it.
- **Quality-of-life deviations are options, off by default (2026-11-23, owner).** Where a friendlier behaviour departs from the exe (first case: S2's reticle keeping its selection in the gap between two shown verbs, Ep201's slime-dive choice), the exe's behaviour ships and the friendlier one is a player option, off by default.
- **Anti-aliasing is standard SMAA 1x (2026-10-19).** Picked by the game's `FX anti-aliasing` pref and Render Quality, after tone mapping and glow, before UI; not frame-matched to the exe.
  This covers anti-aliasing only.
- **Render Quality stays a hidden pref (2026-10-18).** S1 has no menu entry for it; the F1 panel and `--render-quality` set it, it persists with the game's prefs, and only its DOF switches are applied; the level-1 frame is not ported.
- **Controllers (2026-10-24).** Only the game-facing side is ported (the exe's pad poll and joystick bindings, pad mode by S1's own Lua).
  Devices are read through SDL3, every pad by position and treated as an Xbox pad (PlayStation/Switch glyphs are a mod).
  The launcher has an input-device dropdown.

## Architecture

- **Pure-Dart readers and converters (2026-10-09, 2026-10-10).** `packages/telltale` (no Flutter, no FFI, `dart:io` at the edges) reads the game; `packages/mcsm_convert` and `tools/mcsm` convert and slice.
  Python is for research and oracle tooling only, never in the product.
- **Converted formats (2026-10-10, [design](../superpowers/specs/2026-10-10-slice-converters-design.md)).** Meshes and rigs are glTF 2.0 (`.glb`) with PNG textures; one `.fscene` per Telltale scene; logic and narrative data (props, chores, dlog, landb, wbox) are a lossless typed JSON mirror; skeletal animation becomes glTF clips per (animation, skeleton); banks become our own event JSON plus Ogg samples and voice mp3 (S1) or ogg (S2); output goes to `$MCSM_DATA/converted/<season>/`.
- **Prior art is reference only (2026-10-09).** TelltaleToolLib, Telltale Editor, ttarchext, TTG Tools and published notes are read and cited, never vendored or translated; keys and constants are facts.
- **Game logic on our own Lua (2026-10-12, [design](../superpowers/specs/2026-10-12-sp4-logic-flow-design.md)).** Every piece of game Lua runs on the pure-Dart VM of prismarine's `prismarine_lua`, configured by `mcsm_lua` with GameApp.exe's behaviour (float32 numbers, exe patches, script threads).
  Lua text is compiled by stock Lua 5.2.3, configured like the exe, through the float32 build of prismarine's `prismarine_lua_native`.
  Scripts are stored as the decrypted shipped bytecode, with unluac's decompiled view beside them; `.lua` source also loads.
  The Telltale engine API is implemented in Dart; game logic is never hand-ported.
- **Dialogs as flow (2026-10-12).** Each dlog converts node for node into our flow format (ids, names, user props and links kept); `mcsm_flow` reproduces the exe's dialog executor.
- **Saves (2026-10-14, [design](../superpowers/specs/2026-10-14-save-load-design.md)).** The game's own saves write our JSON store; debug saves are a checkpoint plus an exact replay.
- **State snapshots (2026-10-28, [design](../superpowers/specs/2026-10-29-state-snapshots-design.md)).** The sim's whole state is written at scene opens (at most one per 20 s) and every 180 s, pruned to the last 600 s plus one per 300 s before; a snapshot belongs to its route by hash, with no build id.
  Real-time snapshots come from a shadow process replaying the recording.
  The shadow is a development tool that costs memory to run (owner, 2026-11-22): a second game of its own, ~0.8 GB resident, which on a 16 GB Mac in swap lengthens cut and scene-switch holds ([perf](../areas/perf.md)); development play keeps it, playable builds don't run it.
- **One heap, single writers (2026-10-21).** The sim runs on its own isolate in the player's process.
  No second engine, process or isolate group for the sim and no new serialization boundaries; separation comes from one writer per per-frame structure, zero-copy ownership hand-overs at frame boundaries and cache-line separation.
- **Retained frame state (2026-11-14, the owner, [design](../superpowers/specs/2026-11-14-retained-frame-state-design.md)).** Each isolate keeps the state it owns per scope (an agent's chore layers, a pass, a draw's bindings) and changes it in place each frame; only changes cross isolates, as flat bytes; snapshots and saves copy when taken.
  The target is about 50 MB/s of allocation in release on the playtest route (lower welcome); per-frame immutable rebuilds were never a decision.
- **Holds and crowd shots (2026-11-29, the owner, from the Ep201 hitch notes; [perf](../areas/perf.md)).** The mark that a hold's compaction needs starts when the shown scene's master cut chore nears its end, so it is done by the switch; other switches keep the mark in the hold. A hold compacts once, after the scenes added in it are set up, so it hands back no pages the next add takes again. Characters hidden in a scene have their draws built and recorded and their targets made at the scene's hold, so a crowd shot's first frame reuses them; behind a free-memory check, like every speed-up that costs memory. Building and recording the hidden characters' draws ahead may change the plans' bytes (skin buffer offsets), as long as the picture stays the same: checked by captures, not plan digests (owner, 2026-11-30). The engine fix that keeps an early mark through the VM's own finalize is prepared now as an engine patch; the owner publishes its release.
- **Code in mods, two tiers (2026-11-30, the owner).** A shipped Flutter app runs AOT code and loads no new Dart. Build-time mods (ours and official ones, such as `mods/ui`) carry Dart packages that `prismarine build` compiles into the app, so changing them means a new build. Runtime mods, which a player drops in, carry no compiled code: their logic is Lua in the game's sandboxed, deterministic VM (recorded like the game's own), their screens are Remote Flutter Widgets files (`rfw`) bound to the UI model, and their assets are overlay files, shaders as bundles precompiled by our tool. No Dart interpreter, no WebAssembly modules, no native plugins. Our UI screens stay driven by the UI model and plain data, so `rfw` files can replace or extend them later.
- **Extensions register, the game doesn't grow (2026-11-30, the owner).** `mcsm_game` offers extension points instead of holding a mod's code: an extension registers its Lua globals and functions when a Lua state is made (in a fixed order, so object ids and replays stay as they are), its state with a snapshot codec under its own id and version, a read-only hook after each tick, its part of the frame message to the UI isolate, its route event kind, and its screens with the player's UI layer. The UI mod's Dart (PrismUI, its state, the bindings, the scene mirror and the screens) moves out of `mcsm_game` into a package of the mod, a build-time mod that registers at start, so the mod is self-contained. The game's own APIs and formats can move onto the same registry over time. A mod's `metadata.yml` names the packages its code depends on under `packages:` (its own package and the game package whose extension points it uses), not single files; `mcsm game mods --check` asks for a look when a commit touches one of them.
- **Offline at the end of an episode, for now (2026-11-30, the owner).** Both exes take the online branch at an episode's end (S2: "Refresh to download the latest choices"; S1: the stats over the cube); the port takes the offline one and keeps it until the owner decides otherwise (runtime.md open items).
- **Native code is Rust (2026-10-16, 2026-10-17).** New native code is Rust built by our own Dart build hooks through `prismarine_cargo`; vendored stock Lua, minimp3 and stb_vorbis stay C behind thin Rust wrappers; platform shells stay platform-native (the runners).
  No allocator of our own: the audio render is allocation-free by design, everything else uses the system allocator.
- **Libraries for infrastructure (2026-10-16).** Device output (`cpal`), queues (`crossbeam-queue`, `rtrb`), deferred drops (`basedrop`), pads (SDL3 via the `sdl3` crate) and similar come from established crates; libraries on a fidelity path must be bit-identical.
- **Portable float (2026-10-17).** The reference for transcendental maths is the Rust `libm` crate 0.2.16 and its line-for-line Dart port `prismarine_math/lib/libm.dart` (prismarine); vendored C builds without fused multiply-adds.
  Audio, the sim, the look, Lua and the renderer compute the same bits on every OS and architecture.
- **Audio mix in Rust, Dart as reference (2026-10-16).** The real-time mix renders in the native mixer in the device callback; the Dart engine in `mcsm_audio` stays the bit-identical reference (`--mixer=dart`).
- **Middleware numerics within tolerance (2026-11-02).** Enlighten and similar SDKs are modelled with ordinary IEEE float maths and accepted within a tolerance against the oracle, not emulated instruction by instruction.
- **Season as a parameter (2026-11-02).** The install picks the season (`GameProfile`), the slicer's traced tables come from `SliceSeason`, the runtime's from `GameSeason` (by the slice manifest's `season`).

## Engine and rendering

- **No flutter_scene (2026-11-23, the owner).** The player draws through prismarine's renderer; prismarine's `prismarine_scene` gives the scene helpers (the screen copy, the shader-bundle build hook, the engine's backend). The vendored flutter_scene is gone; the engine GLSL that S1's programs include is in `mcsm_look_scene/shaders/scene/`, and `package:scene` stays as the `.fscene` document model.
- **Patched Flutter engine by default (2026-10-17).** `prismarine run` builds the player on our patched engine (prismarine's `third_party/flutter_engine`), the release of the player's `prismarine.yaml`; `--stock` builds on Flutter's own, and for the remaining scripts `.env` `MCSM_LOCAL_ENGINE=off` does.
  Built engines are published as release assets on prismarine's private repo (`$PRISMARINE_ENGINE_REPO`, from prismarine1 on; the older ones on `$MCSM_ENGINE_REPO`); prismarine's `third_party/flutter_engine/RELEASE` gives the current one.
  Universal macOS apps are made only by `prismarine build macos --universal`.
- **Engine releases come in batches (2026-11-11, the owner).** An engine change found along the way is recorded in [engine](../areas/engine.md) "Open items" and gathered; the owner then has the whole batch built and released at once. The first such batch (2026-11-11, the owner's go) holds every engine change our own renderer needs: the binding resend, leaf indirect draws, sRGB views, vertex stages without inputs, pixel-stage storage and unsigned texel buffers on Metal, more bindings per draw (Vulkan's `kMaxBindings` is 32), and the FramebufferBlend validation errors.
- **Vulkan on Windows and Linux (2026-10-26, [design](../superpowers/specs/2026-10-26-mcsm8-vulkan-desktop-design.md)).** Impeller runs on Vulkan where a device works, GLES stays the fallback (`MCSM_RENDERER=gles`); macOS stays on Metal.
  Our own renderer drops GLES (the owner, 2026-11-11): Metal and Vulkan only. With S1 on it (2026-11-13) the player refuses a GLES device and the old flutter_scene look is gone; the engine's own GLES fallback stays, unsupported: here be dragons (the owner, 2026-11-13) ([design](../superpowers/specs/2026-11-11-own-renderer-design.md)).
- **Native resolution (2026-10-20).** 3D renders at the window's native resolution; a GPU-bound pass is waste to find and cut, not a setting to trade away.
- **The same picture, our own way (2026-11-11, the owner).** Rendering fidelity is the picture: S2's (and S1's) frames must look as the exe's do, but how we draw them is ours to choose. Passes, draw order, batching, merging, instancing, retained or indirect command buffers and caching may differ from the exe's renderer whenever the result is the same picture (byte-identical, or within the S2 compare tolerance where float order differs); the exe's renderer is the reference for what to draw, not a procedure to replay step by step. Game state, timing and logic stay as the exe has them.
- **One G-buffer pass, instancing where it pays (2026-10-25, [design](../superpowers/specs/2026-10-27-perf3-gbuffer-instancing-design.md)).** Solid geometry is drawn twice as in the exe (G-buffer, then the main passes), on every backend; under the decision above that is today's choice, not a requirement.
  Instanced draws exist for every pass with frames byte-identical; only the shadow maps' instancing is on by default, because the others measured slower on our engine.
- **S2 scene adds on a fixed frame (2026-11-10, the owner).** A background scene add (`Game_PreloadAndAddScene`) still completes in the tick after its request, as routes replay it; the reads it needs (mesh heads, materials) start ahead of the request, so the hold left is the add's own tick and stays small.
  Completing an add at a load-dependent frame, as the exe does, would need routes to record that frame; it is deferred, to be decided with the loading screen's wall clock.
- **S2 motion blur at the player's frame rate (2026-11-09, the owner).** S2's FX_MotionBlur runs at the player's own step (about 60 fps), so fast pans blur less than in the exe's 1/30 s frames, as the exe's shader does at that rate ([frame](../formats/s2/frame.md) "Which post passes run"); the port does not emulate a 1/30 s blur.

- **S2's remakes are checked against the exe (2026-11-25).** A slice of S2 remade by today's slicer (the game tree's `mcsm game`) replaces its live slice only after capture sets compare remake, live slice and Minecraft2.exe and the remake is at least as close to the exe; the treasure room first, then one episode ([player as app](../superpowers/specs/2026-11-25-player-as-app.md)).

- **One draw path: the plain one goes once S1 draws pulled (2026-11-26).** S1 draws today on the plain path (a draw plan per frame, each mesh's buffers bound per draw); S2 on the pulled path (each scene's geometry in pools and its textures in arrays, fetched by the programs). Once S1's pulled data is cooked at a sane size and S1 draws pulled, the plain path, its programs (`cooked/shaders` in S1's episodes) and its builder go; one path remains ([plan](../superpowers/specs/2026-11-24-prismarine-project-plan.md) track B).
- **Converted files stay whole (2026-11-26).** A converted file keeps what it bakes in from a second source: a clip its skeleton's joints and bone adjustments, a mesh its textures' sampler state, an S2 mouth mesh its props' material handles. Each file then opens and edits on its own in a glTF tool; joining two files at load would leave each incomplete there. Such a file keeps a version per episode where the second source differs (about 2,500 paths over both seasons; the game-tree spec, "Open").
- **S1's textures are decoded by the GPU (2026-11-25).** S1's BC1 and BC3 textures go to the GPU as stored and are decoded there, as GameApp.exe's were, in place of our CPU decoder's RGBA8; D1 moved by rounding and was taken again ([S1 cook](../superpowers/specs/2026-11-24-s1-cook.md) "Open").

- **Streaming at switches (2026-12-01, the owner, [design](../superpowers/specs/2026-12-01-streaming-design.md)).** In-episode switches read ahead from the game's own preload schedule; continue, snapshot restore and an episode's start keep S2's loading screen, aimed at 1–2 s. Read-ahead may grow the footprint by about 1 GB while memory is to spare (60 s ahead with room, 15 s when short, none at critical). The switch hold's compaction is skipped while memory is fine and kept on machines short of it until an incremental compaction replaces it. Parsing leaves the UI isolate through a separate Dart isolate group (its own heap and GC, the same Dart parsers), started from the app's own AOT snapshot by `Isolate.spawnUri` with a `file:` URI, which stock Flutter AOT already supports (no engine patch), not through native parsers (the owner, 2026-12-01: "its a good patch for flutter").
- **HDR output (2026-12-01, the owner, [design](../superpowers/specs/2026-12-01-hdr-output-design.md)).** Off by default, an option in the Display tab; SDR stays the exe's picture exactly. In HDR, additive and emissive particles are lifted to sit with their light sources (ours, no exe basis), and S1's light may bleed a few pixels past bright edges through its depth of field and edge smoothing (the owner, 2026-12-01). HDR support is a mod (`mods/hdr/`, a build-time Dart package registering through the extension registry; the core keeps only generic hooks that do nothing without it) (the owner, 2026-12-01). On macOS paper white follows the system's SDR level. macOS, Windows and Linux in this round. Checked on the Mac's display and the workstation's monitor.
- **One engine release for the next patches (2026-12-01, the owner).** The incremental compaction, HDR's surface and swapchain patches and the early-mark fix go out together; we prepare and pack them, the owner publishes.

## Process

- **Main only (2026-10-20).** One long-lived branch; agents branch from it and land by cherry-pick, gate and fast-forward.
- **The oracle's tools are private (2026-11-24).** The harnesses, the Wine and VM scripts and the exe data files of the oracle are in the private repository (`private/oracle`); they stay scripts where they are scripts.
- **Wine oracle first (2026-10-29).** Exe questions go to the Wine oracle on the workstation; the Windows VMs stay paused for what Wine can't answer (WARP-exact pixels, Windows-only behaviour, the first wall-clock seconds after a scene start); VM 1 is out of service and not repaired.
- **CI paused (2026-10-21).** GitHub Actions workflows stay disabled until the owner says the minutes are back; landings rely on the local gate.
- **Restructure (2026-11-02, [design](../superpowers/specs/2026-11-02-restructure-design.md)).** The GitHub repo is private now and a later public repo will be a snapshot of it, with no history rewrite.
  Private material (machine setup, accounts, the owner's notes and wishes, gate scripts, archived plans, reports and research) lives in a separate private repo at the gitignored `private/`.
  Our files have a hard limit of 1,000 lines and a soft one of 500.
  Public code names no exe addresses; they live in `docs/formats/`.
  Quotes are dropped from public docs.
  Non-verbatim refactors (GameSession state, `runSlice`/`SliceWalk.walk`, probe and check tools, the realtime tick) are approved, each landing with corpus same, D1 byte-identical and tests green.
  Cleanliness never costs performance: restructures of hot paths (sim tick, chore engine, look, mixer render) are measured before and after, add no per-frame allocation or hot-path indirection, and keep code together where a split would cost time.
  The exe harness reads its hook addresses from a per-exe data file, so no code is exempt from the no-address rule.
  `.claude/` is gitignored.
