# Performance B: job system and preloading Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** No in-play frame waits on a load. Chores, clips and props are parsed on worker isolates ahead of use, driven by S1's own preload signals, so the 40–130 ms lazy-load spikes disappear.

**Architecture:**
- **Job pool** (`packages/mcsm_jobs`, pure Dart): a bounded pool of one-shot worker isolates (`Isolate.run`). Results come back through `Isolate.exit`, so object graphs return without a copy. Jobs have priorities and can be cancelled.
- **Async loads:** `SliceIndex` gains `prefetch*` methods. They resolve the path on the calling isolate, parse on a worker, and fill the same caches the synchronous getters use. A synchronous miss after warm-up still loads in place, so the logic sees no difference, but it is reported as a hitch.
- **Preloader** (`mcsm_game`). It feeds the pool from:
  - the game's own preload calls: `DlgPreload` (Preload.lua, "Preload - Seconds of Content") and `ScenePreload`;
  - each prefetched or played chore's nested chores and clips;
  - a low-priority warm-up of the open scenes' dialogs within a memory budget.

**Tech Stack:** Dart 3.13.5 isolates (`Isolate.run`), existing packages `mcsm_chore`, `mcsm_flow`, `mcsm_game`, `apps/mcsm_player`.

**Spec:** `docs/superpowers/specs/2026-10-13-performance-design.md` (R4; budgets B3 and B4).

## Global Constraints

- **Fidelity:** the game's logic never observes load timing. A resource the logic asks for is there at the same game moment as before.
  - Recordings replay exactly (`packages/mcsm_game/test/recording_data_test.dart`).
  - The D1 capture at 10.53 s and 40 s stays byte-identical (`cmp` against `/Volumes/external/mcsm-data/captures/perfA-new`).
- **Pure Dart:** `mcsm_jobs` has no Flutter or FFI. Worker jobs are top-level or static functions taking sendable arguments (Strings, numbers, lists).
- **Concurrency:** the default is 6 workers (performance cores − 2 on this M2 Pro), configurable.
- **Memory:** prefetched assets count against a budget (default 2 GB of decoded size, estimated from file sizes). Past it, background warming stops; signalled preloads still run.
- **Measurement:** `--profile` in short windows via `tool/run.sh`, which is unattended. Never a full 430 s run per check.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; stage explicit paths.
- **Acceptance (B3):** in D1 0–60, free walk 170–260 and the montage 380–430, no `load.*` section exceeds 5 ms after the first 2 s of each window, and no frame gap exceeds 33 ms except the two startup frames.

## Rulings against the spec

- **Spec R4 B-e (audio decodes off the render loop) is not in this plan.** The audio isolate already renders apart from the UI (p99 6.4 ms per block, 41 of 22,284 blocks over 10 ms). Its occasional long blocks are measured again after this plan. If they cause audible underruns, they get their own task, with the decode on this pool. Cost if wrong: rare audio glitches remain until then.

## Review Focus

