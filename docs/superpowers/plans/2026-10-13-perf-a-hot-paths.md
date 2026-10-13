# Performance A: hot paths Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring the player's UI-isolate frame from 35 ms (p50) to ≤ 14 ms (p50) on the current architecture, with no behaviour change, and keep the measuring tools in the repo.

**Architecture:**
- An in-repo profiler (`--profile=<dir>`) and a headless bench measure every phase.
- The hot paths lose their per-frame string work:
  - property-key names are interned to ints once;
  - the look re-reads an agent's keys only when that agent's property sets changed (per-`PropSet` versions), and reuses an object's lighting when its inputs are unchanged;
  - the binding skips unchanged joints and unchanged agents.
- The remaining hot spots are then attacked from a fresh profile.

**Tech Stack:** Dart 3.13.5, Flutter (toolchain image), flutter_scene 0.24.3. Packages: `mcsm_chore`, `mcsm_runtime`, `mcsm_look`, `mcsm_look_scene`, `mcsm_game`, `apps/mcsm_player`.

**Spec:** `docs/superpowers/specs/2026-10-13-performance-design.md` (R1, R2, R3; budgets B1 and B4).

## Global Constraints

- **Fidelity:** no behaviour change. Every existing suite stays green: `dart test` in each pure package, and on the toolchain image `flutter test` plus the `integration_test/look_*` files in `apps/mcsm_player`.
- Recordings still replay exactly (`packages/mcsm_game/test/recording_data_test.dart`).
- Flutter builds and tests run only on the APFS image: `export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`, `apps/mcsm_player/tool/sync.sh` mirrors the repo and prints the app dir.
- Data output goes only under `/Volumes/external/mcsm-data/`. Profiles go in `runs/<stamp>/profile/` or a given dir.
- After any player run: `pkill -f "mcsm_player.app/Contents/MacOS/mcsm_player"`.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; stage explicit paths.
- **Acceptance (B1 phase A):** the UI isolate's frame (`tick.total` + Flutter build/paint) is ≤ 14 ms at p50 on a release build over D1 0–60 s, free walk 170–260 s and montage 380–430 s (golden route, `--autopilot=on`).

## Review Focus

1. **A key name that is already 16 hex digits** (e.g. `07c2a8e2cc116f34`, unresolved chore keys) must map to the same int as before, and must not be CRC'd. Pinned in Task 3.
2. **A write to a shared parent prop** (a `.prop` resource many agents inherit, written by Lua) must invalidate every agent's cached look. Pinned in Task 4 (`deepVersion` follows parents) and Task 5.
3. **Removing a key** (transient E keys removed at chore end; `PropertyRemove`) must change the version, or a flint-style "value shows again" would be missed by the cached look and binding. Pinned in Task 4.
4. **A light moving or dimming while an object stands still** must recompute that object's lighting (`Light Dimmer` keyed in cs_treeHouse_1). Pinned in Task 6.
5. **An agent whose pose returns exactly to a previous value**, and a node whose transform was changed by something else in between (a reparent), must still end up correct: the joint skip compares against the last value written to that node. Pinned in Task 7.

---

### Task 1: The profiler (`--profile=<dir>`)

**Files:**
- Create: `apps/mcsm_player/lib/src/app/debug/profiler.dart`
- Create: `apps/mcsm_player/test/app/debug/profiler_test.dart`
- Modify: `apps/mcsm_player/lib/src/app/args.dart` (the `--profile` option)
- Modify: `apps/mcsm_player/lib/src/app/realtime_mode.dart` (frame begin/flush, phase hook, `FrameTiming`, paint sections, close on exit)
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (an `onLap` callback naming the sub-laps)

**Interfaces:**
- Produces:
  - `class FrameProfiler { FrameProfiler(String dir); void beginFrame({required double t, required double dt}); void add(String section, double ms); void set(String key, Object? value); void timings(List<FrameTiming> ts); void audioBlock(double ms); Future<void> close(); }`
  - `String summarize(List<Map<String, Object?>> frames, List<(String, double, double)> windows)`: the p50/p95/max table per section for each window.
  - `LookBinding.onLap: void Function(String name, double ms)?`, with names `look.refresh`, `look.lights`, `look.solve`, `look.apply`.
  - `PlayerArgs.profile: String?`.

- [ ] **Step 1: Write the failing test** (`profiler_test.dart`)

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/profiler.dart';

