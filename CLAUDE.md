# mcsm — Minecraft: Story Mode on prismarine

A faithful reverse-engineering port of Minecraft: Story Mode S1 and S2 (Telltale Tool) to our own engine on Flutter GPU, built on prismarine (our toolkit, pinned by commit).
Original assets are converted to editable formats; the game's own Lua runs on our engine over our flow format.
Fidelity to the shipped exe beats convenience.

## Read first
- [docs/memory/state.md](docs/memory/state.md) — where the project is now, what is live and in flight (one page).
- [docs/memory/rules.md](docs/memory/rules.md) — how to work here: shared machines, git and landing, verification, autonomy, engineering. Binding.
- [docs/memory/writing.md](docs/memory/writing.md) — the writing rules for every text a person reads. Binding.
- [docs/memory/decisions.md](docs/memory/decisions.md) and [goals.md](docs/memory/goals.md) — what is decided, what is wanted.
- `docs/areas/<area>.md` — how a part works, its code, how to check it, open items:
  [pipeline](docs/areas/pipeline.md) (reading, converting, slicing) ·
  [runtime](docs/areas/runtime.md) (Lua, dialogs, chores, session, saves, snapshots) ·
  [look](docs/areas/look.md) · [audio](docs/areas/audio.md) ·
  [player](docs/areas/player.md) (app, launcher, debug tools, recordings) ·
  [engine](docs/areas/engine.md) (patched engine, the scene layer, platforms) ·
  [perf](docs/areas/perf.md) ·
  [testing](docs/areas/testing.md) (D1 reference, routes, corpus, episode check, landing gate) ·
  [oracle](docs/areas/oracle.md) (the shipped exe under Wine) ·
  [episodes](docs/areas/episodes.md) · [s2](docs/areas/s2.md).
- `docs/formats/` — traced facts about the game's files and exe, each with a source tag.

## Layout
- `packages/` — our libraries (telltale reader, converters, chore engine, runtime, look, audio, Lua, flow, game); `apps/mcsm_player` — the player; `tools/mcsm` — CLI (unpack, convert, slice); `private/oracle` — exe harness.
- `third_party/` — vendored, patched upstream code (patch lists inside); `research/` — scripts behind formats facts; `docs/superpowers/specs/` — design specs.
- `data/` (or `$MCSM_DATA`) — converted data, live slices, runs, evidence; gitignored. `private/` — the private repo (machine setup, gate scripts, wishlist); gitignored.

## Hard rules
- Raw game data never goes into git: `s1/`, `s2/` and anything extracted from them or only converted to another format (slices, converted meshes, textures and audio, frames of the game as it renders). Works we made from it may, such as renders composed and graded in our own style, edited art and logos: the app's icon, `docs/logo.png` and S1's episode art in `mods/ui/s1/textures/`.
- Commit by pathspec only; commits carry no Co-Authored-By or Claude trailer.
- Never kill processes by name; never write into live slices or another worktree; one player at a time on the Mac.
- Our code files stay under 1,000 lines; comments say why, cite sources as tags, carry no history.
- Design work goes brainstorm → spec → plan → implementation, without check-ins except for real product decisions.

## Keeping docs current
Update the file that owns a fact instead of adding a new one: rules, decisions, goals and state in `docs/memory/`, behaviour in `docs/areas/`, traced facts in `docs/formats/`.
Rewrite, don't append; no new status files; history belongs in git.
