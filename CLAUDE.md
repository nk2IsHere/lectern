# mcsm — Minecraft: Story Mode on flutter_scene

Faithful reverse-engineering port of Minecraft: Story Mode Season 1 and Season 2 (Telltale Tool, delisted) to a custom engine built on [flutter_scene](https://fscene.dev). The original assets are repacked into editable formats native to our engine. The game is run by our own harness over a scene/choice flow format.

## Rules

- `s1/` and `s2/` hold the original GOG installs and are gitignored. Never commit them, or anything extracted or converted from them.
- Format knowledge lives in `docs/formats/` (sourced, tagged [LOCAL]/[SRC]). Update it whenever a format fact is confirmed or corrected.
- Design work goes brainstorm → spec (`docs/superpowers/specs/`) → plan → implementation. Fidelity to the original beats convenience.

## Project memory

Project memory lives in this repo, not in the per-user Claude memory dir. Put each fact in its own file under `docs/memory/` (with frontmatter: `name`, `description`, `type`), add one line for it to the index below, and update an existing file rather than duplicating it.

- [Game files and archives](docs/memory/game-files-and-archives.md): where s1/s2 live, plus headline format facts (crypto, Lua 5.2 float bytecode, MSV5/6, FSB5/FMOD versions)
- [Target engine: flutter_scene](docs/memory/target-engine-flutter-scene.md): formats, animation and audio support, Flutter >= 3.47 requirement
- [Decision: faithful RE + custom flow format](docs/memory/decision-faithful-re-custom-flow-format.md): project purpose and how it constrains conversion and runtime design
- [Decision: desktop first, portable later](docs/memory/decision-desktop-first.md): platform scope and what it means for formats and native libraries
- [Decision: prior art as reference only](docs/memory/decision-prior-art-as-reference.md): learn from community RE tools and keys, write our own code
- [Decision: roadmap + vertical slice](docs/memory/decision-vertical-slice.md): the 5 sub-projects and the build order (unpacker → Ep101 opening slice → widen)
- [Storage: data location](docs/memory/storage-data-location.md): data in the repo's gitignored data/ or .env's MCSM_DATA (package:mcsm_paths, tools/toolchain/env.sh); local Flutter in data/flutter; never hard-code /Volumes paths
- [Decision: pure-Dart telltale library](docs/memory/decision-pure-dart-telltale-lib.md): unpacker/catalog stack choice and the no-Flutter/no-FFI rule
- [Status: unpacker done](docs/memory/status-unpacker-done.md): sub-project 1 built + verified on both seasons; outputs, open questions, next step
- [Proposal: slice converter decisions](docs/superpowers/specs/2026-10-10-slice-converters-proposal.md): unapproved D1–D7 choices for sub-project 2 (glTF+PNG, .fscene, typed-JSON mirror, FMOD, output drive)
- [Feedback: own the tooling](docs/memory/feedback-own-the-tooling.md): research/patches/derived tools live in-repo; merge locally and push to origin (GitHub), no PRs; prefer our own tools over third-party runtimes
- [Feedback: use libraries](docs/memory/feedback-use-libraries.md): general infrastructure (audio I/O, allocators, queues, codecs, platform glue) from established libraries (cpal, rlsf, basedrop, crossbeam…); our own code is for the game's formats and traced behaviour
- [Feedback: autonomy](docs/memory/feedback-autonomy.md): run spec→plan→execute without check-ins; ask only for real product decisions, money/accounts, irreversible or outward actions
- [Feedback: no pkill](docs/memory/feedback-no-pkill.md): never kill mcsm_player by name — the user plays at the same time; stop only your own PID
- [Feedback: agent workflow](docs/memory/feedback-agent-workflow.md): agents build in private mirrors (never data/work/mcsm-head), play.sh builds HEAD, runs unattended+silent, verify rendering in real time, user evidence beats "the exe does the same", commit by pathspec/temp index
- [Feedback: commit own paths](docs/memory/feedback-commit-own-paths.md): `git commit -- <paths>` only; the user stages their own edits in this tree
- [Decision: SP2 converters](docs/memory/decision-sp2-converters.md): approved D1–D7 (glTF+PNG, .fscene per scene, typed-JSON mirror, glTF clips, own FMOD tooling, pure-Dart converters + render proof)
- [Status: SP2a done](docs/memory/status-sp2a.md): lossless S1 narrative reader (25,424/25,425 byte-exact), mcsm json, slice JSON exported
- [Status: SP2b done](docs/memory/status-sp2b.md): every S1 texture/mesh/skeleton converts (PNG, glb, JSON) and validates; bulk meshes are unskinned until the 2d slice driver binds skeletons
- [Status: SP2c done](docs/memory/status-sp2c.md): S1 animations → glTF clips with the traced engine bone rule (R·S·Ts, absolute Q); all 26,083 round-trip + convert; clips need a skeleton (2d binds them)
- [Status: SP2d-1 done](docs/memory/status-sp2d1.md): `mcsm slice` converts a scene's whole closure (rigs, per-skeleton clips, records) + manifest; treehouse 2,545 assets, 879 clips, 0 failed
- [Status: SP2d-2 done](docs/memory/status-sp2d2.md): slice writes scenes/<scene>.fscene (scene 0.4.1) — transforms mirrored to left-handed, rig/mesh prefab instances, telltale.* components; treehouse 3,173 nodes, 0 problems
- [Status: SP2e done](docs/memory/status-sp2e.md): pure-Dart fmod_bank — all S1+S2 voice (mp3/ogg) and bank samples (ogg) remux losslessly, strings bank parsed; slice carries audio + event table
- [Status: SP2g done](docs/memory/status-sp2g.md): bank event model — every S1/S2 bank decoded and rebuilt byte-exact, events resolved to samples (0 problems); slice writes model.json + events.json per bank
- [Status: SP2f done](docs/memory/status-sp2f.md): render proof — apps/render_proof renders the treehouse from disk in flutter_scene (Jesse posed, Telltale camera) to a PNG; build only on the APFS toolchain image
- [Decision: SP3 runtime](docs/memory/decision-sp3-runtime.md): target = treehouse opening to 1st choice; Telltale .fmat shaders; public footage as visual ref; CrossOver bottle (game's FMOD 1.06) as audio oracle
- [Status: SP2h done](docs/memory/status-sp2h.md): slices mount the scene's episode boot (Ep101 = Minecraft101+UI+Menu+JesseMale sets) in the exe's resource-set order; treehouse re-sliced; pre-2h slice counts are stale
- [Status: SP3a done](docs/memory/status-sp3a.md): skeleton bone groups, Common banks via the bank map, audio records, events.json mixer graph + snapshots; all slice event symbols resolve
- [Status: SP3b done](docs/memory/status-sp3b.md): mcsm_chore plays slice chores as the exe (per-agent instancing, nested chores, SetTime, mixers, groups, voice/sound events); cs_treeHouse_1 checks pass
- [Status: SP3c done](docs/memory/status-sp3c.md): mcsm_runtime (runtime API, camera director, D1 driver) + apps/mcsm_player (binding, capture/real-time) play the treehouse opening silently; event log matches chore data
- [Status: SP3d done](docs/memory/status-sp3d.md): mcsm_audio (event player, mixer/DSPs, Telltale bridge) + mcsm_audio_out play D1 with S1's mix; oracle = the game's FMOD 1.06 under CrossOver; audio.wav in capture, audible clock in real time
- [Status: SP3e done](docs/memory/status-sp3e.md): mcsm_look + mcsm_look_scene render D1 in S1's traced shading — lights/SH/probes/composer (3e), per-caster shadow maps + banded specular (3e2); glow/outline/normal maps open
- [Status: SP3f done](docs/memory/status-sp3f.md): D1 plays as the shipped game (master cuts, exe projection, attachments, prop clips, targeted-blocking root motion, base layers, isolate audio); accepted against footage (20/22 frames s = 1.000 ± 0.005) and the event log
- [Status: SP3g done](docs/memory/status-sp3g.md): look-at (solver 0x826c50, runtime targets, nested additive masks), S1's glow pass and toon outline (hulls, 3g-r2), first-depth shadows; D1 still registers at s = 1.000 ± 0.005
- [Decision: native code in Rust](docs/memory/decision-native-rust.md): new native code (the audio mixer first) is Rust built by our own cargo build hooks; our existing C glue (mcsm_audio_out/src, mcsm_luac.c) gets ported; vendored stock Lua/minimp3/stb_vorbis stay C, wrapped from Rust
- [Decision: SP4](docs/memory/decision-sp4.md): dialogs → our flow format + Dart executor; all game Lua on our own pure-Dart Lua 5.2 runtime (float32, exe quirks); source compiled by stock Lua via FFI; scripts stored as shipped bytecode + unluac views (update after SP4a); slice = whole treehouse scene to ForestStage
- [Status: SP4a done](docs/memory/status-sp4a.md): packages/mcsm_lua = Lua 5.2.3 as GameApp.exe builds it (float32, x87 %/tonumber, MSVC CRT text, exe patches, threads, codec); corpus + shipped-code traces match the reference oracle
- [Goal: future editor](docs/memory/goal-editor.md): far-future full editor of chores/gameplay with good UX; keep formats (Lua, chores, flow) editable and round-trippable
- [Status: SP4b done](docs/memory/status-sp4b.md): mcsm_lua_native = stock Lua 5.2.3 (exe-configured) compiler via FFI; text chunks load everywhere; byte-identical to luac on our corpus, the Lua 5.2 test suite and 2,811 S1 snippets
- [Status: SP4c done](docs/memory/status-sp4c.md): flow format (all 121 S1 dlogs lossless) + mcsm_flow dialog executor with the traced semantics (jumps, conditionals, choices, rules, visibility, callbacks); traced IdleManager (blocker at −500); treehouse dialog walks to logic_freeWalk under a fake host
- [Status: SP4d-1 done](docs/memory/status-sp4d1.md): mcsm_game boots S1's own Lua headless into the treehouse (6 scenes), binds all 212 engine names the scene calls, plays the dialog through all five timed choice rounds (defaults) to free walk; D1 matches SP3f within a frame
- [Status: SP4d-2 done](docs/memory/status-sp4d2.md): the player runs the treehouse on S1's own Lua — the exe's input path (mouse/keyboard), overlay from the UI scenes, input scripts; picked D1 matches SP3f
- [Status: SP4e done](docs/memory/status-sp4e.md): free walk on S1's Lua (walk boxes, pathing, walk animator, NavCams, triggers, reticle use) + play-test fixes (transient props, chore camera layer, pause, style idles, attaches, skeleton hold, Text2 hints); UI art still SP5
- [Status: particles done](docs/memory/status-particles.md): .particle codec + slice samples, pure-Dart mcsm_particles (spawn/sim/fill as the exe), TtParticle draws; treehouse torch flame + smoke match footage
- [Status: world text done](docs/memory/status-world-text.md): S1 fonts in the slice, Text2 layout as the exe, WorldXYZ text drawn (the forest signpost); UI text still placeholder (SP5)
- [Status: debug tools done](docs/memory/status-debug-tools.md): F1 panel (pause/step/speed, F12 dump, skip/restart-at, frame graph, tracer), exact route.jsonl recordings, --start-at/--route; wall-clock real time (audio follows)
- [Status: SP4f done](docs/memory/status-sp4f.md): montage with input (struggles, scrubbers, collectathons, QTEs) to the slice end at SceneOpen(adv_forestStage); QTE/struggle autopilot (fast-forward, F1 toggle, --autopilot); overlay prompts
- [Status: perf A+B+C2+D + audio preload done](docs/memory/status-perf.md): hot paths, mcsm_jobs + S1-signal preloading (in-play load spikes 130 → ≤3 ms), TownFair render: exact skinned culling, then D (per-draw cost; flutter_scene vendored in third_party/ with patches P1–P4) 22 → 40 fps; C2: the game on its own isolate (replica runtime + GameView on the UI, `--sim=inline|isolate`, captures byte-identical) TownFair 39 → 46 fps, UI tick 9.0 → 4.5 ms; 60 fps still needs the look's CPU side and ~3 ms of paint off the UI; --profile, --gpu-bench, run.sh unattended (real-time treehouse runs: --saves=off); audio preload: a native scene-scoped decoded-audio cache fed by the game's preload signals (--preload, audio.jsonl, --audio=mute)
- [Status: native mixer](docs/memory/status-native-mixer.md): the mix renders in Rust (mcsm_audio_out/native/mixer) in the output device's callback, bit-identical to the Dart engine (`--mixer=dart` stays the reference); underruns from isolate stalls 3/33/20 → 0; packages build Rust through mcsm_cargo; no C of ours left (decoders, cache, streams, luac glue are Rust), unsafe only at the FFI edge and the allocator
- [Status: episode](docs/memory/status-episode.md): M0 done — Ep101 episode slice, (name, scene) identity, player scene hosts + ScenePreload + music drift, prologue start; a new game plays TheEnd → treehouse → ForestStage → Wilderness (player + headless); UI from the game's assets; many systems traced overnight; Wilderness onward in progress; reslice 6 binds Lua prop-callback/style/remap clips, `audit.json` lists clip gaps
- [Status: save/load](docs/memory/status-save-load.md): S1's Save writes the user store to `<data>/saves/default` (JSON), Continue = SaveLoad_AutoLoad in a menu-like script state (`--start=continue`), route headers record the start + store snapshot, F5 debug saves load by exact replay
- [Status: play-test](docs/memory/status-playtest.md): Ep101 played to its end 2026-10-16; play-test state — fixes by commit, open bugs/caveats, C2 sim isolate landed 10-16, round-2 bug agents (run 20261015-185315) in progress, user decisions pending (save store; engine patch approved, needs disk)
