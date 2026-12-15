---
name: rules
description: The durable rules for how work is done on mcsm — shared machines, git and landing, verification and fidelity, autonomy, engineering, docs
type: feedback
---

# Rules

These rules bind every session and every agent.
Machine-specific values (hosts, paths, lock scripts) are in the private brief, not here.

## Safety on shared machines

- The Mac is also the owner's play machine: assume a game session is running while agents work.
- Agents run one player at a time on the Mac, one after another, never in parallel.
- No deliberate GPU or CPU load next to a player on the Mac; load tests run on the workstation.
- Never kill a process by name (`pkill`, `killall`, `pgrep -f … | xargs kill`), on any machine.
- Record the PID of anything you start and stop only that PID; a stray process you did not start is reported, not killed.
- Players started by scripts run unattended and silent (`--background=on`, `MCSM_BACKGROUND=1`): no focus, no pointer, no window over the owner's screen.
- Real-time runs that measure or reproduce pass `--saves=off` (or replay a route with a recorded start), so they never write into the owner's save store.
- Tools run under Wine or CrossOver on the Mac show no Windows dialogs: suppress error boxes and exit cleanly after writing results.
- Wine on the workstation runs only through the project's oracle scripts and lock, never a bare `wine` or `winedbg`.
- The Windows VMs stay paused unless a question needs one; resume one only for that question and pause it after.
- Never build or run in the owner's play build, its worktree, the shared clone's working tree or another agent's worktree.
- Never write into live slices; reslice into your own directory, as small as proves the change, and say that the live slice needs a reslice.
- Heavy steps (builds, real-time runs, reslices, full suites) go through the machine's heavy-job lock; timed runs go through the measure lock and stay under about ten minutes each.
- Long jobs run once in the background with a bound (timeout, frame cap); no waiter shells, no `pgrep -f` loops; wait on a recorded PID or an output file.
- Observed Dart runs (`--observe`) get `--no-pause-isolates-on-exit`, and none may be left behind.
- Check free disk before big steps and stop and report when it runs low; free space with the coordinator's clean-up script of the private repository, not by hand.
- Mark your worktree and mirror with `.in-use` while working and remove the markers when done.
- Every shell call carries a short description of what it does.

## Git and landing

- `main` is the only long-lived branch.
- An agent works on `fix-<name>` in its own worktree of the shared scratch clone, branched from `main`.
- Agents commit on their branch, in small commits with plain-English messages in the style of the log.
- Commits are authored as the owner and carry no Co-Authored-By or Claude trailer; this project rule overrides any harness default.
- Agents never push and never commit to the main checkout.
- The coordinator lands a branch: cherry-pick an explicit range of its new commits onto `main` in the landing worktree, run the gate, fast-forward `main` only on `GATE OK`, push `main` to origin, then delete the branch and worktree.
- A landing chains every check with `&&` and merges only on the gate's own success; never on a grep that can also match a failure.
- Pushing `main` after a passing gate is routine; any other outward action (publishing, a new remote, a release) needs the owner's word.
- Commit by pathspec only (`git commit -- <paths>`); check `git status --short` first and never include a file you did not change.
- The owner stages their own edits in the main checkout: never sweep them into a commit; if one slips in after a push, revert it in a new commit and restore their state.
- Never rewrite pushed history.
- Raw game data never enters git: not `s1/`, `s2/`, nor anything extracted, decrypted, captured or recorded from them, nor anything only converted to another format (slices, converted meshes, textures and audio, frames of the game as it renders).
- Works made by us from game data may enter git (the owner, 2026-12-01): renders composed and graded in our own style, edited or composed art, logos.
  The app's icon and `docs/logo.png` (a prismarine warrior's head rendered by `apps/mcsm_player/tool/make_icon.py`) and S1's episode art in `mods/ui/s1/textures/` (`apps/mcsm_player/tool/episode_art/`) are such works.
