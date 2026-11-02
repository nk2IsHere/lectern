# Restructure design: memory, docs, privacy, code (2026-11-02)

Status: design for the user's review. Nothing has moved yet. Goal: [goal-productionize](../../memory/goal-productionize.md), step 2 ("reconcile now, before the S2 port").

All numbers are measured on main at ffc64791, with refactor1 (fix-refactor1 at 2b4a413d) applied on top for the code. The census scripts are kept in `data/evidence/struct1/census/`.

This document lives in the public repo, so it names private material only by category and file location, never by value.

## Headline numbers

| | now | after |
|---|---|---|
| Memory files (`docs/memory/`) | 100 (99 on main, plus status-refactor1); 600 KB; 253 wikilinks | 4 memory files plus 11 area overviews, about 15 public files and about 150 KB |
| CLAUDE.md | 115 lines, 31 KB; it indexes every memory file | about 45 lines, under one page |
| AGENT_BRIEF.md | 152 lines, 21 KB, 25 sections, 6 internal contradictions | about 60 lines; the rules themselves live in `docs/memory/rules.md` |
| docs/formats | 13 files, 717 KB; about 35 % narrative; 553 different source-tag spellings | the same facts in about 300–450 KB across smaller files, one tag legend, no history |
| superpowers plans and reports | 65 files, 1.35 MB, all finished | deleted from the tree (git keeps them) |
| Mods list | one table, 105 rows numbered 1–112, renumbered at landings, 29 rows in the user's own words | public `docs/quirks/` (one file per exe-faithful finding, stable slug IDs) plus a private wishlist |
| Privacy items | about 190 user quotes or attributions in 80 files; machine names, paths or hardware in 290 files; 1 plaintext password; account names | moved to a private repo; the public repo keeps neutral facts and env-var hooks |
| Own source files over 1,000 lines (after refactor1) | 22 non-test (20 Dart, 2 Rust) and 3 tests; 58 non-test files at 600 or more | 0 over 1,000 (gate-enforced); 500 as the soft target |
| Comment lines in Dart src | 17,168 (14.3 % of lines); 341 lines with dates, 474 pointers to plans or REPORT files, 98 agent or branch names, 41 run ids | short "why" comments, sources as tags, no history |

---

## 1. Memory

### 1.1 What is there now

The 100 files fall into five kinds:

- **Feedback (12) and decisions (20).** Most are still in force, but they repeat each other and AGENT_BRIEF. A handful contradict each other (listed in 1.4).
- **Goals (6).** All are open.
- **References (5)**:
  - three are machine setup: the workstation, the tablet, and most of the oracle note;
  - storage layout;
  - flutter_scene facts (partly stale).
- **Status snapshots (56).** These come in four groups:
  - 25 phase notes (SP1–SP4, the unpacker): historical. Their durable facts are almost all in `docs/formats/` already.
  - 3 coordinator handovers, together 53 KB. Two are history; one is current.
  - 8 episode notes: their slice counts are all superseded by the live manifests.
  - 20 area notes (perf, mixer, pad, debug tools, corpus and others): these are current but layered.

The worst cases:

- **status-perf.md**: 113 KB, 37 commits, written append-only. Its header still says "As of 2026-10-15 (branch sp4)". About half of it is measurement history.
- **reference-exe-oracle.md**: 43 KB, 37 commits. About 45 % of it is current how-to and 30 % is the retired VM-era tooling.
- **status-handover-2026-10-19.md**: 46 commits, entirely history.

Measured overlap:

- every SP-phase status file repeats facts that docs/formats now holds with addresses;
- every episode file's counts disagree with the live slice;
- the CLAUDE.md index lines themselves carry stale numbers (treehouse 2,545 assets; D1 20/22; "UI text still placeholder"; "unapproved D1–D7"; "CI checks fixed checksums"; rlsf as the allocator).

### 1.2 Target set

**`docs/memory/`** holds what every agent needs before touching anything. It has four files, each kept current:

| file | holds | shape |
|---|---|---|
| `rules.md` | Durable working rules, in five groups: safety on shared machines; git and landing; verification and fidelity; autonomy and communication; engineering preferences. Neutral wording, no quotes. | ≤ 150 lines; one rule per bullet; the date it was set is optional, in parentheses |
| `decisions.md` | Product and architecture decisions still in force, one short paragraph each, with the date. Superseded ones are deleted, not struck through. | ≤ 200 lines |
| `goals.md` | Open goals: 60 fps, productionize and the re-prune after S2, S2-style menus, unified engine, smooth transitions, editor, another perf run. | ≤ 80 lines |
| `state.md` | One page on where the project is: phase, live data (slice commits, D1 reference, engine release), what is in flight, what is next, open user decisions. Rewritten, never appended. | ≤ 60 lines |

**`docs/areas/`** holds one current overview per area. Each describes how the system works now, where its code lives, how to check it and its open items. Each has the same sections:

- What it is
- Code
- How it works (links into docs/formats for traced facts)
- How to check it
- Open items

Each file is at most 300 lines and 25 KB.

| area file | built from |
|---|---|
| `pipeline.md` | unpacker, SP2a–h, SP3a, status-episode (slicer rules), refactor1 (season), decision-pure-dart, decision-sp2 |
| `runtime.md` | SP3b, SP3c, SP4a–f, location-capture (principles), save-load, snapshots, refactor1 (GameSeason), sim-isolate process model |
| `look.md` | SP3e, SP3g, particles, world-text, render-quality, SMAA decision |
| `audio.md` | SP2e, SP2g, SP3d, native-mixer, audio-3d, audio preload, the FMOD session oracle method |
| `player.md` | debug-tools, pad, launcher, captures, scene hosts, mcsm_shadow, play.sh/run.sh |
| `engine.md` | target-engine-flutter-scene, the patched Flutter engine (mcsm5–8), flutter_gpu and flutter_scene patches, Vulkan/GLES/Metal per OS, players-linux-windows, the frame limiter |
| `perf.md` | status-perf, perf-thread-ownership, the 60 fps measuring rules, the "diagnosing a long frame gap" table, tools, platform facts. About 130–150 lines. |
| `testing.md` | regression-corpus, episode-check, D1 reference (from SP3f), route/replay tools, the landing gate, CI paused |
| `oracle.md` | The exe harness and the Wine oracle, S1 and S2: commands, pitfalls, recipes, what not to trust it for. About 80 lines; full commands stay in the `tools/oracle/*/README.md` files. |
| `episodes.md` | One table for Ep101–108 (live counts, check status, routes, open items) plus per-episode quirks that are not format facts |
| `s2.md` | s2-survey, s2b, s2h, S2 roadmap status |

**Private (outside the public repo)**: machine setup, the user's own words, the coordinator's working files and the mods wishlist. See section 3.

The result is about 15 public files instead of 100, plus about 3–5 private ones. History stays in git: `git log --follow` on the deleted files still works from the commit that removed them, and that commit's message names its replacement.

**Rules for keeping it this way** (they go into rules.md):

- **Update, don't append.** A change rewrites the paragraph it changes. No dated "Update:" sections, no "(was X, now Y)".
- **Write status into the area file it belongs to.** No new status-* files. A finished phase changes the area's "How it works" and "Open items"; its story goes in the commit message.
- **Put facts where they belong.** A traced fact about the game goes in docs/formats, not in memory or area files. Area files link to it.
- **Keep state.md to one page.** Rewrite it whenever a landing changes what is live or in flight.

### 1.3 Mapping table (every old file)

Key:

- R = rules.md, D = decisions.md, G = goals.md, S = state.md
- A:x = docs/areas/x.md
- F:x = docs/formats/x
- P = private
- X = deleted (git keeps it; nothing durable left)

"→ X after" means the file's durable lines move first, then the file is deleted.

