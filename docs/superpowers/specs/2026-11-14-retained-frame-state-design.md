# Retained frame state

## Goal

Release allocation on the playtest route (ep201, 375–430 s, 3600 × 2074) at about 50 MB/s, lower where it comes cheap (owner, 2026-11-14).
It was 1,260 MB/s on 2026-11-13's main and is ~790 MB/s after the first allocation batch: 4.5 MB a frame over three isolates (sim 1.76, plan build 1.36, UI 1.34) at ~175 frames a second.
50 MB/s is ~0.3 MB a frame in all.
Frames, plans, events and audio stay byte-identical throughout (plan digests, S1 plans, the corpus).

## Why

All isolates share one heap: a young collection stops the sim, the builder and the UI together, and its pause grows with what survives it.
At 790 MB/s the 64 MB young space fills every ~80 ms of allocation, about 6 collections a second of 5–10 ms each, and what survives is mostly per-frame structures that a kept consumer still holds (plan blocks, decoded plans, snapshots).

The allocation comes from one shape repeated on every side: each stage makes a fresh output every frame and hands it on.
The chore engine makes new layers, parts, maps and an `AgentState` per agent; the sim sends a whole snapshot that the UI copies again for the builder; the builder makes new passes, lists and records around its kept draws; the codec writes them and the UI decodes a new `FramePlan`; the runner makes per-pass inputs, iterators and closures to record it.
Nothing decided this shape, and it isn't the exe's: Telltale keeps its mixers, agents and render objects and changes them in place.
The decision of 2026-10-21 ("One heap, single writers") already asks for one writer per per-frame structure and zero-copy hand-overs.

## Design

Each isolate keeps the state it owns, per scope, and changes it in place each frame:

- **Per scope, one writer.** A structure that lives from frame to frame belongs to one isolate and one owner in it (an agent's chore layers to the engine's agent slot, a pass to the builder's pass slot, a draw's GPU bindings to the runner's draw state). The owner clears and refills it; nothing else holds it across a frame.
- **Scratch lives on its owner.** Lists, maps, sets and records a step needs for one frame are fields of the step's owner, cleared, not made. No set or list literal, `whereType`, spread or closure capturing a local on a per-frame path.
- **Only changes cross isolates, as flat bytes.** A message carries what changed since the last one in typed lists (ints, doubles, strings once) that die young on both sides; object graphs cross once (the codec's id table) and are named by id after. Bulk per-frame data that a consumer reads in place (poses now, constant blocks next) goes through native rings with one writer and released slots, never through a copy.
- **Snapshots and saves copy when taken.** Sim snapshots, saves and the snapshot diff copy the retained state at the moment they're taken; per-frame state doesn't stay immutable for them.
- **Math in place.** Hot math writes into the caller's storage (scratch `Float64List`s, vector_math's `setFrom`/`multiply` forms), with the exe's float32 rounding where it applies; no `Vec`/`Quat`/`Vector3` per step on per-frame paths.

## Phases

Each phase lands on its own after the byte-identity checks and a release measurement (rtgc: the route at 375–430 s with `--verbose_gc`; the AOT allocation profile for sites).

1. **Runner (UI, 0.85 MB a frame).** Per-run loads only for draws not seen before (no set literals over every draw), pass and stage inputs kept per draw or pass slot, the depth-store and pulled-pass walks over kept lists, kept rows and inline vertices bound from reused storage.
2. **Codec (UI 0.22 + build 0.16).** The reader keeps the decoded plan and patches it: a pass, its draw list and its resources are the same objects while the message says they hold; ints and doubles cross as transferable bytes; constant blocks are written by the builder into a native block ring the runner reads in place (released per frame), so no block is copied on either side.
3. **Snapshot (sim 0.13 + UI 0.14).** The sim sends the build isolate its part directly and the UI only what the UI reads; agent states cross as changes in flat lists, not maps of objects.
4. **Builder (1.1 MB).** Each pass keeps its plan, draw lists and resource maps per slot and refills them; the frame's culling, ordering and shadow views write into kept lists; per-agent views and rows reuse their storage.
5. **Chore engine (sim 1.5 MB).** Each agent keeps its layer, parts and `AgentState` from frame to frame (cleared, refilled); the gather and finish write into them; property mixes reuse their entries; the extractor and the property apply walk without iterators.

## Checks

- Plan digests (`route_plan --digests --codec` at six moments) and S1 plans unchanged; `plan_codec_test`, the chore engine tests, the snapshot graph test.
- The corpus gate at the end of phases 2, 3 and 5 (they change what crosses isolates or what the sim keeps).
- Per phase: release rtgc against the phase before (two rounds each, interleaved) and the AOT allocation profile (`aot.sh`), reported in [perf](../../areas/perf.md).
