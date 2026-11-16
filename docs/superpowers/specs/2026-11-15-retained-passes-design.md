# Retained passes

## Goal

Allocation on the playtest route (ep201, 400–428 s, the release player) from ~1.8 MB a frame (~180 MB/s) to 0.75 MB or less, then to the floor: what crosses isolates and what the game's scripts make (owner, 2026-11-15: "we must go as low as we can, even if it means restructure").
Frames, plans, events and audio stay byte-identical throughout.
After it lands, allocation on per-frame paths is a defect unless necessary, checked by an allocation lint (its own spec).

## Where it stands

The 2026-11-14 design ([retained frame state](2026-11-14-retained-frame-state-design.md)) kept the parts each stage reuses: draws, blocks, layers, rows, poses.
Per frame by call site (the profile player with `alloc_sites --once`, 1.68 of the GC log's 1.86 MB): the build 0.80, the UI 0.47, the sim 0.41.
No site is above ~0.02 MB a frame any more: the rest is the shape itself.
Each stage still makes its whole output every frame and then finds most of it unchanged: the builder makes every pass, its draw list, its resource maps and the frame's maps, then compares draws with its keeps; the codec compares passes with the last ones; the reader and runner make state for whatever arrives as a new object.
The frame-to-frame comparison is right; making the thing compared is the cost.

## Design

**Published objects are immutable and kept.**
Anything a plan holds (a pass, its draw list, a draw, its resource maps, a row set, the frame's target, buffer and role maps, a block) is never written after the plan is handed on.
A kept one is the same object next frame exactly when its content is the same, so equal content means the same object, and every consumer (the codec, the reader, the runner's caches) compares by identity only.

**Building happens in slot scratch.**
Each pass position (a slot: the pass name and its occurrence in the frame) owns the scratch its pass is built in: the draw list, sort keys and items, the blocks and textures it offers, its row lists.
A pass builder fills scratch; publishing compares scratch with the slot's last published object and gives that object again when they match, a copy when not.
The comparison walks values the builder computes anyway (draw objects, block bytes); nothing per frame is made to compare.

**The frame's maps are kept.**
Targets and buffers are kept maps published again while their entries hold (the codec already writes −1 for the same targets object; buffers alike).
The role map (`frameBlocks`, new bytes most frames) rotates through three kept maps, as the runner keeps three frames in flight; a plan's role map is valid until the third plan after it.

**Inputs only on a miss.**
A draw or dispatch whose keep holds is not built: its resources, maps, names and states are made only when its kept form misses (mesh draws do this already; the full-screen and compute draws, texts, particles and UI views move to it).

**The codec moves kept objects only.**
A kept pass changes in place on the reader: a few draws (an edit), its whole draw list (a reshape), and now its rows (a rows reshape: `allDraws` follows the pass version instead of a `late final`); a kept dispatch whose resources changed is edited the same way.

**Crossings go through native rings, not copies** (owner, 2026-11-15).
Isolates share no Dart objects (a send copies its graph), but they share the process's native memory.
A crossing that repeats every frame (the plan message, the sim's snapshot) writes flat records (numbers, bytes, string ids; no Dart objects) into a slot of a ring in native memory; a message of one integer hands the slot to the reader, who reads it in place and hands it back when done.
Each slot has one owner at a time: the writer takes the next free slot (waiting only when the reader still holds every other one), so with three or four slots the two sides almost never meet.
The pose store and the plan's role blocks are rings of this kind already; the plan's tapes and new blocks, then the snapshot (the builder's part written once and read by the builder directly, the UI's slim part beside it), move to them.

**The runner keeps per published object.**
State per draw, dispatch and pass is made once per published object (stage inputs, access sets, pulled forms); Flutter GPU's per-frame objects (a `RenderPass` per pass, buffer views) come from per-slot pools where the API allows, and the rest is the engine's floor.

**The sim hands over without copies of copies.**
An agent state owns its mover values and refills them (the world copies the one value it keeps across frames, so no state's value escapes); the builder gets the sim's snapshot directly and the UI a slim one (what it reads: state order, movers, scenes, input), instead of the UI forwarding a copy.

## Phases

Each phase lands on its own, after its checks and a release measurement against the phase before.

1. **Frame context and slots.** `FrameContext` owns slots: a pass's draw list is slot scratch, published by comparison; kept targets and buffers; rotating role maps. Passes and dispatches the builder adds go through the slot.
2. **Pass code onto scratch.** The post chain, UI views and texts, particles, the main, G-buffer, cascade and shadow passes: their lists, keys, items and offered maps become slot scratch; full-screen and compute draws built only when their keep misses.
3. **Codec.** Rows reshapes and dispatch edits; the frame maps by identity; the plan's tapes and new blocks in a native ring.
4. **Runner.** Per-slot pools for buffer views; per-object state only for new published objects.
5. **Sim.** Mover values owned by states; the snapshot as flat records in a native ring, read by the builder directly and by the UI in its slim part; the extractor and property apply without per-frame maps. The poses first: the world delta's poses as records (agent, skeleton, block address, floats) in one typed list, each reader keeping one packed pose per agent and moving its address and a version in place; every reader that keys a cache on a pose object (the joint poser, the packed pose's own view, the UI binding's shared poses, the frame source's skinning) checks the version too, or an animated agent freezes.
6. **The UI's old scene binding** posing joints every frame for hosts that draw nothing: no longer applied (`Session.apply`); the drawn camera's facts for the review and the recorder come from the replica's world (`worldCamera`). The hosts and their `.fscene` loads remain (the scene list, run-time agents' nodes), to retire with the host sync.

## Checks

- Plan digests at six moments (single frames) and continuous ones (`--build-from=380 --at=383.4,405,425 --codec --digests`) equal to the build before; S1 plans; `plan_codec_test`, the chore engine tests (also with `MCSM_ARENA_POISON`), the snapshot and mirror tests; release captures equal to `cap-b4`.
- Per phase: the release player's MB a frame over 400–428 s from the GC log (two rounds against the build before), and the AOT profile with `--once` checked against the same run's GC log.
- The fast landing gate per landing; the corpus gate once, after phase 5.

## After

The no-allocation rule and its lint: a static check over per-frame code that lists every allocating construct (literals, non-const constructors, closures that capture, interpolation, records, iterators of non-lists, spreads, boxing into `Object`, `dynamic` or generic slots), each needing a marked reason, against a shrinking baseline; and a per-frame budget in the landing gate from the GC log of a headless build window.