| old file | destination |
|---|---|
| decision-desktop-first | D (drop the wrong "textures use KTX2" line) → X after |
| decision-faithful-re-custom-flow-format | D (first entry) + one line in R → X after |
| decision-finish-s1-first | historical; the "cut jumps: a quick exe check is enough" rule → R; quotes → P → X |
| decision-instance-everything | D, restated as "instance where it measures faster, frames byte-identical"; perf3 measurements → A:perf → X |
| decision-main-only | R (branching, landing); landing mechanics → A:testing; the 10-20 cleanup story → X |
| decision-mod-patch-list | D + R ("faithful findings get a quirk file"); the list itself is split, see 2.5 → X |
| decision-native-rust | D + R (Rust, SAFETY comments, clippy, Miri, no allocator of our own); crate details → A:audio; quotes → P → X |
| decision-offline-stats | D (merged with the S2 online-features ruling) → X |
| decision-portable-float | D + R (game maths through mcsm_math); measurements → A:audio; drop the CI-green claims → X |
| decision-prior-art-as-reference | D + R → X |
| decision-pure-dart-telltale-lib | D; the rule "no dart:ui/ffi in telltale" → A:pipeline → X |
| decision-s2-roadmap | D (the six product rulings); roadmap status → A:s2 → X |
| decision-s2-start | "S1 done 2026-11-01" → S; the rest is historical → X |
| decision-smaa-standard | D; details → A:look → X |
| decision-sp2-converters | A:pipeline ("what exists and why", one paragraph) → X |
| decision-sp3-runtime | historical; the rule "footage and oracle captures never go in the repo" → R; the FMOD bottle → A:audio → X |
| decision-sp4 | D (final form only: own Lua VM, stock compiler, bytecode plus unluac view, no hand-ported logic); A:runtime → X |
| decision-state-snapshots | D (one line plus the chosen parameters); A:runtime → X |
| decision-vertical-slice | X (one line of history in S is optional) |
| decision-vulkan-desktop | D; A:engine; hardware details → P → X |
| feedback-agent-workflow | R (verification, real time, side-by-sides, gate, agent count); the incident stories → X; habits → P |
| feedback-autonomy | R |
| feedback-commit-own-paths | R |
| feedback-dont-interrupt-agents | R |
| feedback-middleware-math | R + D |
| feedback-no-pkill | R |
| feedback-no-skipped-bugs | R |
| feedback-own-the-tooling | R; the origin URL → P (git config has it) |
| feedback-perf-focus | R (perf rules); "another perf run wanted" → G; history → X |
| feedback-stop-residual-chains | R |
| feedback-use-clean-work | R |
| feedback-use-libraries | R (drop the stale rlsf mention) |
| game-files-and-archives | F:README (headline format facts; fix "no Oodle", which is wrong for S2); "never commit s1/s2" → R |
| goal-60fps | G (neutral: "on the reference Mac"); D (native 3D resolution; one heap, no second process or isolate group); history → A:perf; quotes → P |
| goal-editor | G |
| goal-productionize | G (re-prune after S2, size limit) + S (current phase) |
| goal-s2-menus | G; the rule "new settings in the F1 panel" → R |
| goal-smooth-transitions | G (short); its case list → private wishlist |
| goal-unified-engine | G; "season differences in data or marked code paths" → R |
| reference-exe-oracle | A:oracle (current how-to); machine setup → P; VM-era cdb tools and recipes → X; 3 untraced addresses → F:engine-api |
| reference-linux-workstation | P; one neutral line in A:oracle and A:engine |
| reference-windows-tablet | P; one neutral line in A:engine |
| storage-data-location | R (never hard-code data paths; the data/ layout: work, evidence, converted, runs); the external drive story → X |
| target-engine-flutter-scene | A:engine (capabilities, version constraints, gotchas, pointer to PATCHES.md); drop the toolchain-image paths |
| status-audio-3d | A:audio (facts are already in F:audio and F:fmod-bank) → X |
| status-ci-paused | one line in S + A:testing; the account name and quote → P → X |
| status-debug-tools | A:player (flags, panel, F7, recorder, --catch, routes) + A:testing (route_check) → X |
| status-ep102 | A:episodes row + quirks; the multi-scene binding rule → A:pipeline → X |
| status-ep103 | A:episodes; "nested chore = one agent per parent" → A:pipeline → X |
| status-ep104 | A:episodes → X |
| status-ep105 | A:episodes → X |
| status-ep106 | A:episodes; the swamp freerun exe recipe → A:oracle → X |
| status-ep107 | A:episodes → X |
| status-ep108 | A:episodes; "episode-end bugs: start at Menu_EndEpisode" → A:testing → X |
| status-episode | A:pipeline (episode closure, binding rules) + A:runtime (boot modes, scene hosts) + A:episodes (Ep101); 4 untraced addresses → F:engine-api → X |
| status-episode-check | A:testing → X |
| status-handover-2026-10-19 | X |
| status-handover-2026-10-25 | coordinator procedure → P (coordinator manual) and R; the rest → X |
| status-handover-2026-11-02 | S → X |
| status-location-capture | rules → F:engine-api ("Chore-written values"; mostly there already); "RenderDelay holds make faithful one-frame pops" → A:runtime; per-case evidence → X |
| status-native-mixer | A:audio (about 40 lines: render-thread rules, pools, parity tests, how to change both mixers); sidechain bug-compatibility → F:fmod-bank → X |
| status-pad | A:player; quotes → P → X |
| status-particles | A:look (facts are in F:visual) → X |
| status-perf | A:perf + A:engine; audio preload → A:audio; sim isolate → A:runtime; the sphere reject 0x9b9330 → F:engine-api; history → X |
| status-perf-thread-ownership | D (one heap, single writers, ownership swaps); mechanism and placement → A:perf → X |
| status-players-linux-windows | A:engine (runners, renderer selection, cross-platform guarantees); run recipes with hosts → P → X |
| status-playtest | historical; surviving decisions (patched engine as default, universal app only by script) → D → X |
| status-refactor1 | the season model → A:pipeline + A:runtime; "what moved where" → X (git log) |
| status-regression-corpus | A:testing core (about 40 lines); the check1/verify1 verdicts → X |
| status-render-quality | A:look; the open level-1 decision → S → X |
| status-s2-survey | A:s2 → X |
| status-s2b | A:oracle (S2 section) + A:s2 → X |
| status-s2h | A:s2 (Enlighten) → X |
| status-save-load | A:runtime; the save-repair story → X |
| status-snapshots | A:runtime (format, schedule, how to add state) + A:testing (readers, flags) → X |
| status-sp2a | A:pipeline (3 lines) → X |
| status-sp2b | A:pipeline (5 lines; the Khronos sweep → A:testing) → X |
| status-sp2c | A:pipeline; clip-layer naming → F:port/slice → X |
| status-sp2d1 | A:pipeline (slice layout → F:port/slice) → X |
| status-sp2d2 | A:pipeline → X |
| status-sp2e | A:audio + A:pipeline → X |
| status-sp2f | X (render_proof is superseded) |
| status-sp2g | A:audio (the add-a-bank-version procedure) → X |
| status-sp2h | A:pipeline (3 lines) → X |
| status-sp3a | A:pipeline / A:audio (2 lines) → X |
| status-sp3b | A:runtime → X |
| status-sp3c | A:runtime / A:player → X |
| status-sp3d | A:audio (DSP exactness, oracle method) → X |
| status-sp3e | A:look → X |
| status-sp3f | A:testing (D1 reference, footage acceptance) → X |
| status-sp3g | A:look + A:runtime → X |
| status-sp4a | A:runtime (profiles, rulings, goldens) → X |
| status-sp4b | A:runtime (describe the Rust glue, not the old C) → X |
| status-sp4c | A:runtime → X |
| status-sp4d1 | A:runtime → X |
| status-sp4d2 | A:runtime / A:player → X |
| status-sp4e | A:runtime → X |
| status-sp4f | A:runtime (autopilot); ThrottleInput and `cutNamed` → F → X |
| status-unpacker-done | A:pipeline (4 lines) → X |
| status-world-text | A:look → X |

That covers 44 non-status and 56 status files, 100 in all.

### 1.4 Contradictions to settle while merging

Each is resolved in favour of the newer or measured fact. The merge commit says which.

1. **Who commits.** feedback-agent-workflow says "agents never commit, main session uses a temp index". In fact agents commit on `fix-<name>` and the coordinator cherry-picks.
2. **Pushes.** feedback-autonomy says "ask before pushes"; main-only and own-the-tooling make `push origin main` routine. Fix: routine push of main after a gate is allowed; anything else outward needs asking.
3. **Agent count.** The files give 3, 2, 1 and "~8 agents" in different places. state.md holds the one current number.
4. **rlsf.** It is listed as the real-time allocator in use-libraries, the brief and CLAUDE.md, but it has been gone since fix-noalloc.
5. **CI.** It is described as running in three files; it has been paused since 2026-10-21.
6. **The oracle.** The brief says both "VM harness first" (10-23) and "Wine oracle, not the VMs" (10-29). The oracle note's frontmatter still leads with VM 1, which is out of service.
7. **S2 timing.** decision-s2-roadmap says "start S2a after refactor1, no check-ins"; goal-productionize says "reconcile first, confirm at the start". The newer one wins.
8. **The mods list.** The decision says it is public, added automatically; the goal says the user's discussions go private. Resolved by the split in 2.5.
9. **Stale technical claims**:
   - KTX2 textures;
   - "no Oodle" (S2 has Oodle);
   - FMOD 2.03 / flutter_soloud as the plan;
   - the toolchain-image build rule;
   - the D1 reference (4781d752 in one file, 6b38a813 current) and D1 19/22 vs 20/22;
   - the Linux renderer (the brief says GLES; Vulkan has been the default since mcsm8);
   - the tablet's Vulkan version (1.1 vs 1.3);
   - the Windows iGPU Vulkan numbers (two different p95s).