void main() {
  test('frames accumulate sections and flush one JSON line each', () async {
    final dir = Directory.systemTemp.createTempSync('prof');
    final p = FrameProfiler(dir.path);
    p.beginFrame(t: 0, dt: 0);
    p.add('look.solve', 2);
    p.add('look.solve', 3);
    p.beginFrame(t: 1 / 30, dt: 1 / 30);
    p.add('binding.apply', 1.5);
    await p.close();
    final lines = File('${dir.path}/frames.jsonl').readAsLinesSync();
    expect(lines, hasLength(2));
    expect(jsonDecode(lines[0])['look.solve'], 5);
    expect(jsonDecode(lines[1])['binding.apply'], 1.5);
    expect(File('${dir.path}/summary.txt').existsSync(), isTrue);
  });

  test('summarize: p50/p95/max per section inside each window', () {
    final frames = [
      for (var i = 0; i < 100; i++) {'t': i * 0.1, 'a': i.toDouble()},
    ];
    final s = summarize(frames, [('w', 0, 5)]);
    expect(s, contains('== w: 50 frames'));
    expect(s, contains(RegExp(r'a\s+p50\s+25\.00\s+p95\s+47\.00\s+max\s+49\.00')));
  });
}
```

- [ ] **Step 2: Run to verify it fails.** On the toolchain: `cd <app> && flutter test test/app/debug/profiler_test.dart`. Expected: compile error, `profiler.dart` is missing.

- [ ] **Step 3: Implement `profiler.dart`**

```dart
// The player's per-frame profiler (spec 2026-10-13-performance-design R2):
// `--profile=<dir>` writes frames.jsonl (one object per frame: t, dt, rss
// every 30 frames, each timed section in ms), timings.jsonl (Flutter
// FrameTiming), audio.jsonl and, on close, summary.txt.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

/// The acceptance stretches (spec "Budgets").
const profileWindows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
  ('all', 0.0, 1e9),
];

class FrameProfiler {
  FrameProfiler(this.dir)
    : _frames = File('${_made(dir)}/frames.jsonl').openWrite(),
      _timings = File('$dir/timings.jsonl').openWrite(),
      _audio = File('$dir/audio.jsonl').openWrite();

