# Collections at the frame's idle point

## Goal

The frame graph as smooth as the work allows: the Dart VM collects only where the frame has time for it, and a collection that must run is short (owner, 2026-11-16: "tweak gc as much as possible to *only* collect when we have time for it, like when frame is getting ready, so our frame graph is as smooth as possible").
Collections never change what the game computes: frames, plans, events and audio stay byte-identical.

## Where it stands (ep201 playtest route, 400–428 s, release, M2 Pro, B57 at ~0.59 MB a frame)

- 9 young collections in the window, each 40–140 ms, each a frame gap of that length (`gcframes.py`: the GC log's clock fitted to the frames').
  With less garbage they became rarer and longer: at ~1.8 MB a frame they were 5–12 ms, several a second.
- None runs in idle time. The player holds the VM in latency mode between frames (`GcPacing`) so the engine's idle notification never reaches it, because `Heap::NotifyIdle` also starts a concurrent mark once the old generation grew by two pages (1 MB): with `--gc=vm` the window has 40 idle scavenges and 19 marks with 19 finalizes.
- Where a pause goes (`sample` of the release player at 1 ms over the window, `sampletree.py`): about 80 % of its wall time is `IsolateGroup::VisitWeakPersistentHandles` → `FinalizablePersistentHandle::Finalize` → `flutter::gpu::RenderPass::~RenderPass`, `CommandBuffer::~CommandBuffer` (their `impeller::RenderPassMTL`s) and tonic's wrapper teardown. The player makes ~100 passes a frame; they die young and are destroyed one by one, serially, inside the pause, every isolate stopped. That work is ~15 ms a second however often the VM collects.
  The rest runs in parallel on the stopped mutators: remembered objects and cards (~60 %), survivors (~40 %).
- A smaller new generation shows the floor: at 8 MB a semispace (24 MB in use) a collection with under 1 MB of survivors still takes 6.5 ms, of which ~5 are those destructors; 1–2 ms is the collection itself.
- The old generation holds ~2.1 GB. Its marking is concurrent; the finalize pause is ~14 ms at the median (up to ~70 in loads). None fell in the window, but they do in play.
- The window is not idle: the frame takes ~9 ms against 8.3 ms of refresh. Elsewhere frames have slack.

## Design

**1. Pass objects leave no work for the collector.**
A Flutter GPU render pass, compute pass and command buffer are done at `submit`.
There the fork detaches each wrapper from its native object (a new export, `InternalFlutterGpu_McsmDetach`: tonic's `ClearDartWrapper`, which deletes the weak handle and releases the object at once, on the UI thread, ~0.1 ms a frame in all) and keeps the Dart objects in a pool on the context; `createCommandBuffer`, `createRenderPass` and `createComputePass` take one from the pool and initialize it again.
So a frame's passes make no Dart objects, no finalizable handles, and their GPU references end at submit rather than at some later collection (the pressure relief in `GcPacing` then has little to wait for).
On an engine without the export nothing is pooled.
A pass or command buffer is not touched after its submit (the fork's contract already; the runner's holders are checked).

**2. The player asks for collections at its idle point.**
The idle point is where the frame's picture has just been recorded and submitted: when the frame fits its interval, the sim and the build wait for the next tick by then.
There `GcPacing` calls a new entry with the time left until the next frame is due (the frame's start plus the display's interval; zero when the frame overran):

    mcsmGcIdle(deadlineMicros, minNewBytes, maxNewBytes) → what ran

- A young collection runs when new space holds at least `minNewBytes` and the VM's own estimate fits the deadline, or when it holds `maxNewBytes` (then whatever the deadline: a short pause here beats a long one inside a frame's record).
- Old-generation work only as the VM's normal thresholds ask: marking starts here when the soft threshold is reached (right after the young collection, when its start pause is smallest), and a finished mark is finalized here.
  No idle mark below the threshold, no idle compaction, the page cache kept.
- The VM side is an API function in the Dart patch set (`Dart_McsmIdle`; nothing changes for an embedder that never calls it); the export lives in `lib/gpu` with the fork's others (`InternalFlutterGpu_McsmGcIdle`). Its thresholds are those outside latency mode, whatever the mode. The engine's own idle notification stays suppressed as today.

`minNewBytes` starts at 8 MB and `maxNewBytes` at 32; both are options (`--gc-idle=<min>:<max>`, MB), tuned on the route.
The idle point in code: the end of a plan's record (`RenderHost.onRecorded`), and a frame's end when no plan is on its way.
The new generation stays 64 MB a mutator: at this rate it never fills between idle points, so a collection inside a frame becomes the exception (a load, a burst).

**3. The finalize pause waits for the idle point.**
While idle calls arrive (one in the last 100 ms), a finished mark is not finalized from an allocation or a thread interrupt but by the next idle call; without recent idle calls (a load, a hidden window) the VM finalizes as it does now.

**4. Then the collection itself.**
With the destructors gone and collections small, measure again (the same sampling) and cut what is left in order: remembered objects and cards (kept old structures that take new objects every frame), survivors (what is in flight at the idle point).

## Checks

- Captures byte-identical (`cap.sh` against `cap-b4`), `verify.sh`, `land-gate.sh` per landing; gpu_smoke on the new engine.
- `gcframes.py` on the route, both engines: frame gaps over 20 and 33 ms with a collection inside, the pauses by kind, the idle calls' pauses against the time they were given.
- The engine: mcsm11, built incrementally per machine (macOS first), then Linux and Windows; the stock engine and mcsm10 keep today's behaviour (feature bit 8192).

## State (2026-11-16)

Parts 1–3 are in (flutter_gpu G15, engine patch 0028, Dart patch `dart/0002`, `GcPacing.idlePoint`) and measured on the Mac's own engine build ([perf](../../areas/perf.md) "Collections and the frame graph"): the route's 40–140 ms collection gaps are gone, idle-point collections take ~1.5 ms at 16:64, captures are byte-identical on mcsm10 and on the new build.
The engine is released as mcsm11 for six targets. To do: part 4 (a collection's fixed ~0.8 ms: remembered objects and cards).

## Later

Native allocation behind the wrappers (a pass's native object is still made and freed per pass; a pool or a custom allocator, with the block store).