10. **The commit trailer.** The brief forbids a Co-Authored-By trailer, and the Claude Code harness asks for one. rules.md and CLAUDE.md must state the project's rule explicitly so every session follows it.
11. **The CLAUDE.md memory rule itself.** "Each fact in its own file" is the rule that produced 100 files. It is replaced.

### 1.5 Proposed CLAUDE.md (under one page)

```markdown
# mcsm — Minecraft: Story Mode on flutter_scene

A faithful reverse-engineering port of Minecraft: Story Mode S1 and S2 (Telltale Tool) to our own
engine on flutter_scene. Original assets are converted to editable formats; our harness runs the
game's own Lua over our flow format. Fidelity to the shipped exe beats convenience.

## Read first
- docs/memory/state.md — where the project is now (one page).
- docs/memory/rules.md — how to work here (safety, git, verification). Not optional.
- docs/memory/decisions.md, goals.md — what is decided, what is wanted.
- docs/areas/<area>.md — how a part works, its code, how to check it, open items.
- docs/formats/ — traced facts about the game's files and exe (tag legend in its README).

## Layout
- packages/ — our libraries (telltale reader, converters, chore engine, runtime, look, audio, Lua, flow, game).
- apps/mcsm_player — the player. tools/mcsm — CLI (unpack, convert, slice). tools/oracle — exe harness.
- third_party/ — vendored, patched upstream code (patch lists inside). research/ — scripts behind formats facts.
- data/ (or $MCSM_DATA) — game installs' derived data, slices, runs, evidence. Gitignored, never committed.

## Hard rules
- s1/, s2/ and anything extracted or converted from them never go into git.
- Files of our code stay under 1,000 lines (the gate checks). Comments say why, cite sources as tags,
  carry no history. See rules.md "Code".
- Commit by pathspec only. Commits carry no Co-Authored-By or Claude trailer.
- Never kill processes by name. Never write into live slices or someone else's worktree.
- Machine-specific setup (hosts, paths, accounts) is not in this repo; see the private notes.

## Keeping docs current
Update the file that owns a fact instead of adding a new one: rules/decisions/goals/state in
docs/memory, behaviour in docs/areas, traced facts in docs/formats. Rewrite, don't append;
history belongs in git.
```

That is about 35 lines. It no longer indexes files one by one: the four memory files and the area list are stable names.

---

## 2. Docs

### 2.1 What counts as reference and what counts as narrative

- **Reference**, kept and maintained:
  - format layouts and semantics;
  - traced exe behaviour with its address;
  - oracle-checked behaviour;
  - port-side file formats (slice layout, manifest, audit.json, route.jsonl, snapshot files, flow);
  - how-to and current architecture (area files).
- **Narrative**, removed from docs into git history: investigation stories, dated corrections ("was wrong, now"), agent or run names, per-case evidence prose, measurement logs, coordinator logs, play-test rounds.
- **Evidence** stays local in `data/evidence/<name>/`:
  - docs cite it by scenario only, as a tag such as `[ORACLE ep108a amb_leapOverMoat_1]`;
  - paths under data/ appear only in private notes or commit messages.

Measured in docs/formats:

- 416 dates, 103 play-session run ids, 64 `fix-<agent>` names, 59 `data/evidence` paths, 11 commit hashes;
- 53 "Port:" sentences, which belong in area files or code.

### 2.2 Target docs tree

```
CLAUDE.md                      ~35 lines (1.5)
README.md                      project readme, refreshed (now stale: llvmpipe/WARP, no Vulkan, no S2)
docs/
  README.md                    map of docs/, the size rules below, pointer to the tag legend
  memory/                      rules, decisions, goals, state (1.2)
  areas/                       11 area overviews (1.2)
  formats/
    README.md                  the one tag legend + address bases (S1 x86 VA, S2 x64 VA), headline facts
    telltale/                  S1 (and shared) Telltale formats and exe behaviour
      archives.md              (ttarch2 + metastream-and-files)
      lua.md, lua-runtime.md, lua-api.md, resdesc.md
      chore.md, scene.md, dlg.md          (narrative.md split; Chore alone is 63 KB today)
      dialog-runtime.md
      engine-api/<subsystem>.md           (engine-api.md 177 KB split: properties, walk-boxes, combat,
                                           agents, controllers, input, scenes-and-boot, ...)
      visual/<topic>.md                   (visual.md 229 KB split: shading, shadows, post, particles,
                                           animation, textures-meshes, text)
      audio.md, fmod-bank.md
    s2/                        S2 deltas and S2-only systems (enlighten.md moves here)
    port/                      our own formats: slice.md (layout, manifest, audit, clip layers),
                               flow.md, route.md, snapshot.md
  quirks/                      Q-<area>-<slug>.md — exe-faithful behaviour we keep (2.5)
  known-differences/           KD-<area>-<slug>.md — measured residuals vs the exe (2.5)
  superpowers/specs/           design specs as decision records (kept; plans/ and reports/ deleted)
research/<date>-<topic>/       README.md + scripts that a formats fact depends on (2.3)
private/                       gitignored checkout of a private repo (section 3)
```

Specs: the 21 finished ones are cut down to decision records: the decision, the alternatives, the reason and a link to the area file. The three live S2 specs stay as they are. The superpowers path is kept because the workflow's tooling writes there.

Plans (44 files, 1.13 MB) and reports (21 files, 218 KB) are deleted from the tree. They are finished TDD checklists and acceptance sweeps; their lasting numbers are already in formats or area files. Pointers to them are rewritten: 159 references to specs or plans, 41 of them in code comments, and 63 references to reports, all in docs.

### 2.3 Where investigations go

- **While working**: `data/evidence/<agent>/` (local, gitignored), as now.
- **When the work lands**:
  - the conclusion goes into the docs/formats section it belongs to, as a short fact with a tag;
  - the investigation story goes in the commit message.
- **`research/`** keeps only scripts or data a formats fact depends on and that someone might rerun:
  - one directory per investigation, `research/<yyyy-mm-dd>-<topic>/`, with a `README.md` of at most 60 lines: the question, the answer, the formats section it fed, how to run;
  - new REPORT-* essays are not committed.