- `data/` (or `$MCSM_DATA`) is gitignored; footage, oracle captures and evidence stay there.
- Personal and machine material (hosts, accounts, paths, the owner's own words and wishes) lives in the private repo at `private/`; `dart tools/lint/lint.dart privacy_check` must pass for the public tree.

## Verification and fidelity

- Fidelity to the shipped exe beats convenience: find the general cause in our converters, slicer, runtime or look and match what the exe does.
- Fix the general cause, then sweep the rest of the episode (headless probes, the slice's audit and unresolved lists, the run's warnings) and other sliced episodes for the same cause; report what the sweep found.
- A reported bug ends only as fixed, verified at the reported moment, or proven faithful with exe evidence (oracle frames or state, traced code).
- "Not settled", "not compared" and "needs a feature" are not end states: build the feature, run the exe check; leftovers go straight back to an agent.
- Residuals found only by frame comparison (a few levels, a few pixels, a frame of timing) are recorded as known differences, not chased.
- "Fixed" means reproduced at the reporter's exact moment (exact route replay), frames recorded and looked at before and after.
- Rendering and animation fixes are verified in real time (consecutive or recorded frames), not only with offline captures.
- A visual "fixed" or "faithful" claim needs a side-by-side PNG at the marked moment (exe | main | fix, the marked region visible), looked at before reporting.
- For a small detail (eyes, a prop, a line of text), crop and zoom the side-by-side on that detail.
- The reporter's evidence beats an inferred "the exe does the same"; a faithful claim needs oracle or traced proof on the same choice branch.
- Footage is evidence only for the branch and choices it shows; name the branch of every reference.
- Use the oracle only when the question is what the shipped game does and our data and code cannot settle it; an obvious our-side bug needs no exe comparison.
- Faithful findings from a report get a quirk entry in `docs/quirks/` with their evidence and a patch idea; the port stays faithful by default.
- Cut jumps (camera or animation snaps at cuts) get a quick data or exe check; deep investigations only when the check points at us.
- Verification has a budget. While working, run only the narrow check that covers the change or the failure: one
  test, one window, one capture, one digest time. Run the full verification the brief gives (captures, digests,
  fingerprints, suites, measurement rounds) once, after the last code change. A failed full pass is debugged with the
  narrow check and runs once more at most. If the second full pass still fails, hand back with what fails and its
  first difference; do not loop. A suspected flake gets one repeat of the failing item alone.
- Measurement follows the same budget: two or three back-to-back pairs, stopped as soon as the direction is clear, and
  no new rounds after a fix unless the fix is what is measured.
- Don't regress what works: the D1 reference and route fingerprints stay identical unless a change means to move them, and the report says why.
- Landings run the land gate (`land-gate.sh`); the regression corpus gate set (`land-gate-corpus.sh`, about an hour) runs at the end of a major behaviour-changing effort (sim, chore engine, runtime, Lua bindings, slicer output), which lists every intended divergence in its expected note.
- A range that `dart tools/lint/lint.dart same_code` proves comment- or layout-only needs no corpus run.
- Middleware numerics (Enlighten and similar SDKs) use ordinary IEEE float maths and are accepted within a tolerance against the oracle; game logic (Lua, chores, dialog) stays exact.
- A native library's own start-up gets a test against the real library, not only fakes.

## Autonomy and communication

- Run brainstorm → spec → plan → implementation without check-ins; record each ruling in the spec, plan or report.
- Ask only for real product or taste decisions not covered by `decisions.md`, money or accounts, anything irreversible or outward, and deletion of the owner's data.
- While an agent implements, send it only decisions, rules and real blockers, not report or measurement requests; reports come at the end.
- Pass a concern about something (for example "it feels slow") on to the agent as part of its goal, not as a reporting task.
- No time estimates in plans or reports; say what is done and what is next.
- Every text that a person reads, reports and commits included, follows the [writing rules](writing.md).
- Agent reports are compact: per item the cause (file:line, exe address, data), the fix commit and how it was verified; then commits, reslice needed, tests run, decisions for the owner.
- A play-test report is reproduced from its dump folder (state, screenshot, route) with `--route=<dump>/route.jsonl --start-at=t:<time>`.

## Engineering

- The port reproduces the game from its own data and code: converted data keeps everything the original had, and game logic runs as the game's own Lua on our engine API, never hand-ported into Dart.
- Season differences live in the declarations of `mods/base/` and the UI mod's `menu.yml`, or in the presets of a traced exe that a season's `engine` selects; code holds no season or episode name, which `dart tools/lint/lint.dart game_names` checks.
- Never hard-code a data path: use `mcsmPath(...)`, `convertedSlice(...)` or `$MCSM_DATA`.
- New native code is Rust, built by the package's own build hook through `prismarine_cargo`; vendored third-party C stays C behind a thin Rust wrapper; no C or C++ of ours.
- `unsafe` Rust only at the FFI edge, each block with a `// SAFETY:` comment; clippy denies undocumented unsafe blocks; Miri runs over the crates' unit tests.
- No allocator of our own; real-time code allocates nothing by design and uses established lock-free queues.
- Code a frame runs does not allocate (the owner, 2026-11-15). The alloc lint (`dart tools/lint/lint.dart alloc`) lists every place the frame's entry points reach that does, and its per-package counts only fall: a place that must allocate carries `// alloc: <reason>` in words, a function a steady frame does not run `// alloc-cold: <reason>`. New per-frame code keeps its storage (`prismarine_kept`, typed lists, values set in place); a count that grew fails the landing gate.
- General infrastructure (audio I/O, queues, codecs, compression, hashing, platform glue) comes from established, maintained libraries; our own code is for the game's formats and traced behaviour.
- A library on a fidelity path (decoders, maths) must be proven bit-identical, or it stays out.
- Community reverse-engineering work is reference only: read it, cite it, never vendor or translate its code; keys and constants are facts and may be used.
- Game maths goes through `prismarine_math` (the Rust `libm` crate and its Dart port) or the exe's UCRT functions in `mcsm_math` for anything beyond `sqrt`, `floor`, `round`, `abs`, `min`, `max`; no fused multiply-adds.
- The audio render is prismarine's engine: a change to its Dart render is made in its native render too, in the same float order, and the engine's maths in `dmath.rs` and `libm.dart` change together (prismarine's rules). mcsm's parity sets (`native_parity.dart`) must stay bit-identical.
- The `telltale` package imports no `dart:ui`, Flutter or `dart:ffi`.
- Files of our code stay under 1,000 lines (hard) and aim for 500; no new thousand-line files.
- Comments say why, cite sources as tags, and carry no history, dates, run ids, agent names or plan pointers; public code names no exe addresses.
- Dart code is kept `dart format`ted and Rust `cargo fmt`ed, and new code adds no analyzer, clippy, size or comment findings: `dart tools/lint/lint.dart code_shape` and `dart tools/lint/lint.dart analyze` pass before hand-in.
- Performance work targets the heavy (crowd and mesh) scenes, makes structural changes first and keeps frames byte-identical; no chasing microseconds once those land.
- Whatever can be instanced is instanced where it measures faster, with frames byte-identical.
- 3D renders at native resolution by default; the render scale is the player's own option (decisions, 2026-11-19), never a default under 100 % without the owner's word.
- A player's setting goes in the main menu's Settings tabs, saved with the player's options or the game's prefs; debugging tools go in the F1 panel and the pause menu's Developer page, behind Enable Developer Options.
- Keep formats editable and round-trippable (typed JSON, flow, glTF, Lua source or bytecode with a decompiled view).

## Docs and memory

- Update the file that owns a fact instead of adding a new one: rules, decisions, goals and state in `docs/memory/`, how a part works in `docs/areas/`, traced facts in `docs/formats/`.
- Rewrite, don't append: no dated "Update:" sections, no "(was X, now Y)"; history belongs in git and commit messages.
- No new status files: a finished piece of work changes its area file's "How it works" and "Open items".
- `state.md` stays one page and is rewritten whenever a landing changes what is live or in flight.
- Traced facts about the game go in `docs/formats/` with a source tag from the [legend](../formats/README.md) (`[EXE …]`, `[ORACLE …]`, `[SRC …]`, `[LOCAL]`, `[INF]`); area files link to them.
- Public docs state rules and decisions neutrally, without quotes or attributions.
- Evidence (side-by-sides, oracle frames, logs) goes in `data/evidence/<name>/`; delete raw intermediates before handing back.