1. **A synchronous request while the same asset is in flight on a worker:** the sync getter loads it itself (a counted hitch), and the worker's later result must not replace the cached instance. Identity matters: chore instances hold `ChoreData` references. Pinned in Task 2.
2. **A worker job that throws** (a malformed file) must not crash the game or poison the cache: the sync path later raises the same `FormatException` it raises today. Pinned in Task 2.
3. **Closing a session or restarting** (the panel's "Restart at") while jobs are queued must not leak isolates or deliver into a disposed `SliceIndex`. Pinned in Task 1 (`cancelAll`) and Task 3.
4. **Under the memory budget,** a background warm must never evict an asset the game holds. Pinned in Task 3: the budget only stops new warming; nothing is evicted.
5. **`DlgPreload` with an unknown dialog or node** (Preload.lua passes names from Lua) is a no-op, not an error. Pinned in Task 3.

---

### Task 1: `mcsm_jobs` — the job pool

**Files:**
- Create: `packages/mcsm_jobs/pubspec.yaml`, `packages/mcsm_jobs/lib/mcsm_jobs.dart`, `packages/mcsm_jobs/lib/src/job_pool.dart`, `packages/mcsm_jobs/test/job_pool_test.dart`, `packages/mcsm_jobs/analysis_options.yaml` (copy `packages/mcsm_particles/analysis_options.yaml`)
- Modify: the root `pubspec.yaml` workspace list (add `packages/mcsm_jobs`)

**Interfaces:**
- Produces:
  - `enum JobPriority { frame, preload, background }`
  - `class JobPool { JobPool({int workers = 6, void Function(JobStats)? onStats}); Future<T> run<T>(FutureOr<T> Function() job, {JobPriority priority = JobPriority.background, String label = '', JobToken? token}); int get queued; int get running; void cancelAll(); }`
  - `class JobToken { void cancel(); bool get cancelled; }`
  - `class JobStats { final String label; final JobPriority priority; final double waitMs, runMs; final bool ok; }`
  - `class JobCancelled implements Exception`

- [ ] **Step 1: Write the failing tests** (`job_pool_test.dart`)

```dart
import 'dart:async';
import 'dart:isolate';

import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:test/test.dart';

int _square(int x) => x * x;
List<int> _big(int n) => List<int>.generate(n, (i) => i);

void main() {
  test('runs jobs on worker isolates and returns their results', () async {
    final pool = JobPool(workers: 2);
    final main = Isolate.current.hashCode;
    final r = await Future.wait([
      for (var i = 0; i < 5; i++) pool.run(() => _square(i)),
    ]);
    expect(r, [0, 1, 4, 9, 16]);
    final where = await pool.run(() => Isolate.current.hashCode);
    expect(where, isNot(main));
  });

  test('never runs more than its worker count at once', () async {
    final pool = JobPool(workers: 2);
    var peak = 0;
    final fs = [
      for (var i = 0; i < 6; i++)
        pool.run(() async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return 0;
        }).whenComplete(() {}),
    ];
    // Sample the pool while the jobs run.
    final t = Timer.periodic(const Duration(milliseconds: 5), (_) {
      if (pool.running > peak) peak = pool.running;
    });
    await Future.wait(fs);
    t.cancel();
    expect(peak, lessThanOrEqualTo(2));
  });

  test('higher priority queued jobs start first', () async {
    final pool = JobPool(workers: 1);
    final order = <String>[];
    final block = pool.run(() async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return 0;
    });
    final a = pool.run(() => 1, priority: JobPriority.background).then((_) => order.add('bg'));
    final b = pool.run(() => 2, priority: JobPriority.frame).then((_) => order.add('frame'));
    await Future.wait([block, a, b]);
    expect(order, ['frame', 'bg']);
  });

  test('a cancelled queued job fails with JobCancelled; a throwing job '
      'fails with its error; the pool keeps working', () async {
    final pool = JobPool(workers: 1);
    final block = pool.run(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return 0;
    });
    final token = JobToken();
    final c = pool.run(() => 1, token: token);
    token.cancel();
    await expectLater(c, throwsA(isA<JobCancelled>()));
    await expectLater(pool.run<int>(() => throw const FormatException('bad')), throwsA(isA<FormatException>()));
    await block;
    expect(await pool.run(() => _big(1000).length), 1000);
  });

  test('cancelAll fails every queued job (Review Focus 3)', () async {
    final pool = JobPool(workers: 1);
    final block = pool.run(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return 0;
    });
    final q = [for (var i = 0; i < 3; i++) pool.run(() => i)];
    pool.cancelAll();
    for (final f in q) {
      await expectLater(f, throwsA(isA<JobCancelled>()));
    }
    await block;
    expect(pool.queued, 0);
  });
}
```

- [ ] **Step 2: Run to verify the failure.** `cd packages/mcsm_jobs && dart pub get && dart test`. Expected: compile errors, the library is missing.

- [ ] **Step 3: Implement `job_pool.dart`**

```dart
// The job system (perf spec R4 B-a): a bounded pool of one-shot worker
// isolates. Results return through Isolate.exit (Isolate.run), so parsed
// object graphs reach the caller without a copy.
import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

enum JobPriority { frame, preload, background }

class JobCancelled implements Exception {
  const JobCancelled(this.label);
  final String label;
  @override
  String toString() => 'JobCancelled($label)';
}

class JobToken {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class JobStats {
  const JobStats(this.label, this.priority, this.waitMs, this.runMs, {required this.ok});
  final String label;
  final JobPriority priority;
  final double waitMs, runMs;
  final bool ok;
}

class _Job<T> {
  _Job(this.fn, this.priority, this.label, this.token, this.seq);
  final FutureOr<T> Function() fn;
  final JobPriority priority;
  final String label;
  final JobToken? token;
  final int seq;
  final completer = Completer<T>();
  final wait = Stopwatch()..start();
  Future<void> start(void Function(JobStats) stats) async {
    wait.stop();
    final sw = Stopwatch()..start();
    try {
      completer.complete(await Isolate.run(fn, debugName: label));
      stats(JobStats(label, priority, wait.elapsedMicroseconds / 1000, sw.elapsedMicroseconds / 1000, ok: true));
    } catch (e, st) {
      completer.completeError(e, st);
      stats(JobStats(label, priority, wait.elapsedMicroseconds / 1000, sw.elapsedMicroseconds / 1000, ok: false));
    }
  }
}

class JobPool {
  JobPool({this.workers = 6, this.onStats});

  final int workers;
  final void Function(JobStats)? onStats;
  final _queue = SplayTreeSet<_Job<Object?>>((a, b) {
    final p = a.priority.index.compareTo(b.priority.index);
    return p != 0 ? p : a.seq.compareTo(b.seq);
  });
  int _seq = 0, _running = 0;

  int get queued => _queue.length;
  int get running => _running;

  Future<T> run<T>(
    FutureOr<T> Function() job, {
    JobPriority priority = JobPriority.background,
    String label = '',
    JobToken? token,
  }) {
    final j = _Job<T>(job, priority, label, token, _seq++);
    _queue.add(j);
    _pump();
    return j.completer.future;
  }

  void cancelAll() {
    for (final j in [..._queue]) {
      j.completer.completeError(JobCancelled(j.label));
    }
    _queue.clear();
  }

  void _pump() {
    while (_running < workers && _queue.isNotEmpty) {
      final j = _queue.first;
      _queue.remove(j);
      if (j.token?.cancelled ?? false) {
        j.completer.completeError(JobCancelled(j.label));
        continue;
      }
      _running++;
      j.start(onStats ?? (_) {}).whenComplete(() {
        _running--;
        _pump();
      });
    }
  }
}
```

`_Job<Object?>` in the queue needs the generic stored loosely. If the analyzer rejects `_queue.add(j)` for `_Job<T>`, store `_Job<dynamic>` and keep the typed completer in the job. A cancel check also runs when a token is cancelled after queueing (the test cancels before the worker frees up).

`pubspec.yaml`: `name: mcsm_jobs`, `publish_to: none`, `environment: sdk: ^3.13.0`, `resolution: workspace`, `dev_dependencies: test: any`. Copy the shape of `packages/mcsm_particles/pubspec.yaml`. `lib/mcsm_jobs.dart` exports `src/job_pool.dart`.

- [ ] **Step 4: Run the tests.** Expected: 5/5 pass. `dart analyze` is clean.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_jobs pubspec.yaml
git commit -m "mcsm_jobs: a bounded worker-isolate pool with priorities, tokens and stats (perf spec R4 B-a)"
```

### Task 2: async prefetch in `SliceIndex`

**Files:**
- Modify: `packages/mcsm_chore/lib/src/slice_index.dart`, `packages/mcsm_chore/pubspec.yaml` (depend on `mcsm_jobs`)
- Test: `packages/mcsm_chore/test/slice_index_test.dart`

**Interfaces:**
- Consumes: `JobPool`, `JobPriority`, `JobToken` (Task 1).
- Produces:
  - `SliceIndex.jobs: JobPool?`; null means no prefetching, as today.
  - `Future<void> prefetchChore(String file, {JobPriority priority})`, `prefetchClip(String stem, String anm, {...})`, `prefetchPropClip(String anm, {...})`, `prefetchProp(String file, {...})`, `prefetchSkeleton(String stem, {...})`. Each completes when the asset is cached, or immediately if it already is.
  - `void Function(String kind, String name, double ms)? onHitch`: a synchronous load after `warm` was set.
  - `bool warm = false`: set once the slice's first scene is up; sync loads before it are startup loads, not hitches.
  - `void Function(String kind, String name, ChoreData? chore)? onPrefetched`: called after a chore is cached by prefetch (Task 3 chains its children).

- [ ] **Step 1: Write the failing tests** (append to `slice_index_test.dart`)

```dart
  group('prefetch (perf spec R4 B-b)', () {
    test('a prefetched chore and clip are cached; the sync getter returns '
        'the same instance without a load', () async {
      slice();
      final s = SliceIndex(dir.path)..jobs = JobPool(workers: 2);
      final loads = <String>[];
      s.onLoad = (kind, name, ms) => loads.add('$kind $name');
      await s.prefetchChore('a.chore');
      await s.prefetchClip('skM1_olivia', 'walk.anm');
      expect(loads, isEmpty);
      final c = s.chore('a.chore');
      expect(c!.name, 'a.chore');
      expect(identical(s.chore('a.chore'), c), isTrue);
      expect(s.clip('skM1_olivia', 'walk.anm')!.joints, ['r', 'h']);
      expect(loads, isEmpty);
    });

    test('a sync request while in flight loads in place (a hitch once warm) '
        'and the late worker result does not replace it (Review Focus 1)', () async {
      slice();
      final s = SliceIndex(dir.path)..jobs = JobPool(workers: 1)..warm = true;
      final hitches = <String>[];
      s.onHitch = (kind, name, ms) => hitches.add('$kind $name');
      final f = s.prefetchChore('a.chore');
      final sync = s.chore('a.chore');
      await f;
      expect(identical(s.chore('a.chore'), sync), isTrue);
      expect(hitches, ['chore a.chore']);
    });

    test('a malformed file: the prefetch completes without caching; the sync '
        'getter still throws its FormatException (Review Focus 2)', () async {
      slice();
      File('${dir.path}/json/chore/bad.chore.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{');
      final s = SliceIndex(dir.path)..jobs = JobPool(workers: 1);
      await s.prefetchChore('bad.chore');
      expect(() => s.chore('bad.chore'), throwsFormatException);
    });
  });
```

Add `import 'package:mcsm_jobs/mcsm_jobs.dart';` to the test file.

- [ ] **Step 2: Run to verify the failure.** `cd packages/mcsm_chore && dart pub get && dart test test/slice_index_test.dart`. Expected: `jobs` and `prefetchChore` aren't defined.

- [ ] **Step 3: Implement.**
  - Worker entry points are static and take only a path:

    ```dart
    static ChoreData? _loadChore(String path) => ChoreData.load(path);
    static Clip? _loadClip(String path) => Clip.load(path);
    static Clip? _loadPropClip(String name, String path) => Clip.sidecarOnly(name, jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>);
    ```
  - `prefetchChore(file)`:
    1. return if `_chores.containsKey(key)` or `_inflight` holds it;
    2. resolve the path with `_find` (main isolate; the folder index makes this cheap);
    3. on a null path, return (the sync getter caches null itself);
    4. otherwise `jobs.run(() => _loadChore(path), priority: …, label: 'chore $key')`;
    5. on success, `_chores.putIfAbsent(key, () => result)`, so a sync load that won stays (Review Focus 1), and call `onPrefetched?.call('chore', key, result)`;
    6. on error (`FormatException` or other), cache nothing: the sync getter will rethrow it later (Review Focus 2);
    7. remove from `_inflight` in `whenComplete`.
  - The same pattern applies to clips (key `'$stem/${anm.toLowerCase()}'`), prop clips, props (`propRecord`; cache them in a new `_propRecords` map used by `propRecord`) and skeletons.
  - Hitch: in `_timed`, when `warm` is true, also call `onHitch?.call(kind, name, ms)`.

- [ ] **Step 4: Run the mcsm_chore, runtime and game suites.** Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_chore
git commit -m "chore: SliceIndex prefetches chores, clips, props and skeletons on the job pool; sync loads after warm-up are hitches"
```

### Task 3: the preloader (S1's preload signals)

**Files:**
- Create: `packages/mcsm_game/lib/src/preloader.dart`, `packages/mcsm_game/test/preloader_test.dart`
- Modify:
  - `packages/mcsm_game/lib/src/api/dialog.dart`: `DlgPreload` calls the preloader;
  - `packages/mcsm_game/lib/src/api/misc.dart`: `ScenePreload` leaves the no-op list and calls the preloader;
  - `packages/mcsm_game/lib/src/session.dart`: owns `preloader`; a chore play chains its content;
  - `packages/mcsm_game/pubspec.yaml`: depend on `mcsm_jobs`.

**Interfaces:**
- Consumes: Task 2's `prefetch*`, `onPrefetched`, `warm`; `Dialogs.byName(file)` (mcsm_game `dialogs.dart`); `FlowDoc.node(id)`; node kinds with chores (`ExchangeNode.chore`, `ChoreNode.chore`, `IdleNode.idle`; check `mcsm_flow/lib/src/model/nodes.dart` for the exact class names).
- Produces:
  - `class Preloader { Preloader(GameSession s, {int budgetBytes}); void dialog(String dlog, String nodeName, {double seconds = 5}); void scene(String scene); void chore(ChoreData c, {JobPriority priority}); void warmOpenScenes(); int get requested; }`

**Rulings in the plan (record in the ledger when executed):**
- **Walk.** `DlgPreload(dialog, node, time, extraSeconds, …)` walks the flow from the named node along `next` and child links for up to 32 nodes. It collects every chore handle and enqueues them at `preload` priority. The exe walks "seconds of content" (Preload.lua's `Preload - Seconds of Content`, default 5). We over-approximate with a node count because chore lengths aren't known before loading. INFERRED; it affects performance only.
- **Chaining.** A prefetched or played chore enqueues its nested chores (resources of kind chore with a file) and its clips. A clip is an animation resource, played on each agent's skeleton stem from `slice.agent(name)?.skeleton`, or as a prop clip when the agent has none. Priority is `preload`.
- **`ScenePreload(scene)`** enqueues the chores of that scene's dialog: the scene's `Scene - Dialog` key, with every node, at `background` priority.
- **Warm.** `warmOpenScenes()` at slice open enqueues every chore of the open scenes' dialogs at `background` priority, stopping when the estimated decoded bytes (the sum of the source file sizes) reach the budget (default 2 GB). Nothing is ever evicted (Review Focus 4).
- **Unknown names.** An unknown dialog or node is a no-op (Review Focus 5).

- [ ] **Step 1: Write the failing tests** (`preloader_test.dart`, using `SessionFixture`). The test's first lines name its fixture: an exchange node with `chore: {file: 'long.chore'}` in a small flow `t.flow.json` written into the fixture's `flows/`, following an existing flow fixture in `packages/mcsm_game/test/` (find one with `grep -l flow.json test/`).

```dart
  test('DlgPreload enqueues the chores of the node chain; unknown names are '
      'no-ops', () async {
    final f = SessionFixture(prepare: (fx) => writeFlow(fx, chore: 'long.chore'));
    final p = f.session.preloader;
    p.dialog('t.dlog', 'start');
    p.dialog('missing.dlog', 'start');
    p.dialog('t.dlog', 'no such node');
    await f.session.slice.jobs!.idle();
    final loads = <String>[];
    f.session.slice.onLoad = (k, n, ms) => loads.add('$k $n');
    expect(f.session.slice.chore('long.chore'), isNotNull);
    expect(loads, isEmpty, reason: 'already prefetched');
  });

  test('a prefetched chore chains its nested chores and clips', () async {
    // nested.chore holds a chore resource naming long.chore
    final f = SessionFixture(prepare: (fx) => writeNested(fx));
    f.session.preloader.chore(f.session.slice.chore('nested.chore')!);
    await f.session.slice.jobs!.idle();
    final loads = <String>[];
    f.session.slice.onLoad = (k, n, ms) => loads.add('$k $n');
    f.session.slice.chore('long.chore');
    expect(loads, isEmpty);
  });
```

Add `Future<void> idle()` to `JobPool` (Task 1 file): it completes when nothing is queued or running. Also add a pool test: `idle` completes after the last job. Write `writeFlow`/`writeNested` helpers in the test file. They use `chore()`/`resource()` from `mcsm_chore/testing.dart` and a minimal flow JSON copied from an existing fixture.

- [ ] **Step 2: Run to verify the failure.** Expected: no `preloader`.

- [ ] **Step 3: Implement** `preloader.dart` per the rulings.
  - `GameSession` creates `slice.jobs = JobPool()` unless a test sets it, and creates the `Preloader`.
  - It hooks `slice.onPrefetched` to chain chores, and wraps `runtime.playChore`'s `chorePlayed` hook to chain the played chore's data.
  - It calls `warmOpenScenes()` after boot, and sets `slice.warm = true` after the first scene's first frame.
  - `DlgPreload` reads its arguments (dialog file string, node name string, seconds) with the existing Lua arg helpers in `api/dialog.dart`, then calls `s.preloader.dialog(...)`. The return stays `L.setTop(0); return 0`.

- [ ] **Step 4: Run the game suite** (`dart test` in `packages/mcsm_game`). Expected: all pass, including `recording_data_test.dart` (exact replay) and `montage_data_test.dart`.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_game packages/mcsm_jobs
git commit -m "game: the preloader — DlgPreload/ScenePreload, chore chaining and a budgeted warm of the open scenes on the job pool"
```

### Task 4: the player uses it; hitches in the profile

**Files:**
- Modify: `apps/mcsm_player/lib/src/app/session.dart` (`slice.onHitch` → `onTiming('hitch.<kind>', ms)` and a runtime log line `hitch`; pool stats → `onTiming('job.wait', …)`), `apps/mcsm_player/pubspec.yaml` (path dependency `mcsm_jobs`), `apps/mcsm_player/tool/sync.sh` (add `packages/mcsm_jobs` to the mirrored list)
- Modify: `apps/mcsm_player/lib/src/app/session.dart` `close()`: `slice.jobs?.cancelAll()` (Review Focus 3).

- [ ] **Step 1: Build and run** (toolchain): `flutter analyze`, `flutter test`. Expected: green.
- [ ] **Step 2: Measure** the three windows with `tool/run.sh` and `--profile`, `--start-at` (t:170 → until 260, t:380 → 430) and D1 (until 60). Expected:
  - `load.*` max ≤ 5 ms after 2 s into each window;
  - gaps > 33 ms only at startup;
  - hitch counts listed in the summary (the profiler keys `hitch.*`).
  Record the numbers in the ledger.
- [ ] **Step 3: Fidelity.** Re-run the D1 capture (10.53, 40.0) and `cmp` it against `captures/perfA-new`. Expected: identical.
- [ ] **Step 4: Commit**

```bash
git add apps/mcsm_player/lib/src/app/session.dart apps/mcsm_player/pubspec.yaml apps/mcsm_player/tool/sync.sh
git commit -m "player: preloading on (job pool per session, cancelled on close); hitches and job waits in the profile"
```

### Task 5: status memory

- [ ] Update `docs/memory/status-perf.md` with phase B's numbers: per-window `load.*` max, the hitch counts, the gaps, and RSS peak against phase A. Update its `CLAUDE.md` index line. Commit: `memory: perf phase B (jobs + preloading) measured results`.