  static String _made(String dir) {
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  final String dir;
  final IOSink _frames, _timings, _audio;
  final _all = <Map<String, Object?>>[];
  Map<String, Object?>? _cur;
  int _n = 0;

  void beginFrame({required double t, required double dt}) {
    _flush();
    _cur = {'t': t, 'dt': dt};
    if (_n++ % 30 == 0) _cur!['rss'] = ProcessInfo.currentRss;
  }

  void add(String section, double ms) {
    final c = _cur;
    if (c == null) return;
    c[section] = ((c[section] as num?) ?? 0) + ms;
  }

  void set(String key, Object? value) => _cur?[key] = value;

  void timings(List<FrameTiming> ts) {
    for (final t in ts) {
      _timings.writeln(jsonEncode({
        'n': t.frameNumber,
        'build': t.buildDuration.inMicroseconds / 1000,
        'raster': t.rasterDuration.inMicroseconds / 1000,
        'total': t.totalSpan.inMicroseconds / 1000,
      }));
    }
  }

  void audioBlock(double ms) => _audio.writeln(jsonEncode({'ms': ms}));

  void _flush() {
    final c = _cur;
    if (c == null) return;
    _frames.writeln(jsonEncode(c));
    _all.add(c);
    _cur = null;
  }

  Future<void> close() async {
    _flush();
    await Future.wait([_frames.close(), _timings.close(), _audio.close()]);
    File('$dir/summary.txt').writeAsStringSync(summarize(_all, profileWindows));
  }
}

double _pct(List<double> v, double p) =>
    v.isEmpty ? 0 : v[((v.length - 1) * p).round().clamp(0, v.length - 1)];

/// Per window: the frame count, then each numeric section's p50/p95/max.
String summarize(
  List<Map<String, Object?>> frames,
  List<(String, double, double)> windows,
) {
  final out = StringBuffer();
  for (final (name, a, b) in windows) {
    final sel = [
      for (final f in frames)
        if ((f['t'] as num) >= a && (f['t'] as num) < b) f,
    ];
    if (sel.isEmpty) continue;
    out.writeln('== $name: ${sel.length} frames');
    final keys = {
      for (final f in sel)
        for (final MapEntry(:key, :value) in f.entries)
          if (value is num && key != 't' && key != 'rss') key,
    }.toList()..sort();
    for (final k in keys) {
      final v = [for (final f in sel) ((f[k] as num?) ?? 0).toDouble()]..sort();
      out.writeln(
        '${k.padRight(24)} p50 ${_pct(v, .5).toStringAsFixed(2).padLeft(7)}'
        '  p95 ${_pct(v, .95).toStringAsFixed(2).padLeft(7)}'
        '  max ${v.last.toStringAsFixed(2).padLeft(8)}',
      );
    }
  }
  return out.toString();
}
```


- [ ] **Step 4: Run the test.** Expected: PASS.

- [ ] **Step 5: Wire it.**
  - `args.dart`: add `profile` (`--profile=<dir>`). It sits beside the other string options parsed by the existing option regex, and is documented in the usage text.
  - `realtime_mode.dart`:
    - create `FrameProfiler(args.profile!)` when set;
    - in `_tick`, call `beginFrame(t: runtime.time, dt: wall)` before stepping;
    - forward `GameSession.onPhase` laps as `g.<phase>`, `Session.onTiming` sections by their names, and the tick's total as `tick.total`;
    - in the scene painter, time `paint.sceneUpdate`, `paint.shadows`, `paint.sceneRender` and `paint.overlay` with a Stopwatch each;
    - pass `addTimingsCallback` timings to `timings()`;
    - `close()` before exiting on `--until`, window close or slice end.
  - `look_binding.dart`: in `update`'s `lap(i)`, also call `onLap?.call(const ['look.refresh', 'look.lights', 'look.solve', 'look.apply'][i], µs / 1000)`, summing the per-object laps. `session.dart` forwards `look.onLap` to `onTiming`.
  - `play.sh`'s header lists `--profile`.

- [ ] **Step 6: Baseline run.**

Run (toolchain, release):

```bash
apps/mcsm_player/tool/run.sh 900 --slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse \
  --input=$PWD/apps/mcsm_player/tool/routes/adv_forestTreehouse.json --autopilot=on \
  --until=430 --profile=/Volumes/external/mcsm-data/runs/perf-a-baseline
```

Expected: `summary.txt` with the four windows. `tick.total` p50 ≈ 31–33 ms; `look.solve` ≈ 9 ms. Copy the table into the plan's ledger.

- [ ] **Step 7: Commit**

```bash
git add apps/mcsm_player/lib/src/app/debug/profiler.dart apps/mcsm_player/test/app/debug/profiler_test.dart \
  apps/mcsm_player/lib/src/app/args.dart apps/mcsm_player/lib/src/app/realtime_mode.dart \
  apps/mcsm_player/lib/src/app/session.dart packages/mcsm_look_scene/lib/src/look_binding.dart apps/mcsm_player/tool/play.sh
git commit -m "player: --profile writes per-frame phase timings and a p50/p95/max summary (perf spec R2)"
```

### Task 2: The headless bench

**Files:**
- Create: `packages/mcsm_game/tool/bench.dart`

**Interfaces:**
- Consumes: `GameSession`, `InputScriptRunner`, `InputScript`, `Autopilot` (mcsm_game), `GameSession.onPhase`.
- Produces: `dart run tool/bench.dart [--until=430]`, which prints per-window p50/p95/max of each game phase and of the frame's total game time.

- [ ] **Step 1: Write the bench** (a tool, not a test; its output is the check)

```dart
// Headless game-side bench (perf spec R2): the golden route with the
// autopilot, timing GameSession.onPhase laps per frame over the acceptance
// stretches. `dart run tool/bench.dart [--until=430]`.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

const _windows = [('D1', 0.0, 60.0), ('walk', 170.0, 260.0), ('montage', 380.0, 430.0)];

void main(List<String> args) {
  final until = double.parse(
    args.firstWhere((a) => a.startsWith('--until='), orElse: () => '--until=430').substring(8),
  );
  final slice = Platform.environment['MCSM_SLICE'] ??
      '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';
  final route = File('${Directory.current.path}/../../apps/mcsm_player/tool/routes/adv_forestTreehouse.json');
  final s = GameSession(slice, log: (_) {}, time: () => 0)..boot()..focused = true;
  final script = InputScriptRunner(s, InputScript.parse(route.readAsStringSync()));
  final pilot = Autopilot(s);
  final frames = <(double, Map<String, double>)>[];
  var cur = <String, double>{};
  final sw = Stopwatch()..start();
  var mark = 0;
  s.onPhase = (p) {
    final now = sw.elapsedMicroseconds;
    cur['g.$p'] = (cur['g.$p'] ?? 0) + (now - mark) / 1000;
    mark = now;
  };
  while (s.sliceEnded == null && s.runtime.time < until) {
    cur = {};
    final t0 = sw.elapsedMicroseconds;
    mark = t0;
    script.beforeTick();
    pilot.beforeTick();
    s.tick(1 / 30);
    cur['game.total'] = (sw.elapsedMicroseconds - t0) / 1000;
    frames.add((s.runtime.time, cur));
  }
  for (final (name, a, b) in _windows) {
    final sel = [for (final (t, f) in frames) if (t >= a && t < b) f];
    if (sel.isEmpty) continue;
    stdout.writeln('== $name: ${sel.length} frames');
    final keys = {for (final f in sel) ...f.keys}.toList()..sort();
    for (final k in keys) {
      final v = [for (final f in sel) f[k] ?? 0.0]..sort();
      double q(double p) => v[((v.length - 1) * p).round()];
      stdout.writeln('${k.padRight(18)} p50 ${q(.5).toStringAsFixed(2)}  p95 ${q(.95).toStringAsFixed(2)}  max ${v.last.toStringAsFixed(2)}');
    }
  }
}
```

If `onPhase`'s signature differs (check `packages/mcsm_game/lib/src/session.dart` for `onPhase`), adapt the closure. The bench must not change the session.

- [ ] **Step 2: Run it.** `cd packages/mcsm_game && dart run tool/bench.dart --until=430`. Expected: three windows; `game.total` p50 about 5–7 ms (JIT; AOT numbers come from the player profile). Record the output in the ledger.

- [ ] **Step 3: Commit**

```bash
git add packages/mcsm_game/tool/bench.dart
git commit -m "game: headless phase bench over the acceptance stretches (perf spec R2)"
```

### Task 3: A1 — interned property keys

**Files:**
- Modify: `packages/mcsm_chore/lib/src/symbol.dart` (`symbolOf` memoised; new `symbolKey`)
- Modify: `packages/mcsm_runtime/lib/src/property_view.dart` (`keyOf`: no RegExp, cached)
- Test: `packages/mcsm_chore/test/symbol_test.dart`, `packages/mcsm_runtime/test/property_view_test.dart` (create if absent)

**Interfaces:**
- Produces:
  - `int symbolKey(String name)`: the CRC64 as a signed 64-bit int, memoised;
  - `String symbolOf(String name)`: unchanged output, memoised;
  - `int keyOf(String name)`: unchanged results.

- [ ] **Step 1: Write the failing tests**

`packages/mcsm_chore/test/symbol_test.dart` (append):

```dart
  test('symbolKey is symbolOf as an int, and both are stable on repeat', () {
    for (final n in ['Runtime: Visible', 'Walk Animation - Idle', 'Ünïcode', '']) {
      final hex = symbolOf(n);
      final want = (int.parse(hex.substring(0, 8), radix: 16) << 32) |
          int.parse(hex.substring(8), radix: 16);
      expect(symbolKey(n), want, reason: n);
      expect(symbolKey(n), symbolKey(n));
      expect(identical(symbolOf(n), symbolOf(n)), isTrue, reason: 'memoised');
    }
  });
```

`packages/mcsm_runtime/test/property_view_test.dart`:

```dart
import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('keyOf: names hash; 16 lowercase hex digits are taken as the key', () {
    expect(keyOf('Runtime: Visible'), PropertyStore.parseKey(symbolOf('Runtime: Visible')));
    expect(keyOf('07c2a8e2cc116f34'), PropertyStore.parseKey('07c2a8e2cc116f34'));
    // Not hex (uppercase or wrong length): hashed as a name.
    expect(keyOf('07C2A8E2CC116F34'), PropertyStore.parseKey(symbolOf('07C2A8E2CC116F34')));
    expect(keyOf('07c2a8e2cc116f3'), PropertyStore.parseKey(symbolOf('07c2a8e2cc116f3')));
  });
}
```

Check `mcsm_runtime`'s exports for `keyOf` and `PropertyStore`. If `keyOf` isn't exported, import `package:mcsm_runtime/src/property_view.dart`.

- [ ] **Step 2: Run to verify the failure.** `cd packages/mcsm_chore && dart test test/symbol_test.dart`. Expected: `symbolKey` isn't defined. The runtime test passes as written: it pins today's behaviour (Review Focus 1). Keep it, since it guards the change.

- [ ] **Step 3: Implement**

`symbol.dart`:

```dart
final _hexCache = <String, String>{};
final _keyCache = <String, int>{};