- **The existing research/** (488 files, 3 MB, almost all from 10-10 to 10-14):
  - scripts that are actually reused move into the owning package's `tool/`: `sp4/compile_snippets.lua`, `build_ref_lua.sh`, the stubrun origin of trace_harness.lua, the SP3d FMOD oracle;
  - the 73 REPORT files and one-off probes are deleted (git keeps them);
  - directories that a formats tag still cites keep their scripts plus a README;
  - the 2 dangling references are fixed.
- **Code comments** cite formats sections, not research paths. Today 188 code files cite `research/…` 639 times.
- **Name clash.** Tests call `mcsmPath('research/…')`, which resolves to the gitignored `data/research` (2.4 GB of disassembly and dumps), not the repo's `research/`. Rename the data directory, for example to `data/exe-research/`, with the matching test paths changed.

### 2.4 Size and shape per file

| file kind | limit | shape |
|---|---|---|
| CLAUDE.md | 50 lines | orientation only, no index of files |
| `docs/memory/*.md` | 150–200 lines each, state.md 60 | bullets; rewrite, never append |
| `docs/areas/*.md` | 300 lines / 25 KB | the five fixed sections |
| `docs/formats/**.md` | 40 KB per file; one topic per file | a heading per structure or behaviour; every fact tagged; no dates, run ids, agent names or "Port:" notes |
| quirk and known-difference entries | 30 lines | frontmatter plus three short sections |
| research READMEs | 60 lines | question, answer, link, how to run |
| specs | decision record ≤ 150 lines; live design specs as needed | — |

For all docs, write one sentence per line. Today's paragraph-per-line files (433 lines hold 177 KB in engine-api.md) make every parallel edit a conflict on the same line. One sentence per line lets two branches edit neighbouring facts without clashing, and diffs show what changed.

**The tag legend**, defined once in `docs/formats/README.md` and used in docs and code alike:

| tag | meaning |
|---|---|
| `[EXE 0x6df620]` | traced in S1 GameApp.exe (x86 VA, no-ASLR copy) |
| `[EXE2 0x1401e24e0]` | traced in S2's exe (x64 VA) |
| `[ORACLE <ep/scene/moment>]` | observed in the running exe through the harness |
| `[SRC <name>]` | from a community tool or source (named) |
| `[LOCAL]` | verified on our data (round trips, sweeps) |
| `[INF]` | inferred, not yet traced; an open item |

Tags carry no dates or free text beyond the scenario. Today there are 854 tag uses in 553 different spellings, and 84 of the 105 `[ORACLE …]` tags in code carry a date. fmod-bank.md's P/O/I scheme maps onto `[SRC]`/`[ORACLE]`/`[INF]`.

### 2.5 Mods list and known differences: stable IDs, no renumbering

**The problem.**

- docs/mods/README.md is one 78 KB table whose rows are numbered 1–112, with a gap at 33–39. Every parallel branch appends "after main's last row", so the coordinator renumbers at landing; commits 4c4c2128 and 04ac1504 are examples.
- About 30 references in 15 files cite rows by number, and one is already wrong: row 109 cites "row 116".
- The table mixes neutral, oracle-proven facts (about 29 rows) with the user's wishes in their own words (29 rows quote the user directly).

**The proposal: split by audience, one file per entry, slug IDs.**

- **`docs/quirks/Q-<area>-<slug>.md`** (public) holds exe-faithful behaviour we keep. Agents add these automatically, as now. Example:

  ```markdown
  ---
  id: Q-ep108-arena-floor-shimmer
  where: Ep108 adv_arenaFinal, after the walls drop
  added: 2026-11-01
  evidence: [ORACLE ep108a arena walls]   # side-by-side kept in data/evidence/ep108b/
  ---
  **Shipped behaviour.** The floor shimmers where the wall meshes overlap it (coplanar faces, no depth bias).
  **Patch idea.** Bias the wall faces or drop the overlapped floor faces.
  ```

- **`private/wishlist/W-<slug>.md`** (private) holds the user's wishes, story or wording changes and notes in their words. Each may point at a `Q-` ID. Only the user or the coordinator writes these.
- **`docs/known-differences/KD-<area>-<slug>.md`** (public) holds residuals found only by frame comparison. Same frontmatter, plus `size:`. The user quote in today's intro goes private, and the four absolute evidence paths become scenario tags.

Why this works:

- A slug is derived from the content, so two branches clash only when they add the same finding. That is a real duplicate, and git shows it as an add/add conflict.
- There is no shared table row to collide on.

The index:

- An index file (`docs/quirks/README.md`) is generated by a small tool (`dart run tools/docs/bin/index.dart`) at landing, by the coordinator alone, so branches never touch it.
- The lint checks that IDs are unique and the frontmatter is complete.

Migration:

- A one-off map from old row number to new ID is kept privately, so commit messages that cite rows still resolve.
- The roughly 30 doc references are rewritten to IDs.

---

## 3. Privacy

### 3.1 What is personal (by category; values deliberately not repeated here)

| category | where (counts) | handling |
|---|---|---|
| **A plaintext account password** for the Windows VMs | `tools/oracle/vm/tasks.ps1:6` and reference-linux-workstation.md | Read it from the private env (`MCSM_VM_PASS`). Change the password on the VMs: it is in pushed history. |
| **The user's own words**: verbatim quotes and "user, <date>: …" attributions | about 194 matches in 80 files: docs/memory 114 (38 files), mods list 33, specs 25, CLAUDE.md 2, formats 2, code 3–4 | Public text records the decision neutrally with its date ("Decision (2026-10-19): AA is standard SMAA 1x"). Quotes, if the user wants them kept, go to `private/user-notes.md`. |
| **Wishes and discussions**: the mods wishlist in their words, story or wording requests, smooth-transitions cases | docs/mods (most rows), goal files | `private/wishlist/` (2.5) |
| **Machine setup** | 778 matches in 290 files. It includes: ssh aliases of the workstation and tablet; the remote storage root; VM and container names; ports and displays; usernames on the workstation and tablet; Windows account and licence; disk layout; the RAM and CPU of each machine; GPU driver versions | `private/machines.md`. Public docs say what kind of machine does what ("a Linux x86_64 host with Docker runs Linux builds and the Wine oracle; a Windows machine with an Intel iGPU runs real-GPU Windows checks"). |
| **Hosts and paths in code and scripts** (needed at run time) | ssh alias in 17 tools/oracle scripts, harness.dart, corpus_ws.sh; remote root in about 10 scripts | One set of env vars (`MCSM_WS_HOST`, `MCSM_WS_ROOT`, `MCSM_TABLET_HOST`, `MCSM_VM_USER`, `MCSM_VM_PASS`), read in `tools/oracle/_vm.sh`, `harness.dart` and `corpus_ws.sh`, with no personal default. They are set in `.env`, which is gitignored and filled from `private/env`. Several scripts already take overrides (`CORPUS_WS`, `MCSM_WINE_DIR`, `MCSM_ENGINE_REPO`). |
| **Home and volume paths** | the home path in 119 places (67 research scripts, the mods list, 4 cells of known-differences); an external-volume path in 168 files (research, specs, reports, memory) | Relative `data/…` or `$MCSM_DATA` paths. Most of these disappear with the research and plans deletion. |
| **Account identity** | GitHub account in the CI-paused note, fetch.sh/fetch.ps1 (default engine repo), the origin URL in a memory file; name and email in the `From:` lines of 18 engine patch files | The default repo name in the fetch scripts is project identity and can stay or move to `.env` (user decision). The patch `From:` lines can be regenerated neutrally. Commit authorship carries the same data anyway. |
| **Habits and schedule** | 105 matches in 54 files: plays on the Mac while agents work, session and spend limits, moving house, being away, the backup tool, the IDE on the workstation, their controller | Neutral rules ("machines may be in interactive use: unattended runs only, one player at a time") in rules.md; the reasons → private. |
| **The user's play sessions** | about 309 run ids in 77 files (103 in formats) | Not identity, but they point at local data. Formats cite scenarios, not runs; the run-to-evidence index lives in data/ or private. |
| **The coordinator files** | AGENT_BRIEF, QUEUE, the agents' NOTES, the gate scripts | Already outside the repo (data/ is gitignored); they stay private. Handover-style material in docs/memory moves there. |
| **Not personal; keep** | the Telltale archive keys (community knowledge from ttarchext, in `telltale/…/profile.dart` and ttarch2.md); GOG version names; benchmark hardware named as a neutral fact ("measured on an M2 Pro") | keep |
| **Hygiene** | `.claude/` in the main checkout is untracked and not ignored, so `git add -A` would commit it | Add it to .gitignore, or track only `settings.json` (user decision) |

### 3.2 Where it goes

**Recommended:** a separate private git repo (for example `mcsm-private` on GitHub, private), checked out at `private/` in the repo root. `private/` is listed in .gitignore. It holds:

- `machines.md`: every host, VM, container, port, account and path, plus the run recipes that need them;
- `env`: the values for the env vars above, copied or sourced into `.env`;
- `user-notes.md`: the user's preferences in their own words, if wanted;
- `wishlist/`: the mods wishes;
- the old mods row → ID map;
- `coordinator/`: the full agent brief with machine-specific sections, the handover or coordinator manual, and QUEUE if wanted. Today these sit unversioned in `data/work/coordinator`; a private repo gives them history.

The alternative is a plain gitignored folder (for example `data/private/`). It is simpler but has no history or backup beyond the disk.

The public repo keeps neutral, project-level facts:

- what kind of machine does what;
- that a no-ASLR exe copy runs under Wine for the oracle;
- the env-var names and how scripts use them;
- benchmark hardware as a fact.

### 3.3 It is already in the pushed history (decision for the user)

Every item above has been pushed to origin. Three docs and the engine README state that the GitHub repo is private. That was not checked over the network. The options:

1. **Keep the GitHub repo private (recommended for now).** The history is visible only to people with access. Cost: none. Do it together with the forward cleanup above and the password change.
2. **Rewrite history** (git filter-repo: strip files and strings, force-push). Cost:
   - every commit hash changes, and hashes are cited throughout: the D1 reference directories named by commit, RESLICE commits, corpus baselines, expected-divergence notes, formats and mods text, commit messages;
   - every clone and worktree (c2-src and all agent worktrees, the workstation copies) must be re-cloned;
   - forks or caches made earlier still hold the old history.
3. **Publish a fresh public repo later from a clean snapshot** (one squashed initial commit at the end of productionizing), keeping the full-history repo private. This gives a public repo with no personal history and no hash churn for the working repo.

My recommendation: 1 now, and 3 if and when the project goes public. Change the VM password regardless. No action is taken without the user's word.

---

## 4. Code

### 4.1 The limit

- **Hard limit: 1,000 lines per file.** The gate fails above it. It applies to all of our code: Dart lib/bin/tool and tests, Rust, shell, Python, shaders, our Lua and cdb/gdb scripts. Excluded:
  - generated files with a "GENERATED" or "Generated from" header (the meta type tables, blowfish tables, vorbis setups, generated shaders, plugin registrants, post_vectors);
  - third_party/ and the vendored C;
  - `flutter create` runner scaffolding (31 files);
  - research/.
- **Soft target: 500 lines.** The lint lists files above it as warnings. The split plan below aims each new file at 500 or less, with 600 accepted where a seam doesn't allow less.

Why a lower soft target helps:

- With only a hard limit, files settle just under it: refactor1 left 20 files between 1,000 and 1,464, and several at about 1,040.
- The data shows natural seams at 200–500: 459 of 512 Dart src files are already under 600.

The numbers:

- After refactor1: 22 non-test files over 1,000, 58 at 600 or more, about 100 at 400 or more.
- **Function length:** the lint warns above 150 lines. The real problem functions are `runSlice` (1,119 lines), `SliceWalk.walk` (1,017), `episode_probe main` (830), `episode_check main` (765), `_tick` (275) and the GameSession constructor body (242).
- Lowering the hard limit to 800 at the post-S2 re-prune is a user decision. It would add 15 files.

### 4.2 How to split (rules for this and future code)

refactor1 split by moving member groups verbatim into `part` files as named extensions. That is safe (call sites unchanged, behaviour identical) and is the right **first** step. It has limits:

- Extensions are statically dispatched. They can't implement interfaces or be overridden.
- Encapsulation doesn't improve.
- A class with many fields can't get small, because every field stays in the main file: GameSession is still 1,457 lines, most of them fields.

The rules:

1. **Separate libraries first.** Types, codecs, helpers and free functions that form a unit get their own file with their own imports and a small public (or `src/`-internal) API. Use `part` only when the moved code must share a class's private state.
2. **Part plus extension for member groups.** Use it for the members of one class that share its private state, as refactor1 did. Keep the class itself (fields, constructor, interface members, anything that calls setState or is torn off) in the main file.
3. **State objects for classes with many fields.** When the fields alone exceed the soft target, group them into owned objects (for example GameSession → `SessionInput`, `SessionDisplay`, `SessionResources`, `RenderGate`). This changes call sites (`s.renderDelay` → `s.render.delay`). It is mechanical, but not verbatim.
4. **Run-state classes for long functions with closures.** `runSlice`, `SliceWalk.walk`, `episode_probe`'s loop and `episode_check`'s main hold their shared locals as fields of a `SliceRun` / `_Walk` / `ProbeRun` / `EpisodeCheck` object, with one method per phase, and one file per phase where useful.
5. **One purpose per file, named for it.** A file's first line (a short library or file comment) says what it holds. Mirrored pairs keep mirrored names: the Rust mixer modules mirror their Dart counterparts one-to-one; mcsm_look (maths) and mcsm_look_scene (GPU binding) use the same subfolder names.
6. **Folders by area inside a package** (`lib/src/<area>/`), not 40 flat files.

### 4.3 Split plan for every file over 1,000 lines after refactor1

Line ranges refer to refactor1 HEAD and will shift slightly at landing. The columns:

- **Kind**: V = verbatim move (part, extension or new library); S = state-object or run-state refactor (rules 3–4, not verbatim).
- **Seams → new files**: the cut points and the files they produce.

| file (lines) | seams → new files | kind |
|---|---|---|
| `mcsm_audio_out/native/mixer/src/engine.rs` (4,230) | One module per mirrored Dart file: `engine/cmd.rs` (ops, Cmd, Shared), `cx.rs` (Cx, Rng, curves), `strip.rs` (Strip, DSP chain, ~420), `reader.rs` (stream readers, ~350), `inst/mod.rs` (Inst and its types, ~450). The 1,752-line `impl Inst` is split across child modules, which is legal Rust: `inst/build.rs`, `life.rs`, `play.rs`, `sound.rs`, `voice.rs`, `timeline.rs` (~370), `render.rs`. Plus `snapshot.rs`, `graph.rs` (~330) and `core.rs` (~510; `apply` → `core_apply.rs`). | V |
| `mcsm_audio_out/native/mixer/src/dsp.rs` (1,009) | `dsp/filters.rs` (Biquad, butterworth, shelves), `dsp/reverb.rs`, `dsp/mod.rs` (State, Dsp, defaults, ~545), `dsp/tests.rs` | V |
| `mcsm_snap/lib/src/snap.dart` (1,464) | `snap_registry.dart`, `snap_kinds.dart` (the 250-line kind table), `snap_writer.dart` (~530; `_object` and the graph helpers → `snap_writer_graph.dart`), `snap_reader.dart`, `snap_weak_map.dart`. `_Kinds` becomes the unexported `SnapKinds`. | V |
| `mcsm_game/lib/src/session.dart` (1,457) | V: the constructor's wiring body → `session_wiring.dart`; prefs, god mode, AA → `session_prefs.dart`; remaining chore and agent methods → the existing `session_chores` / `session_agents`. That leaves about 700 lines of fields. S: group the fields into `SessionInput`, `SessionDisplay`, `SessionResources`, `RenderGate`, reaching about 450. | V then S |
| `mcsm_chore/lib/src/slice_index.dart` (1,369) | `slice_types.dart`, `slice_index.dart` (lookups, ~400), `slice_cache.dart` (prefetch, warm, evict), `slice_skeletons.dart`, `slice_records.dart`, `slice_snap.dart` | V |
| `mcsm_chore/lib/src/mixer.dart` (1,355) | `mix_ops.dart`, `joint_ops.dart` (~370), `mix_parts.dart` (~350), `location_mix.dart`, `pose_mix.dart`, `joint_mix.dart` (~330), `mixer_snap.dart` | V |
| `mcsm_game/tool/corpus.dart` (1,332) | `tool/corpus/` libraries with public names: `fingerprint.dart`, `compare.dart`, `io.dart`, `replay.dart`, `diff.dart`, `runner.dart` (~420); `corpus.dart` keeps the CLI | V |
| `mcsm_runtime/lib/src/property_store.dart` (1,305) | `prop_value.dart`, `prop_set.dart` (~330), `prop_set_keys.dart` (write targets, queue, ownership, inheritance, ~335), `prop_set_snap.dart`, `property_store.dart` (~380), `property_store_snap.dart` | V |
| `mcsm_convert/lib/src/slice/slice_walk.dart` (1,250) | `walk` (1,017 lines) becomes a `_Walk` state class with phase methods: `walk_closure.dart` (queue, voice handles), `walk_binds.dart` (~285), `walk_scenes.dart`, `walk_lua.dart`, `walk_props.dart`, `walk_agents.dart` | S |
| `apps/mcsm_player/lib/src/app/realtime_mode.dart` (1,192) | V: window, cursor and pointer input → `realtime_input.dart`. S: split `_tick` (275 lines) into phase methods in `realtime_tick.dart`, and `build` (222 lines) into widgets (`player_stack.dart`, `panel_dock.dart`, `log_overlay.dart`). setState callers stay in the State. | V + S |
| `tools/mcsm/lib/src/slice_job.dart` (1,181) | `runSlice` becomes a `SliceRun` class. Mount and setup stay in `run()`. Phases: `slice_textures.dart`, `slice_rigs.dart`, `slice_clips.dart`, `slice_audio_out.dart`, `slice_records.dart`, `slice_manifest.dart`, `slice_fscene_out.dart` | S |
| `mcsm_look_scene/lib/src/shadows.dart` (1,166) | `shadow_atlas.dart` (layout and allocation), bind and samplers → the existing `shadow_binding`, `shadow_prepass.dart`, PrepassDepth and targets → `shadow_occlusion`. That reaches about 550, mostly fields; further only with atlas and info-block state objects (S). | V (then S) |
| `mcsm_look/lib/src/scene_look.dart` (1,162) | `scene_look.dart`, `post_keys.dart`, `agent_look.dart` (~330), `agent_look_textures.dart` (~420), `light_keys.dart` | V |
| `mcsm_game/tool/episode_check.dart` (1,109) | An `EpisodeCheck` class, one file per step under `tool/episode_check/`: reslice, slice, audio, boot, census, menu/newgame; plus `probe.dart` and `report.dart` | S |
| `mcsm_flow/lib/src/exec/node_instances.dart` (1,095) | Parts under `exec/nodes/` (the node classes are private): `node_instance.dart`, `nodes_simple.dart`, `nodes_exchange.dart`, `nodes_branch.dart`, `node_sequence.dart` (~300), `node_parallel.dart`, `node_instances_snap.dart` (its 235-line function split per node kind) | V |
| `mcsm_math/lib/libm.dart` (1,083) | Mirror the Rust libm crate's layout under `src/libm/`: `bits`, `rem_pio2` (~300), `trig`, `exp_log`, `pow`, `atrig`. `libm.dart` stays as the export barrel. | V |
| `mcsm_look_scene/lib/src/look_binding.dart` (1,081) | `look_prewarm.dart`, `look_layers.dart` (coplanar layers, glows, depth), `look_constants.dart`, `look_debug.dart`; about 600 left | V |
| `apps/mcsm_player/lib/src/binding/scene_binding.dart` (1,050) | `scene_binding_types.dart`, `binding_agents.dart`, `binding_joints.dart`, `binding_shared_poses.dart`, `binding_facing.dart`; `apply` (196 lines) split into phase methods | V (+S for apply) |
| `mcsm_chore/lib/src/engine.dart` (1,042) | `engine_evaluate.dart` (~260), `engine_clips.dart`, `engine_snap.dart`; about 530 left | V |
| `apps/mcsm_player/lib/src/app/session.dart` (1,039) | `session_hosts.dart`, `session_ui.dart`, `session_open.dart`, `session_step.dart` (~220), `session_overlay.dart`, `session_apply.dart` | V |
| `mcsm_game/tool/episode_probe.dart` (1,032) | A `ProbeRun` class with one method per loop phase: `freeWalkSteer` (179 lines) in its own file; the Lua source strings → `probe_lua.dart` | S |
| `mcsm_runtime/lib/src/runtime.dart` (1,031) | `runtime_props.dart`, `runtime_base_layers.dart`, `runtime_chore_values.dart`, `runtime_world.dart`, `runtime_snap.dart`, `runtime_types.dart`; about 300 left | V |
| test `mcsm_chore/test/engine_test.dart` (2,469) | One file per group (8 groups); shared fixtures → `test/support/` | V |
| test `mcsm_convert/test/slice_walk_test.dart` (1,340) | Split by the walk phases above (27 tests) | V |
| test `mcsm_audio/test/bridge_test.dart` (1,257) | Split by bridge part (chores, sources, space, pause) | V |

**Under the hard limit but over 600 (58 files)**: these are split when an agent next works in them, or in Phase 4c if the user wants the soft target enforced. The largest:

- 996 `mcsm_game/snapshot.dart`
- 981 `mcsm_lua/state.dart`
- 980 `gpu_smoke/mcsm7.dart`
- 931 `fmod_bank/model/events.dart`
- 919 `debug_panel.dart`
- 906 `mcsm_game/lua/objects.dart`
- 880 `oracle/harness.dart`
- 870 `sim_host.dart`
- 850 `particles/emitter.dart`
- 847 `chore/model.dart`
- 846 `audio/events/instance.dart`
- 833 `mixer/src/lib.rs`

### 4.4 Module layout per package

| package | now | target |
|---|---|---|
| mcsm_game | `src/` 42 flat files + api, lua, sim | `src/session/`, `src/lua/`, `src/api/` (as is), `src/input/` (input, dispatch, scripts, pad, autopilot, qte), `src/walk/` (walk boxes, animator, path mover, nav cams, triggers, footsteps), `src/scenes/` (scenes, resource sets, preloader, audio scenes, boot, season), `src/ui/` (overlay, subtitles, text2, style), `src/persist/` (snapshot, recording, user store, event log), `src/sim/`, `src/util/`. Tool scripts' private classes → `tool/<name>/` libraries. |
| mcsm_chore | 26 flat + testing | `model/`, `clip/` (clip, skeleton pose, joint frame, quat, mirror), `mix/` (mixer split, location info, look-at, path blocking), `engine/`, `slice/` (slice_index split, snapshot), `testing/` |
| mcsm_runtime | 11 + d1 | `props/`, `world/` (world, look-at targets, camera director), `core/` (runtime split, scheduler, chore handle, idle slots, event log), `d1/` |
| mcsm_look | 23 flat | `lighting/`, `shadows/`, `post/`, `materials/`, `text/`, `frame/` |
| mcsm_look_scene | 29 flat | `binding/`, `shadows/`, `instancing/`, `post/`, `draw/`, with folder names mirrored from mcsm_look |
| mcsm_audio | mostly modular | the 9 loose files → `engine/` |
| mcsm_audio_out (Rust) | 10 flat + decode/ | `engine/`, `dsp/` modules (4.3); keep `decode/` |
| mcsm_flow | exec, model | `exec/nodes/` (node_instances split); manager.dart (653) → manager + manager_snap |
| telltale | 14 subdirs, already good | generated types → `meta/types/generated/`; split `meta/codecs.dart` (619) per codec family |
| tools/mcsm | 20 flat + commands | `src/slice/` (slice_job split and its parts), `src/convert/`, `src/commands/` |
| apps/mcsm_player | app (18), debug, binding, sim | `app/realtime/`, `app/session/`, `app/launch/` (args, launcher), `app/platform/` (objc, cursor, metal frames, viewport, input map); keep debug/, binding/, sim/ |
| mcsm_snap, mcsm_math | one big file each | split per 4.3 |
| mcsm_enlighten (new, s2h2) | — | follows these rules from its first commit; the restructure doesn't touch it |

### 4.5 Comment rules

The rules (for rules.md "Code" and the brief):

1. A comment says **why**, or what the reader can't see in the code: the traced exe rule, a unit, an invariant, a non-obvious consequence. Not what the next line does.
2. **Short.** A member's doc comment is typically 1–4 lines. The lint warns on more than 12 consecutive comment lines; file headers may have 20. A tool's usage text belongs in its `--help` output, not a 69-line header (today: episode_probe 69, corpus 58, episode_check 49, route_check 37, route_bench 34).
3. **The source as a tag** from the legend in 2.4: `[EXE 0x…]`, `[EXE2 0x…]`, `[ORACLE <ep/scene>]`, `[SRC <name>]`, `[LOCAL]`, `[INF]`. The 2,134 bare `(0x…)` mentions are accepted as a short form of `[EXE 0x…]` (user decision; converting them is mechanical either way).
4. **No history in code**:
   - no dates, play-session run ids, agent or branch names, commit hashes;
   - no "the port had / used to / was wrong / previously";
   - no "the user" (meaning the developer);
   - no plan, REPORT, SPn or memory-file pointers;
   - no `research/` paths.

   The story goes in the commit message; the fact goes in docs/formats. Measured today: 341 date lines, 41 run ids, 98 agent or branch names, 5 hashes, 474 plan/REPORT/SP pointers, 111 research paths.
5. **Pointers** cite a formats file and section (`see formats/telltale/chore.md "Location Info"`). Renaming a section means grepping for its title.
6. Rust keeps the mandatory `// SAFETY:` comments.
7. `TODO` only as `TODO(<area>): …`, matching an open item in that area file.

**Before and after, from real files at refactor1 HEAD:**

1. `packages/mcsm_chore/lib/src/mixer.dart:849–859`

   Before:
   ```dart
   /// So a lower-priority chore whose resource keys `additive` 1 (mask 0)
   /// holds a prop's attachment against every chore above it: Ep108's free
   /// walk keeps Lukas's journal in Slab's hands under the use_Slab blocker's
   /// `skM1_idle_gladiatorHoldsLukasJournal`, whose clip attaches it to
   /// "GladiatorMaleA" (no such agent; the port had detached it to the scene
   /// origin, run 20261101-195923 dumps 8, 9). The exe: the idle played over
   /// the free walk at priority −999, −500 or 0 (even with the free walk at
   /// contribution 0.3, or a live GladiatorMaleA agent) leaves the book on
   /// Slab; at −1000 (one group, the idle last) or alone it detaches it; over
   /// a top-level Slab book idle (no additive) at 0 the higher one wins either
   /// way round.
   ```
   After:
   ```dart
   /// A lower-priority entry keyed `additive` 1 (mask 0) keeps a prop's
   /// attachment against every chore above it; alone, or as its own group,
   /// it detaches it [ORACLE ep108a Slab holding Lukas's journal].
   ```

2. `packages/mcsm_game/lib/src/session.dart:997–1008`

   Before:
   ```dart
   /// Raises the render-skip counter (`[0xdd3d80]`) to at least [n] frames:
   /// `RenderDelay(n)`, `CameraActivate` (1), a popped "Chore" layer (1),
   /// LoadGame (3). The exe consumes one per frame, so a hold is n frames of
   /// whatever rate it runs at. Its holds were made for 60: a dialog's camera
   /// cut hides an 82 ms master-cut gap there under CameraCutDetector's
   /// RenderDelay(4) and the cache's RenderDelay(1) [ORACLE 2026-10-26: Ep105
   /// `amb_killZombieOlivia_1` at 1/60 s, both phases: no gap frame drawn],
   /// while at the port's 90–120 frames a second the same five frames ended
   /// mid-gap and two frames of the reverted visibility and the stale
   /// `cam_cutsceneChore` were drawn (run 20261025-104612 dump 4). So a hold
   /// also lasts at least n/60 s of game time; at 60 or fewer frames a
   /// second the frame count alone decides, as in the exe.
   ```
   After:
   ```dart
   /// Raises the render-skip counter to at least [n] frames [EXE 0xdd3d80]
   /// (RenderDelay(n); CameraActivate and a popped "Chore" layer 1; LoadGame 3).
   /// The exe's holds assume 60 fps, so a hold also lasts n/60 s of game time;
   /// above 60 fps a master-cut gap would show [ORACLE ep105 amb_killZombieOlivia_1].
   ```

3. `packages/mcsm_look_scene/lib/src/look_attach.dart:469–477`

   Before:
   ```dart
   // Every agent that may cast into [l]: `Cast Shadow` is keyed at run
   // time (Ep108's lava race `amb_leapOverMoat_1` turns Em's and Nell's
   // off from 6.0 to 9.5 s, so in the exe only Jesse casts there [ORACLE
   // 2026-11-02, Wine apitrace, ep108a: one shadow map, Jesse's sets];
   // the port drew Em's shadow onto the final chamber's floor from the
   // light switch at 6.18 s on, run 20261101-195923 dump 12), and an
   // agent off at load may be turned on later: the lists take the
   // cast-group test only and [TtShadows.castNow] reads the agent's
   // current look each frame.
   ```
   After:
   ```dart
   // Every agent that may cast into [l]. `Cast Shadow` is keyed at run time,
   // so the lists apply only the cast-group test and [TtShadows.castNow]
   // reads the current value each frame [ORACLE ep108a amb_leapOverMoat_1].
   ```

4. `apps/mcsm_player/lib/src/app/realtime_mode.dart:614–619`

   Before:
   ```dart
   // P, [ and 1–8 belong to the player (no S1 input map binds them); the
   // speed keys only while the panel is open. Bare digits had set the game
   // to 2–5× in play: a finger slipping from W/A/S/D onto 3 or 4 sped
   // scenes up three- and fourfold until 1 was pressed (run
   // 20261027-213511: route dt 3× the frame's from 4660.6 to 4669 s, 5×
   // from 1935 s, 3–4× from 5851 s; the user's "incredibly sped up" scenes).
   ```
   After:
   ```dart
   // P, [ and 1–8 are the player's (no S1 input map binds them). Speed keys
   // work only while the panel is open, so a stray digit can't change speed.
   ```

5. `packages/mcsm_audio_out/native/mixer/src/engine.rs:945–952`

   Before:
   ```rust
   /// Real time: whether stream source [s] can serve [frame] (and the block
   /// after it) now; when it can't, a tap is cued there (stream_cue) so it soon
   /// can. A sound that starts in a stream waits for this: FMOD 1.06 holds a
   /// stream that isn't ready (the oracle's streamed stinger: the timeline held
   /// ~0.2 s at its start, then the audio from its first sample), and a start
   /// offset past the stream's head (a loop's random start) read ~0.4 s of
   /// silence while the feeder sought there (run 20261027-213511: bursts of
   /// "audio stream underrun" as walla and ambience loops started).
   ```
   After:
   ```rust
   /// Real time: whether stream [s] can serve [frame] and the next block; if
   /// not, cues a tap there (stream_cue). A sound starting in a stream waits,
   /// as FMOD 1.06 holds a stream that isn't ready [ORACLE streamed stinger].
   ```

### 4.6 Enforcement

**A lint in the repo:** `tools/lint` (pure Dart, run as `dart run tools/lint/bin/lint.dart`). It has five checks:

- **Size.** It fails on our own files over 1,000 lines and warns over 500, with the exclusions in 4.1. It warns on functions over 150 lines: Dart through the analyzer AST, Rust through a brace-matching scan.
- **Comments.** It flags history patterns: `20\d\d-\d\d`, run ids, `fix-[a-z]+\d*` and the agent-name list, hashes, "the port had", "previously", "used to", plan/REPORT/SPn/memory pointers, `research/` paths, dated or free-text tags, and comment blocks over 12 lines (headers over 20).
- **Docs.** It checks:
  - memory and area file sizes; state.md's 60 lines;
  - quirk and known-difference frontmatter and unique IDs;
  - no absolute home or volume paths;
  - optionally, a deny-list of private strings read from `private/lint-deny.txt` when that file exists, so the list itself stays private.
- **A ratchet baseline** (`tools/lint/baseline.json`). It records today's violations per file. The gate fails when a file's count grows or a new file appears with violations. Each restructure phase lowers the baseline. Once a package is clean, its entry is removed and the check is strict there.
- **`same_code`** (`tools/lint/bin/same_code.dart <base> <head>`). It compares every changed file's token stream with comments and whitespace removed: the Dart scanner, and a small string-aware lexer for Rust, shell and GLSL. If they are equal, the commit cannot change behaviour, so a comment-only landing needs no corpus run.

**In the gate:**

- run the lint first in land-gate.sh / land-gate-corpus.sh, right after `dart pub get` (cheap, fails fast);
- add `dart analyze` at the workspace root (today only the player is analysed);
- add `cargo clippy -D clippy::undocumented_unsafe_blocks` (today it runs only in the paused CI).

The gate scripts stay with the coordinator, which is private. The lint lives in the repo, so agents can run it before handing in.

**In the agent brief:** a "Code" section, three lines: the limit, the comment rule, "run the lint before handing in". (See 5.)

---

## 5. Agent brief

Today's brief runs 152 lines and 25 sections. They were appended by date, several contradict each other (VM vs Wine oracle, GLES vs Vulkan, 3 vs 8 agents), and it repeats the memory rules. The new split:

- `docs/memory/rules.md` (public) holds the neutral rules (1.2).
- The brief (private, in the coordinator directory) is a short wrapper:
  - read rules.md and the area file;
  - the machine-specific paths and locks;
  - the per-task part.

Proposed brief, about 60 lines, with the same safety rules. Machine values are placeholders here; the private copy fills them in:

```markdown
# Brief for mcsm agents

Read before starting: CLAUDE.md, docs/memory/state.md, docs/memory/rules.md (binding), and the
docs/areas/ file for your area. Facts about the game: docs/formats/. Fidelity to the shipped exe
beats convenience; fix the general cause and sweep other episodes for it.

## Where you work
- Worktree: `git -C <repo>/data/work/c2-src worktree add <repo>/data/work/src-<name> -b fix-<name> main`
  (refresh c2-src's main from the repo first). `dart pub get` at its root before any dart run/test.
- Build mirror: <repo>/data/work/mcsm-<name> (APFS clone of the mirror named in your task, then
  clear .dart_tool/hooks_runner and flutter_build caches; sync with apps/mcsm_player/tool/sync.sh).
- `touch .in-use` in both now; remove both at the end. Evidence in <repo>/data/evidence/<name>/.
- Never build or run in mcsm-head, head-src, mcsm, or the c2-src working tree. Never write into
  live slices: reslice into your own dir, as small as proves the fix.

## Shared machines
- The machine may be in use for play. Players you start run unattended and silent
  (`--background=on --saves=off`), one at a time, never over the user's screen.
- Never kill by name (pkill/killall, anywhere). Record PIDs; kill only yours.
- Heavy steps: `<coord>/heavy.sh <cmd>`. Timed runs: `<coord>/measure.sh <cmd>`, ≤ 10 min each.
  Wine oracle: `<coord>/winelock.sh <name> <cmd>`; never bare wine/winedbg; VMs stay paused.
- Long jobs: one run_in_background job, bounded; no waiter shells, no `pgrep -f` loops;
  observed Dart runs get `--no-pause-isolates-on-exit`.
- Disk: check `df -h <repo>/data` before big steps; stop and report under 10 GB; stay under ~6 GB.
- Remote hosts and their paths: private/machines.md. Work only in your agent directory there.

## Verifying
- "Fixed" = reproduced at the user's exact moment (exact replay), frames recorded and looked at
  before and after, real time for rendering. Visual claims need a side-by-side PNG (exe | main | fix).
- The user's evidence beats an inferred "the exe does the same"; faithful needs oracle or traced
  proof on the same choice branch. Use the oracle only when it settles something.
- Every bug in your task ends fixed or proven faithful. Faithful → a docs/quirks/ entry.
  Comparison-only residuals → docs/known-differences/.
- Game-touching branches: commit, then `packages/mcsm_game/tool/corpus_ws.sh check <worktree> --gate`;
  list intended divergences in <coord>/expected/mcsm-<name>.txt. D1 and fingerprints stay
  unchanged unless intended.

## Code and docs
- Files under 1,000 lines (aim ≤ 500); comments short, the why, sources as tags, no history;
  run `dart run tools/lint/bin/lint.dart` before handing in.
- New native code is Rust; infrastructure from established libraries.
- Confirmed facts go into docs/formats (tagged); behaviour changes into the area file. Rewrite,
  don't append.

## Commits
- Small commits on fix-<name>, as the user, plain English, no Co-Authored-By/Claude trailer.
  Never push; never commit to the main repo. Don't reformat shared files.

## Report (your last message)
Per item: cause (file:line, exe address, data), fix commit, how verified. Then: commits,
reslice needed?, tests run, decisions for the user. Compact.

## This task
<bug list, dumps, mirror to clone, area>
```

The per-incident history sections are dropped, because the rule each one produced is in rules.md:

- the "Disk 77 GB" note;
- the 10-23 VM harness section;
- "Linux renders through GLES";
- the tri1 window story;
- the 10-18 "fixed means seen fixed" story.

---

## 6. Phases

Order: the cheap, docs-only phases first. That way the code phases already work under the new rules, the lint and the area files. Every phase lands through the normal gate. Sizes are given as files and agents, not time.

| phase | what | size | how behaviour stays identical | collision handling |
|---|---|---|---|---|
| **0. Decide** | The user answers section 7. refactor1 lands first; it is a prerequisite. | — | — | — |
| **1. Privacy and hygiene** | Create the private repo and `private/`. Move machine setup out of memory. Env vars for hosts, root, VM user and password in tools/oracle scripts, harness.dart and corpus_ws.sh. Change the VM password. Add `.claude/` and `private/` to .gitignore. Make the absolute paths in known-differences and mods relative. | 1 agent; about 25 scripts, 5 docs | Scripts: one harness session and one corpus_ws sync with the env set must behave as before; same commands, same hosts. Docs: no code changed. | tools/oracle is shared with S2 harness tracing. Land phase 1's script part in one small landing while no oracle-script branch is open, or have the S2 harness agent rebase on it (the change is mechanical). |
| **2. Memory and docs curation** | 2a: write rules, decisions, goals, state and the 11 area files; delete the 100 old files; new CLAUDE.md; rewrite memory links in docs. 2b: formats legend, tag normalisation, strip narrative and history, split visual / engine-api / narrative, add port/ formats, move the missing addresses in. 2c: quirks and known-differences to ID files (plus the private wishlist and row map); trim specs; delete plans and reports; clean research/ (move reused scripts into tool/, rename data/research). | 3 agents in parallel (2a, 2b, 2c touch disjoint files); 2b is the largest (700 KB) | Docs only, except 2c's script moves and the data/research rename, which change test paths: those packages' tests must pass. Docs-only landings skip the corpus with a stated reason. | S2 research writes formats/enlighten.md and an S2 status file. s2h2's docs land before 2b starts on that file, or s2h2 adopts the new layout (formats/s2/, the area file s2.md). From the moment 2a lands, every agent writes status into the area files, and the brief says so. |
| **3. Lint and gate** | tools/lint (size, comments, docs, baseline, same_code); hook it into the gate; workspace `dart analyze`; clippy in the gate; the new brief. | 1 agent; about 10 new files | The lint only reads. The baseline is today's state, so nothing fails at once. | none |
| **4a. Verbatim code splits** | Every V row of 4.3 (the 22 non-test files and 3 tests over 1,000) and the folder layouts of 4.4. One branch per package group: (i) mcsm_math, mcsm_snap, Rust mixer; (ii) chore, runtime, flow; (iii) look, look_scene; (iv) game, player; (v) tools/mcsm, convert, game tools. | 5 agents, sequential or 2 at a time (by gate capacity) | Pure moves: `dart analyze` clean, package tests, the Rust mixer parity test (`native_parity.dart`, `cargo test`), the corpus gate set "same", D1 `d1_check.sh compare` byte-identical, route_bench fingerprints unchanged. Slicer moves: reslice the treehouse and one episode into the agent's own directory and `diff -r` against the live slice (identical except the manifest's tool commit). | Group (iv) touches mcsm_game, which S2a will extend; S2a waits for the restructure (already in the goal). mcsm_enlighten is not touched. Each group lands before the next starts in the same package, to avoid rebasing moved code. |
| **4b. State objects and run-state classes** | The S rows: GameSession field groups, TtShadows and LookBinding state, runSlice → SliceRun, walk → _Walk, episode_probe/episode_check, realtime `_tick` and `build`, scene_binding `apply`. | 3 agents, after their 4a group has landed | Not verbatim, but mechanical. The same invariants as 4a, plus the full corpus (100 min, not just the gate set) once per landing, and the slicer diff for runSlice and walk. | Same as 4a |
| **5. Comment cleanup** | Per package, after its 4a/4b landing. Apply 4.5; remove history; convert tags; tool headers → `--help`; code citations of research/plans/memory → formats sections. Lower the lint baseline to zero for the package. | Same package groups; the agent that split a package also cleans it, in separate commits | `same_code` proves each commit is comment-only, so no corpus run is needed for these commits. Touching `--help` strings is code, so those commits run the package's tests. | none beyond 4a's |
| **4c (optional). Soft target** | Split the 58 files between 600 and 1,000 where cohesive seams exist | as wanted | same as 4a | — |
| **6. Re-prune after the S2 port** | Fold S2 work into the area files, refresh state.md, re-check the formats tags, consider the 800-line hard limit | 1 agent | docs only | — |

**Why this order:**

- Phases 1–3 are docs and tooling. They don't touch shipped code, so they can land while S2 research continues.
- The lint lands before the code phases, so the code phases can ratchet it down.
- Splitting before comment cleanup means each moved block is cleaned once, in its final file.

**Keeping landings fast during the code phases:**

- Each landing is one package group.
- Comment-only commits skip the corpus by `same_code`.
- Verbatim-move commits rely on the gate set plus D1. The full corpus runs only for 4b.

The general landing-speed work named in the goal (why gates and re-baselines take long) is not designed here, beyond the mods-row fix (2.5), one sentence per line (2.4) and `same_code` (4.6). It needs its own look at the gate scripts and the corpus.

---

## 7. Decisions for the user

1. **The size limit.** A hard 1,000 lines, gate-enforced, for all our own code including tests, Rust, shell and shaders, with a soft target of 500 as a warning. Lower the hard limit to 800 at the post-S2 re-prune? (Proposal: 1,000 now, revisit after S2.)
2. **Where private material lives.** A separate private git repo checked out at gitignored `private/` (proposed), or a plain gitignored folder in data/ with no history.
3. **The pushed history.** (a) Keep the GitHub repo private and clean forward (proposed now); (b) rewrite history with hash churn everywhere; (c) later, publish a fresh public repo from a squashed snapshot. Also: change the VM password (proposed regardless).
4. **The mods list.** Split into public `docs/quirks/` (neutral exe-faithful findings, agents add them automatically) and a private wishlist in your words (proposed), or make the whole list private.
5. **Your quotes.** Drop them from the public repo and record decisions neutrally with dates (proposed). Should they be kept in `private/user-notes.md` or not kept at all?
6. **Old plans, reports and research.** Delete them from the tree, with git keeping them (proposed), or copy them into the private repo as an archive.
7. **The exe address form in code.** Accept the bare `(0x…)` as short for `[EXE 0x…]` (proposed; 2,134 places), or convert everything to the tag.
8. **Phase 4b.** Approve the non-verbatim state-object and run-state refactors of GameSession, TtShadows, LookBinding, runSlice, SliceWalk.walk, the probe and check tools and realtime `_tick`. Without them those files stay at about 550–700 lines of fields or long functions.
9. **`.claude/`.** Ignore it entirely, or track `settings.json` (it holds the Bash-description hook).
10. **Identity in the repo.** Keep the default engine-release repo name in fetch.sh/fetch.ps1, or move it to `.env`. Regenerate the engine patches without the personal `From:` line?
11. **The gate scripts.** Keep them private with the coordinator (proposed; they hold machine paths), or version their neutral parts in the repo.