int _crc(String name) {
  var crc = 0;
  for (var b in utf8.encode(name)) {
    if (b >= 0x41 && b <= 0x5A) b += 0x20;
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}

/// [name]'s Symbol as a 64-bit int (the CRC64 symbolOf prints), memoised:
/// property keys are hashed from the same few hundred names every frame.
int symbolKey(String name) => _keyCache[name] ??= _crc(name);

String symbolOf(String name) => _hexCache[name] ??= () {
  final crc = symbolKey(name);
  return (crc >>> 32).toRadixString(16).padLeft(8, '0') +
      (crc & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}();
```

Export `symbolKey` from `mcsm_chore.dart` beside `symbolOf`.

`property_view.dart`:

```dart
final _keys = <String, int>{};

bool _isHexKey(String s) {
  if (s.length != 16) return false;
  for (var i = 0; i < 16; i++) {
    final c = s.codeUnitAt(i);
    if (!((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66))) return false;
  }
  return true;
}

/// A key name (or 16 lowercase hex digits) as its Symbol, memoised.
int keyOf(String name) => _keys[name] ??=
    _isHexKey(name) ? PropertyStore.parseKey(name) : symbolKey(name);
```

- [ ] **Step 4: Run the package suites.** `dart test` in `packages/mcsm_chore`, `packages/mcsm_runtime`, `packages/mcsm_game`. Expected: all pass.

- [ ] **Step 5: Measure.** Re-run Task 1's profile command into `runs/perf-a-keys`. Expected: `look.apply`, `look.refresh` and `binding.apply` drop clearly, and `tick.total` p50 drops by several ms. Record it.

- [ ] **Step 6: Commit**

```bash
git add packages/mcsm_chore/lib/src/symbol.dart packages/mcsm_chore/lib/mcsm_chore.dart packages/mcsm_chore/test/symbol_test.dart \
  packages/mcsm_runtime/lib/src/property_view.dart packages/mcsm_runtime/test/property_view_test.dart
git commit -m "perf: property-key names are interned (symbolKey/keyOf memoised, no RegExp per lookup)"
```

### Task 4: Property-set versions

**Files:**
- Modify: `packages/mcsm_runtime/lib/src/property_store.dart`
- Test: `packages/mcsm_runtime/test/property_store_test.dart` (append; create if absent)

**Interfaces:**
- Produces:
  - `PropSet.version` (int): `store.clock` at the set's last change. Changes are own keys written, put, removed or cleared, and parents added or removed.
  - `PropSet.deepVersion` (int): the max of `version` over the set and every ancestor.
  - `PropertyStore.clock`: a monotonic counter.

- [ ] **Step 1: Write the failing test**

```dart
  group('versions (perf: cached looks invalidate on any change)', () {
    test('own writes, removals and parent changes bump; parents propagate', () {
      final store = PropertyStore();
      final parent = store.named('p'), child = store.named('c');
      child.addParent(parent);
      final k = keyOf('Render Diffuse Color');
      final v0 = child.deepVersion;
      parent.create(k, 'Color', [1.0, 1.0, 1.0, 1.0]);
      final v1 = child.deepVersion;
      expect(v1, greaterThan(v0)); // a shared parent prop written (Review Focus 2)
      child.applyChoreValue(k, [0.5, 0.5, 0.5, 1.0]);
      final v2 = child.deepVersion;
      expect(v2, greaterThan(v1));
      child.remove(k);
      expect(child.deepVersion, greaterThan(v2)); // a removal (Review Focus 3)
      final v3 = child.deepVersion;
      expect(child.deepVersion, v3, reason: 'reads do not bump');
      child.get(k);
      expect(child.deepVersion, v3);
    });
  });
```

Use the store's real constructor and `named` accessor as they exist in `property_store.dart`. Check the top of the file and adapt the two creation lines if the API differs.

- [ ] **Step 2: Run to verify the failure.** `cd packages/mcsm_runtime && dart test test/property_store_test.dart`. Expected: `deepVersion` isn't defined.

- [ ] **Step 3: Implement.**
  - Add `int clock = 0;` to `PropertyStore`.
  - Add `int version = 0;` and a private `void _bump() => version = ++store.clock;` to `PropSet`.
  - Call `_bump()` in every method that mutates `_keys` or `parents`: `_writeLocal`, `put`, `remove` (on the target set), `removeKey`, `clearLocal`, `addParent`, `removeParent` (if present) and `create`/`setLocal` (if they write `_keys` directly).
  - `grep -n "_keys\[\|_keys\.\(remove\|clear\)\|parents\.\(add\|remove\|insert\|clear\)" property_store.dart` must show no unbumped site.
  - `deepVersion`:

```dart
  /// The latest change here or in any ancestor (parents are shared .prop
  /// sets: a write to one changes every agent that inherits it).
  int get deepVersion {
    var v = version;
    final seen = <PropSet>{this};
    final stack = [...parents];
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      if (!seen.add(p)) continue;
      if (p.version > v) v = p.version;
      stack.addAll(p.parents);
    }
    return v;
  }
```

- [ ] **Step 4: Run the runtime and game suites.** Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_runtime/lib/src/property_store.dart packages/mcsm_runtime/test/property_store_test.dart
git commit -m "runtime: PropSet versions (a store clock; deepVersion over the parents) for change-only consumers"
```

### Task 5: A2a — the look re-reads an agent's keys only when they changed

**Files:**
- Modify: `packages/mcsm_look/lib/src/look_frame.dart`
- Modify: `apps/mcsm_player/lib/src/app/session.dart` (pass `versionOf`)
- Test: `packages/mcsm_look/test/look_frame_test.dart`

**Interfaces:**
- Consumes: `PropSet.deepVersion` (Task 4); `Runtime.agentSet(name)` and `Runtime.agentTransientSet(name)` (mcsm_runtime).
- Produces: `LookFrame(slice, valueOf, {probes, int Function(String agent)? versionOf})`. With `versionOf`, `refresh()` keeps an `AgentLook` whose version is unchanged; without it, it clears every frame as today.

- [ ] **Step 1: Write the failing test** (`look_frame_test.dart`; use the file's existing slice or fixture helper for constructing a `LookFrame`, and keep its imports)

```dart
  test('with versionOf, refresh re-reads only agents whose version moved', () {
    var reads = 0;
    final values = <String, Object?>{'A|Render Diffuse Color': [1.0, 1.0, 1.0, 1.0]};
    final versions = <String, int>{'A': 1, 'B': 1};
    Object? valueOf(String agent, String key) {
      reads++;
      return values['$agent|$key'];
    }
    final f = LookFrame(fixtureSlice(), valueOf, versionOf: (a) => versions[a] ?? 0);
    f.agent('A');
    f.agent('B');
    f.refresh();
    reads = 0;
    f.agent('A');
    f.agent('B');
    expect(reads, 0, reason: 'unchanged agents keep their looks');
    versions['A'] = 2;
    values['A|Render Diffuse Color'] = [0.5, 0.5, 0.5, 1.0];
    f.refresh();
    expect(f.agent('A').diffuseColor.x, 0.5);
    expect(reads, greaterThan(0));
    final r = reads;
    f.agent('B');
    expect(reads, r, reason: 'B still cached');
  });
```

`fixtureSlice()` is whatever `look_frame_test.dart` already uses to build a `SliceIndex`. If it has none, build one with `mcsm_chore/testing.dart`'s `SliceFixture`, as `packages/mcsm_game/test/support/session_fixture.dart` does (a manifest with a `scene` agent).

- [ ] **Step 2: Run to verify the failure.** `cd packages/mcsm_look && dart test test/look_frame_test.dart`. Expected: no `versionOf` parameter.

- [ ] **Step 3: Implement** in `look_frame.dart`:

```dart
  LookFrame(this.slice, this.valueOf, {this.probes, this.versionOf})
    : lights = readLights(slice, valueOf),
      scene = SceneLook.read(slice, valueOf);

  /// An agent's property version (its sets' latest change); a look is
  /// re-read only when it moved. Null: every agent is re-read each frame.
  final int Function(String agent)? versionOf;
  final _versions = <String, int>{};

  AgentLook agent(String name) => _agents.putIfAbsent(name, () {
    if (versionOf case final v?) _versions[name] = v(name);
    return AgentLook.read(name, valueOf);
  });

  void refresh() {
    for (final l in lights) {
      refreshLight(l, (k) => valueOf(l.name, k));
    }
    scene = SceneLook.read(slice, valueOf);
    final v = versionOf;
    if (v == null) {
      _agents.clear();
      return;
    }
    _agents.removeWhere((name, _) => v(name) != _versions[name]);
  }
```

In the player's `session.dart`, construct the frame with:

```dart
        versionOf: (agent) {
          final r = runtime.agentSet(agent).deepVersion;
          final e = runtime.agentTransientSet(agent).deepVersion;
          return r > e ? r : e;
        },
```

The slice's static values (`agentValue`) never change, so the property sets' versions cover everything `valueOf` reads. Check `valueOf` in `session.dart`: it reads `runtime.properties(agent)`, which is the agent set plus the transient set, then the slice.

- [ ] **Step 4: Run the look suite and the player's `look_binding_test`** (toolchain, integration). Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_look/lib/src/look_frame.dart packages/mcsm_look/test/look_frame_test.dart apps/mcsm_player/lib/src/app/session.dart
git commit -m "look: agent looks are re-read only when the agent's property version moved"
```

### Task 6: A2b — lighting reuse

**Files:**
- Modify: `packages/mcsm_look/lib/src/look_frame.dart` (`beginSolve`, per-object cache)
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (call `frame.beginSolve()` after placing the lights; skip packing and writes for a reused result)
- Test: `packages/mcsm_look/test/look_frame_test.dart`

**Interfaces:**
- Produces:
  - `void LookFrame.beginSolve()`: snapshots the lights' state after their positions are set this frame.
  - `bool LookObject.reused`: true when `solve` returned the cached lighting.
  - `ObjectLighting solve(...)`: unchanged signature.

- [ ] **Step 1: Write the failing test**

```dart
  test('solve reuses lighting until a light, the object or the ambient changes', () {
    final f = LookFrame(fixtureSliceWithLights(), (a, k) => null);
    final o = LookObject('A', f.lights.first.groups.first, lightmapped: false)
      ..center = Vector3(0, 1, 0)
      ..radius = 1;
    f.beginSolve();
    final first = f.solve(o);
    f.beginSolve();
    final again = f.solve(o);
    expect(o.reused, isTrue);
    expect(again, same(first));
    f.lights.first.dimmer = 0.25; // Light Dimmer keyed (Review Focus 4)
    f.beginSolve();
    f.solve(o);
    expect(o.reused, isFalse);
    o.center = Vector3(0, 2, 0);
    f.beginSolve();
    f.solve(o);
    expect(o.reused, isFalse);
  });
```

`fixtureSliceWithLights()` is the test file's slice with at least one point light. If none exists, add light agents to the fixture manifest following `readLights`' expected keys (`Light Type`, `Light Groups`, colour, intensity), and note which helper you added.

- [ ] **Step 2: Run to verify the failure.** Expected: `beginSolve` and `reused` aren't defined.

- [ ] **Step 3: Implement**

```dart
// look_frame.dart
  List<double> _lightState = const [];
  int _lightsVersion = 0;

  /// Call after the lights' positions and directions are set for the frame:
  /// a changed light state invalidates every object's cached lighting.
  void beginSolve() {
    final s = <double>[
      for (final l in lights) ...[
        l.type.toDouble(), l.on ? 1 : 0, ...l.finalColor.storage,
        l.diffuseIntensity, l.specularIntensity, l.minDistance, l.maxDistance,
        l.wrap, l.toonPriority, ...l.position.storage, ...l.direction.storage,
        l.dynamicOnLightmap ? 1 : 0, l.keyLight ? 1 : 0, l.groups.length.toDouble(),
      ],
      ...scene.ambient.storage,
      scene.lightEnvEnabled ? 1 : 0, scene.lightEnvIntensity, scene.lightEnvSaturation,
      ...scene.lightEnvTint.storage,
    ];
    if (!_listEquals(s, _lightState)) {
      _lightState = s;
      _lightsVersion++;
    }
  }
```

In `solve`, after computing `env` (the probe sample is cheap and keeps its own cache):

```dart
    final key = _ObjKey(_lightsVersion, o.center, o.radius, env, a);
    if (o._cacheKey == key && o._cached != null) {
      o.reused = true;
      return o._cached!;
    }
    // ... existing lightObject(...) call ...
    o
      .._cacheKey = key
      .._cached = r
      ..reused = false;
```

`_ObjKey` compares by value:
- `lightsVersion`;
- `center` x/y/z and `radius`;
- the env SH list, elementwise;
- the `AgentLook` instance (`identical`), because a re-read look means changed agent keys (Task 5).

Light groups change only with the slice, so `groups.length` in the signature is enough. `previousSlot0` is not part of the key: it is set from the cached result, so it is stable while reused.

In `look_binding.dart` `update`:
- call `frame.beginSolve()` after the lights' `position`/`direction` assignments (before `lap(1)`);
- after `final lighting = frame.solve(...)`, when `o.look.reused && _packed.containsKey(id)`, skip `packLighting` and the `changed` scan, using the previous packed map. Material constants still follow `rebuild` and `specOn` as today.

- [ ] **Step 4: Run** the look suite and, on the toolchain, `integration_test/look_binding_test.dart` and `look_pixels_test.dart`. Expected: all pass.

- [ ] **Step 5: Measure** (Task 1 command, `runs/perf-a-look`). Expected: `look.solve` p50 drops from about 9 ms to under 2 ms in static stretches, with movement-heavy frames higher. Record it.

- [ ] **Step 6: Commit**

```bash
git add packages/mcsm_look/lib/src/look_frame.dart packages/mcsm_look/test/look_frame_test.dart packages/mcsm_look_scene/lib/src/look_binding.dart
git commit -m "look: per-object lighting is reused while its lights, bounds, LightEnv and agent look are unchanged"
```

### Task 7: A3 — change-only scene binding

**Files:**
- Modify: `apps/mcsm_player/lib/src/binding/scene_binding.dart`
- Modify: `apps/mcsm_player/lib/src/app/session.dart` (pass `versionOf` into `apply`)
- Test: `apps/mcsm_player/test/binding/binding_test.dart`

**Interfaces:**
- Consumes: the `versionOf` closure from Task 5 (same body).
- Produces: `SceneBinding.apply(states, props, {propertyAgents, int Function(String agent)? versionOf})`.

- [ ] **Step 1: Write the failing tests** (append to `binding_test.dart`, using the file's existing binding fixture, i.e. how its other tests build a `SceneBinding` over a small node tree)

```dart
  test('an unchanged joint value is not rewritten; a changed one is', () {
    final (binding, jointNode) = fixtureBindingWithJoint();
    final state = poseState(jointNode.name, Vector3(0, 1, 0));
    binding.apply({'A': state}, (a, k) => null);
    final m = jointNode.localTransform.clone();
    jointNode.localTransform = Matrix4.identity(); // changed by someone else
    binding.apply({'A': state}, (a, k) => null);
    // Review Focus 5: the skip needs the node to still hold the last write;
    // a node changed elsewhere in between gets the value written again.
    expect(jointNode.localTransform, m);
  });

  test('property reads are skipped for agents whose version did not move', () {
    var reads = 0;
    final (binding, _) = fixtureBindingWithJoint();
    Object? props(String a, String k) {
      reads++;
      return null;
    }
    binding.apply({}, props, propertyAgents: ['A'], versionOf: (_) => 1);
    final first = reads;
    binding.apply({}, props, propertyAgents: ['A'], versionOf: (_) => 1);
    expect(reads, first, reason: 'second apply reads nothing');
    binding.apply({}, props, propertyAgents: ['A'], versionOf: (_) => 2);
    expect(reads, greaterThan(first));
  });
```

`fixtureBindingWithJoint()` and `poseState()` are small helpers you add to the test file. They build a `SceneBinding` over one agent node `A` with one joint child, and an `AgentState` whose pose holds that joint. Follow the constructor that `binding_test.dart`'s existing binding tests use.

- [ ] **Step 2: Run to verify the failure** (toolchain): `flutter test test/binding/binding_test.dart`. Expected: no `versionOf` parameter.

- [ ] **Step 3: Implement.**
  - **Joints:** keep `_lastJoint` (an `Expando<Matrix4>` over nodes). Skip the write when the computed matrix equals both the last write and the node's current `localTransform`. Otherwise write it and remember it.
  - **Properties:** with `versionOf`, keep `_seenVersion[agent]`. In the `touched` loops (render scales, Location Info, visibility, mesh keys, D3D Mesh, mouths and the rest of the per-agent property block), skip an agent whose `versionOf(agent)` equals `_seenVersion[agent]`, unless it is new this frame. After processing an agent, record its version.
  - Agents in `states` whose pose changed are still handled by the joint loop, which does not depend on versions.

- [ ] **Step 4: Run** the player unit tests and the look integration tests on the toolchain. Expected: all pass. Also run the D1 capture check used in status-sp3f, `apps/mcsm_player/tool/run.sh` capture at 10.53 s: it must be byte-identical to a capture from HEAD~ (compare with `cmp`).

- [ ] **Step 5: Measure** (`runs/perf-a-binding`). Expected: `binding.apply` p50 from 5.5 ms to about 1–2 ms.

- [ ] **Step 6: Commit**

```bash
git add apps/mcsm_player/lib/src/binding/scene_binding.dart apps/mcsm_player/lib/src/app/session.dart apps/mcsm_player/test/binding/binding_test.dart
git commit -m "player: the scene binding skips unchanged joints and agents whose properties did not change"
```

### Task 8: A4 — profile-guided remainder

**Files:** decided by the profile. Candidates measured in the baseline:
- `particles.step` (2 ms, `packages/mcsm_particles/lib/src/emitter.dart`);
- `g.chores` (2.7–3.3 ms, `packages/mcsm_chore/lib/src/engine.dart`, `chore_inst.dart`);
- `paint.shadows` (1–2.6 ms, `packages/mcsm_look_scene/lib/src/shadows.dart`);
- `inputScript+autopilot` (0.9 ms).

- [ ] **Step 1: Profile.** Run a profile build with the VM service:
  - `flutter build macos --profile`;
  - launch with `--observe` or the profile build's VM service URI;
  - sample 30 s of free walk with `getCpuSamples`, as the perf research did (`/Volumes/external/mcsm-data/research/2026-10-13/perf/runs/profile-full/cpu`);
  - list the top 25 self and inclusive functions in the ledger.

- [ ] **Step 2: For each item taking ≥ 0.5 ms per frame,** in descending order, until `tick.total` + build/paint is ≤ 14 ms at p50:
  1. write a test pinning the item's current outputs (existing tests usually cover it; name the one you rely on in the ledger);
  2. remove the per-frame waste the profile names: allocations in inner loops, string keys, repeated lookups, list copies;
  3. run that package's suite and the player's look and binding tests;
  4. measure (Task 1 command, `runs/perf-a-<item>`);
  5. commit, one commit per item: `perf: <item> — <what changed>, <p50 before → after>`.

- [ ] **Step 3: Acceptance run.** Use Task 1's command into `runs/perf-a-final`. Expected: on every window, the UI frame (`tick.total` + `paint.*`) is ≤ 14 ms at p50, with fps ≥ 60 when vsync allows. Also:
  - `packages/mcsm_game/test/recording_data_test.dart` and `montage_data_test.dart` pass;
  - the D1 capture at 10.53 s is byte-identical to the pre-plan capture.

### Task 9: Status memory and docs

**Files:**
- Create: `docs/memory/status-perf.md`
- Modify: `CLAUDE.md` (index line)
- Modify: `docs/memory/status-debug-tools.md` (add `--profile` and the bench)

- [ ] **Step 1: Write `status-perf.md`** (frontmatter `name: status-perf`, `description`, `type: project`). Include:
  - the baseline;
  - the per-task before/after p50s;
  - the final table;
  - what phase B and C still owe (hitches and B3; the 8 ms UI budget and B2).
- [ ] **Step 2: Add the CLAUDE.md index line:** `- [Status: perf A done](docs/memory/status-perf.md): ...` with the measured result.
- [ ] **Step 3: Commit**

```bash
git add docs/memory/status-perf.md docs/memory/status-debug-tools.md CLAUDE.md
git commit -m "memory: perf phase A (hot paths) measured results"
```
