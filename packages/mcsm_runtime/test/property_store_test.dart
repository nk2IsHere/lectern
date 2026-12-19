import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

const kA = 0x1000, kB = 0x2000, kC = 0x3000;

void main() {
  late PropertyStore store;
  late List<String> calls;
  setUp(() {
    final records = <String, Map<String, Object?>>{
      'base.prop': {
        'version': 2,
        'flags': 0,
        'parents': [],
        'props': [
          {
            'type': 'int32',
            'key': {r'$sym': '0000000000001000'},
            'value': 1,
          },
          {
            'type': 'bool',
            'key': {r'$sym': '0000000000002000'},
            'value': false,
          },
        ],
      },
      'mid.prop': {
        'version': 2,
        'flags': 0,
        'parents': [
          {r'$handle': '0000000000000aaa', 'file': 'base.prop'},
        ],
        'props': [
          {
            'type': 'float',
            'key': {r'$sym': '0000000000003000'},
            'value': 0.5,
          },
        ],
      },
    };
    store = PropertyStore(loadRecord: (f) => records[f.toLowerCase()]);
    calls = [];
  });

  void flush() => store.flush(
    (set, key, fn) => calls.add(
      '$fn ${set.name} ${key.toRadixString(16)}=${set.get(key)?.value}',
    ),
  );

  test('lookups go to own keys, then parents depth-first; missing → null', () {
    final mid = store.resource('mid.prop')!;
    expect(mid.get(kC)!.value, 0.5);
    expect(mid.get(kA)!.value, 1);
    expect(mid.get(kA)!.type, 'int32');
    expect(mid.get(0x9999), isNull);
    expect(store.resource('nope.prop'), isNull);
  });

  test(
    'a write to a parent-only key overrides locally; a missing key is a no-op',
    () {
      final agent = store.agent('Reuben')
        ..addParent(store.resource('mid.prop')!);
      expect(agent.set(kA, 5), isTrue);
      expect(agent.get(kA)!.value, 5);
      expect(agent.get(kA)!.type, 'int32');
      expect(store.resource('base.prop')!.get(kA)!.value, 1);
      expect(agent.set(0x9999, 1), isFalse);
      expect(agent.get(0x9999), isNull);
    },
  );

  test(
    'callbacks are deferred and coalesce; equal writes are silent; restore still calls',
    () {
      final s = store.named('logic_game')..create(kA, 'int32', 0);
      s.addKeyCallback(kA, 'f');
      s.set(kA, 1);
      s.set(kA, 2);
      expect(calls, isEmpty);
      flush();
      expect(calls, ['f logic_game 1000=2']);
      s.set(kA, 2);
      flush();
      expect(calls, hasLength(1));
      s.set(kA, 3);
      s.set(kA, 2);
      flush();
      expect(calls.last, 'f logic_game 1000=2');
      expect(calls, hasLength(2));
    },
  );

  // GetKeyInfo(flags 2) finds the key in the set's own keys along the write
  // targets, else creates it fresh in the last target; KeyInfo::SetValue
  // guards only an existing value.
  test('a write equal to an inherited value creates the local key and calls '
      'back; a second equal write is silent', () {
    final agent = store.agent('Reuben')..addParent(store.resource('mid.prop')!);
    final inherited = agent.get(kA)!.value;
    agent.addKeyCallback(kA, 'f');
    flush();
    calls.clear();
    expect(agent.set(kA, inherited), isTrue);
    expect(agent.own(kA)?.value, inherited);
    flush();
    expect(calls, ['f agent:reuben 1000=$inherited']);
    agent.set(kA, inherited);
    flush();
    expect(calls, hasLength(1));
  });

  test(
    'a parent write reaches a child that inherits the key, not one that overrides it',
    () {
      final base = store.resource('base.prop')!;
      final inherit = store.agent('A')..addParent(base);
      final override = store.agent('B')..addParent(base);
      override.set(kA, 7);
      inherit.addKeyCallback(kA, 'i');
      override.addKeyCallback(kA, 'o');
      flush();
      calls.clear();
      base.set(kA, 2);
      flush();
      expect(calls, ['i agent:a 1000=2']);
    },
  );

  test(
    'flush rules: the counter always advances; duplicates are ignored; callbacks registered or queued in a flush run in it',
    () {
      final s = store.named('x')
        ..create(kA, 'int32', 0)
        ..create(kB, 'bool', false);
      expect(store.counter, 0);
      flush();
      expect(store.counter, 1);
      expect(s.addKeyCallback(kA, 'f'), isTrue);
      expect(s.addKeyCallback(kA, 'f'), isFalse);
      s.addKeyCallback(kB, 'g');
      s.set(kA, 1);
      store.flush((set, key, fn) {
        calls.add('$fn');
        if (fn == 'f') set.set(kB, true);
      });
      expect(calls, ['f', 'g']);
      expect(store.counter, 2);
    },
  );

  test(
    'create keeps an existing local key; remove drops only the local key',
    () {
      final s = store.agent('C')..addParent(store.resource('base.prop')!);
      s.create(kC, 'float', 1.5);
      s.create(kC, 'int32', 9);
      expect(s.get(kC)!.type, 'float');
      expect(s.get(kC)!.value, 1.5);
      s.set(kA, 4);
      expect(s.remove(kA), isTrue);
      expect(s.get(kA)!.value, 1);
      expect(s.remove(kA), isFalse);
    },
  );

  test(
    'chore output: written when it differs from the current value, so it overrides a direct write while animated',
    () {
      final s = store.agent('D')..create(kB, 'bool', false);
      s.addKeyCallback(kB, 'v');
      s.applyChoreValue(kB, true);
      flush();
      expect(calls, ['v agent:d 2000=true']);
      s.applyChoreValue(kB, true);
      flush();
      expect(calls, hasLength(1));
      s.set(kB, false);
      s.applyChoreValue(kB, true);
      expect(s.get(kB)!.value, true);
    },
  );

  group('the write target (agent props → runtime props, REPORT-api-rest A)', () {
    test(
      'writes, creates and removals through a set with a target land in the target',
      () {
        final runtime = store.named('runtime')
          ..addParent(store.resource('mid.prop')!);
        final transient = store.named('transient')..addParent(runtime);
        final agent = store.agent('Hero')
          ..addParent(transient)
          ..writeTarget = runtime;
        agent.addKeyCallback(kA, 'cb');
        expect(agent.set(kA, 7), isTrue);
        expect(agent.own(kA), isNull);
        expect(runtime.own(kA)!.value, 7);
        expect(agent.get(kA)!.value, 7);
        agent.create(0x4000, 'bool', true);
        expect(runtime.own(0x4000)!.value, true);
        agent.applyChoreValue(kC, 0.25);
        expect(runtime.own(kC)!.value, 0.25);
        flush();
        expect(calls, ['cb agent:hero 1000=7']);
        expect(agent.remove(kA), isTrue);
        expect(agent.get(kA)!.value, 1);
        // PropertyRemove is RemoveKey on the target: the agent's
        // key callbacks run with the inherited value (a dlog's
        // `PropertyRemove(AgentGetProperties(x), kIdleAnim)` restores the
        // class idle through the WalkAnimator's callback).
        flush();
        expect(calls, ['cb agent:hero 1000=7', 'cb agent:hero 1000=1']);
      },
    );

    test('the key owner is the set holding the effective value', () {
      final mid = store.resource('mid.prop')!;
      final base = store.resource('base.prop')!;
      expect(identical(mid.ownerOf(kC), mid), isTrue);
      expect(identical(mid.ownerOf(kA), base), isTrue);
      expect(mid.ownerOf(0x9999), isNull);
    });
  });

  test(
    'clearCallbacks(keep:) drops only the callbacks it doesn\'t keep (a Lua reset keeps the engine\'s)',
    () {
      final mid = store.resource('mid.prop')!;
      mid.addKeyCallback(kA, 'lua');
      mid.addKeyCallback(kA, 'engine');
      store.clearCallbacks(keep: (fn) => fn == 'engine');
      mid.set(kA, 5);
      flush();
      expect(calls, ['engine mid.prop ${kA.toRadixString(16)}=5']);
    },
  );

  // Perf: change-only consumers (the look, the binding) key their
  // caches on these versions.
  group('versions', () {
    test('own writes, removals and parent changes bump; parents propagate; '
        'reads do not', () {
      final s = PropertyStore();
      final parent = s.named('p'), child = s.named('c');
      final v0 = child.deepVersion;
      child.addParent(parent);
      final v1 = child.deepVersion;
      expect(v1, greaterThan(v0));
      // A shared parent prop written (Review Focus 2).
      parent.create(kA, 'int32', 1);
      final v2 = child.deepVersion;
      expect(v2, greaterThan(v1));
      child.applyChoreValue(kA, 2);
      final v3 = child.deepVersion;
      expect(v3, greaterThan(v2));
      // A removal (Review Focus 3).
      expect(child.remove(kA), isTrue);
      final v4 = child.deepVersion;
      expect(v4, greaterThan(v3));
      child.get(kA);
      child.has(kB);
      expect(child.deepVersion, v4);
      child.put(kB, PropValue('bool', true));
      expect(child.deepVersion, greaterThan(v4));
      final v5 = child.deepVersion;
      child.clearLocal();
      expect(child.deepVersion, greaterThan(v5));
    });

    // perf (episode): walks are memoized per store clock; a shared parent
    // read through one child and then another stays right, and a cycle
    // memoizes nothing it cut short.
    test('memoized walks: shared parents, diamonds and cycles', () {
      final s = PropertyStore();
      final shared = s.named('shared'), x = s.named('x'), y = s.named('y');
      x.addParent(shared);
      y.addParent(shared);
      shared.create(kA, 'int32', 1);
      final w = shared.version;
      expect(x.deepVersion, w);
      expect(y.deepVersion, w);
      y.create(kB, 'int32', 2);
      expect(x.deepVersion, w);
      expect(y.deepVersion, y.version);
      final a = s.named('a'), b = s.named('b'), c = s.named('c');
      a.addParent(b);
      b.addParent(c);
      c.addParent(a);
      a.create(kA, 'int32', 3);
      final top = a.version;
      // a's walk cuts the cycle at a: b and c must still see a's write.
      expect(a.deepVersion, top);
      expect(b.deepVersion, top);
      expect(c.deepVersion, top);
      c.create(kB, 'int32', 4);
      expect(a.deepVersion, c.version);
      expect(b.deepVersion, c.version);
    });

    // perf (the UI's per-agent versions): a memo holds across the clock
    // until the set or an ancestor changes. Random parents and writes, each
    // answer checked against the latest version among the set's ancestors.
    test('memos across clocks match a full walk', () {
      final s = PropertyStore();
      final sets = [for (var i = 0; i < 40; i++) s.named('s$i')];
      int expected(PropSet x) {
        var v = x.version;
        for (final p in x.parents) {
          final pv = expected(p);
          if (pv > v) v = pv;
        }
        return v;
      }

      var seed = 12345;
      int next(int n) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed % n;
      }

      List<int> expectedKeys(PropSet x) {
        final out = <int>{};
        void walk(PropSet s) {
          out.addAll(s.ownKeys);
          s.parents.forEach(walk);
        }

        walk(x);
        BigInt u(int k) => BigInt.from(k).toUnsigned(64);
        return out.toList()..sort((a, b) => u(a).compareTo(u(b)));
      }

      // Keys on both sides of the sign bit (the unsigned order).
      const keyPool = [kA, kB, kA + 1, -0x7000000000000000, -2, 0x7fff0000];
      for (var step = 0; step < 6000; step++) {
        final i = next(sets.length);
        switch (next(6)) {
          case 0 when i > 0:
            // Parents have lower numbers: no cycles.
            sets[i].addParent(sets[next(i)]);
          case 1:
            sets[i].put(
              keyPool[next(keyPool.length)],
              PropValue('int32', step),
            );
          case 2:
            sets[i].removeKey(keyPool[next(keyPool.length)]);
          case 3:
            expect(sets[i].keys(), expectedKeys(sets[i]), reason: 'step $step');
          default:
            expect(
              sets[i].deepVersion,
              expected(sets[i]),
              reason: 'step $step',
            );
        }
      }
    });

    // perf (the build isolate's replica): a set keeps its parents' answers
    // for the keys it lacks, and a write or removal of a key forgets that
    // key's answer below it. Random parents, writes and reads, each answer
    // checked against a full walk.
    test('inherited answers match a full walk', () {
      final s = PropertyStore();
      final sets = [for (var i = 0; i < 30; i++) s.named('s$i')];
      PropValue? walk(PropSet x, int k, Set<PropSet> seen) {
        if (!seen.add(x)) return null;
        final own = x.own(k);
        if (own != null) return own;
        for (final p in x.parents) {
          final v = walk(p, k, seen);
          if (v != null) return v;
        }
        return null;
      }

      var seed = 777;
      int next(int n) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed % n;
      }

      const keyPool = [kA, kB, kC, -0x7000000000000000];
      for (var step = 0; step < 20000; step++) {
        final i = next(sets.length);
        final k = keyPool[next(keyPool.length)];
        switch (next(9)) {
          case 0 when i > 0 && next(4) == 0:
            sets[i].addParent(sets[next(i)]);
          case 1:
            sets[i].put(k, PropValue('int32', step));
          case 2:
            sets[i].removeKey(k);
          case 3:
            sets[i].setLocal(k, 'int32', step);
          case 4:
            sets[i].create(k, 'int32', step);
          case 5 when next(20) == 0:
            sets[i].clearLocal();
          default:
            expect(
              sets[i].get(k),
              same(walk(sets[i], k, Set.identity())),
              reason: 'step $step',
            );
        }
      }
    });
  });

  // perf: lookups and versions walk the parents without allocating; a
  // parent cycle still terminates and finds keys anywhere on it.
  test('a parent cycle: get finds keys on it and misses terminate', () {
    final s = PropertyStore();
    final a = s.named('a'), b = s.named('b'), c = s.named('c');
    a.addParent(b);
    b.addParent(c);
    c.addParent(a);
    c.create(kA, 'int32', 7);
    expect(a.get(kA)?.value, 7);
    expect(b.get(kB), isNull);
    expect(a.deepVersion, greaterThan(0));
    // A diamond: the first parent in list order wins.
    final d = s.named('d'), l = s.named('l'), r = s.named('r');
    d
      ..addParent(l)
      ..addParent(r);
    l.create(kC, 'int32', 1);
    r.create(kC, 'int32', 2);
    expect(d.get(kC)?.value, 1);
  });

  test('own keys keep their values and order through removals and re-adds', () {
    // Enough keys, removals and re-adds that the key table compacts while
    // a removed key comes back (the case a stale index once broke).
    final s = store.named('churn');
    final want = <int, int>{};
    for (var round = 0; round < 6; round++) {
      for (var i = 0; i < 40; i++) {
        // Large keys, as crc64 values are, and small ones.
        final k = i.isEven ? (i << 56) | 0xdead : i + 1;
        if ((i + round) % 3 == 0 && want.containsKey(k)) {
          s.removeKey(k);
          want.remove(k);
        } else {
          // A key written again keeps its place; a new one goes last.
          s.setLocal(k, 'int32', round * 100 + i);
          want[k] = round * 100 + i;
        }
      }
    }
    for (final MapEntry(:key, :value) in want.entries) {
      expect(s.own(key)?.value, value);
      expect(s.get(key)?.value, value);
    }
    expect(s.ownKeys.toList(), want.keys.toList());
  });

  test('a removed key added again while the table compacts', () {
    // Eight keys fill the first table; six removed, one of them added again
    // makes the table compact: the others must still be found.
    final s = store.named('compact');
    final keys = [for (var i = 0; i < 8; i++) (i + 1) << 40];
    for (final k in keys) {
      s.setLocal(k, 'int32', k >> 40);
    }
    for (final k in keys.take(6)) {
      s.removeKey(k);
    }
    s.setLocal(keys[0], 'int32', 100);
    expect(s.own(keys[6])?.value, 7);
    expect(s.own(keys[7])?.value, 8);
    expect(s.own(keys[0])?.value, 100);
    expect(s.ownKeys.toList(), [keys[6], keys[7], keys[0]]);
  });

  test('the store of rows made again keeps every set and its keys', () {
    // More sets and records than the first store holds: the store is made
    // again for its entities and for its pools while sets keep growing.
    final sets = <PropSet>[];
    final want = <Map<int, int>>[];
    for (var n = 0; n < 2500; n++) {
      final s = store.named('grow$n');
      final w = <int, int>{};
      for (var i = 0; i < n % 41; i++) {
        final k = (n * 7919 + i) * -0x61c8864680b583eb;
        s.setLocal(k, 'int32', n + i);
        w[k] = n + i;
        if (i % 5 == 4) {
          final first = w.keys.first;
          s.removeKey(first);
          w.remove(first);
        }
      }
      sets.add(s);
      want.add(w);
    }
    for (var n = 0; n < sets.length; n++) {
      final s = sets[n];
      for (final MapEntry(:key, :value) in want[n].entries) {
        expect(s.own(key)?.value, value);
      }
      expect(s.ownKeys.toList(), want[n].keys.toList());
      expect(s.own(n * 31 + 1), isNull);
    }
  });

  test('the store made again keeps parents, answers, targets and versions', () {
    // Children that read their parents' keys hold answers. Sets made after
    // them make the store again for its entities and every pool.
    final base = store.named('base');
    for (var i = 0; i < 20; i++) {
      base.setLocal(i + 1, 'int32', i);
    }
    final kids = <PropSet>[];
    for (var n = 0; n < 300; n++) {
      final k = store.named('kid$n')
        ..addParent(base)
        ..flags = n
        ..writeTarget = base;
      for (var i = 0; i < 20; i++) {
        expect(k.get(i + 1)?.value, i);
      }
      expect(k.get(1000 + n), isNull);
      kids.add(k);
    }
    final versions = [for (final k in kids) k.version];
    final deep = [for (final k in kids) k.deepVersion];
    for (var n = 0; n < 3000; n++) {
      final s = store.named('more$n');
      for (var i = 0; i < n % 13; i++) {
        s.setLocal(i + 7, 'int32', n);
      }
      if (n % 3 == 0) s.addParent(kids[n % kids.length]);
      s.get(5);
    }
    for (var n = 0; n < kids.length; n++) {
      final k = kids[n];
      expect(k.flags, n);
      expect(k.writeTarget, same(base));
      expect(k.parents, [base]);
      expect(k.version, versions[n]);
      expect(k.deepVersion, deep[n]);
      for (var i = 0; i < 20; i++) {
        expect(k.get(i + 1)?.value, i);
      }
      expect(k.get(1000 + n), isNull);
    }
    // A write into the parent reaches every child's answer.
    base.setLocal(3, 'int32', 99);
    for (final k in kids) {
      expect(k.get(3)?.value, 99);
      expect(k.deepVersion, base.version);
    }
  });

  test('every write survives the frames that the store publishes', () {
    // Each publish begins the next frame in another slot, which gets only
    // the pages that the writes stamped. A write in place that misses its
    // stamp reads back stale two frames later.
    final base = store.named('pbase');
    final kids = <PropSet>[];
    final want = <int, int>{};
    for (var frame = 0; frame < 60; frame++) {
      base.setLocal(frame % 7 + 1, 'float', frame + 0.5);
      base.setLocal(frame % 3 + 20, 'String', 'text $frame');
      base.setLocal(30, 'Vector3', [frame + 0.25, 1.0, -2.0]);
      want[frame % 7 + 1] = frame;
      final k = store.named('pkid$frame')..addParent(base);
      if (frame.isOdd) k.writeTarget = base;
      k.flags = frame;
      kids.add(k);
      for (var n = 0; n < 40; n++) {
        store.named('pfill$frame/$n').setLocal(n + 100, 'int32', n);
      }
      if (frame % 5 == 0) base.removeKey(frame % 7 + 1);
      if (frame % 5 == 0) want.remove(frame % 7 + 1);
      expect(store.publish(), greaterThan(0));
      expect(store.checkRows(), isNull);
      for (final k in kids) {
        expect(k.parents, [base]);
        for (var key = 1; key <= 7; key++) {
          final v = k.get(key)?.value;
          expect(v, want[key] == null ? isNull : want[key]! + 0.5);
        }
      }
      for (var i = 0; i < kids.length; i++) {
        expect(kids[i].flags, i);
        expect(kids[i].writeTarget, i.isOdd ? same(base) : isNull);
      }
      for (var n = 0; n < 40; n++) {
        expect(store.named('pfill$frame/$n').own(n + 100)?.value, n);
      }
    }
  });

  test('every write reaches each slot as a logged range', () {
    // The writes in place of the info and the value words reach the next
    // slot as logged ranges, from the five frames since the slot's last
    // one. A reader that binds every frame sees each one, and so does one
    // that binds every 11th frame.
    final s = PropertyStore();
    final sets = [for (var i = 0; i < 40; i++) s.named('lg$i')];
    for (var i = 1; i < sets.length; i++) {
      if (i % 4 == 0) sets[i].addParent(sets[i ~/ 2]);
    }
    final a = PropsReader(), b = PropsReader(keepMost: 1);
    var seed = 11;
    int next(int n) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    }

    void same(PropsReader r) {
      for (final set in sets) {
        final e = r.setOf(set.storeKey!);
        expect(r.live(e), isTrue);
        expect('${r.ownKeysOf(e)}', '${set.ownKeys.toList()}');
        for (final k in set.ownKeys) {
          expect('${r.ownPropValue(e, k)}', '${set.own(k)}', reason: '$k');
        }
      }
    }

    for (var frame = 0; frame < 120; frame++) {
      for (var w = next(30); w > 0; w--) {
        final set = sets[next(sets.length)], k = next(12) + 1;
        switch (next(10)) {
          case 0:
            set.removeKey(k);
          case 1:
            set.setLocal(k, 'String', 'v${next(5)}');
          case 2:
            set.setLocal(k, 'Vector3', [next(9) + 0.5, 1.0, 2.0]);
          case 3:
            set.setLocal(k, 'Quaternion', [0.0, next(9) + 0.5, 1.0, 2.0]);
          default:
            set.setLocal(k, 'int32', next(1000));
        }
      }
      final t = s.takeTables();
      a.apply(t);
      b.apply(t);
      // Now and then a slot further behind than the log.
      if (frame % 13 == 5) s.forgetLog();
      final store = s.storesMade, f = s.publish();
      expect(s.checkCopied(), isNull);
      expect(a.bind(store, f), isTrue);
      same(a);
      if (frame % 11 == 0 && b.bind(store, f)) same(b);
    }
    a.close();
    b.close();
  });

  test('a set made after one went takes its entity, empty', () {
    final s = PropertyStore();
    final base = s.named('fbase')..setLocal(1, 'int32', 1);
    final reader = PropsReader()..apply(s.takeTables());
    final gone = s.named('fgone')
      ..addParent(base)
      ..setLocal(2, 'String', 'gone')
      ..setLocal(3, 'DCArray<int>', [1, 2]);
    reader.apply(s.takeTables());
    var frame = s.publish();
    expect(reader.bind(s.storesMade, frame), isTrue);
    final e = reader.setOf('runtime:fgone');
    s.releaseRows(gone);
    final made = s.named('fmade')..setLocal(4, 'float', 0.5);
    reader.apply(s.takeTables());
    frame = s.publish();
    expect(s.checkCopied(), isNull);
    expect(s.checkRows(), isNull);
    expect(reader.bind(s.storesMade, frame), isTrue);
    expect(reader.setOf('runtime:fgone'), -1);
    final m = reader.setOf('runtime:fmade');
    expect(m, e);
    expect(reader.ownKeysOf(m), [4]);
    expect(reader.parentsOf(m), isEmpty);
    expect(reader.get(m, 1), -1);
    expect(reader.valueAt(reader.get(m, 4)), 0.5);
    expect(made.get(2), isNull);
    expect(made.get(1), isNull);
    made.addParent(base);
    expect(made.get(1)?.value, 1);
    for (var f = 0; f < 8; f++) {
      made.setLocal(5, 'int32', f);
      reader.apply(s.takeTables());
      frame = s.publish();
      expect(s.checkCopied(), isNull);
      expect(reader.bind(s.storesMade, frame), isTrue);
      expect(reader.valueAt(reader.get(m, 5)), f);
      expect(reader.valueAt(reader.get(m, 1)), 1);
    }
    reader.close();
  });

  test('a reader reads the published frames in place', () {
    final s = PropertyStore();
    final base = s.named('rbase')
      ..setLocal(1, 'float', 1.5)
      ..setLocal(2, 'String', 'two');
    final kid = s.named('rkid')
      ..addParent(base)
      ..setLocal(3, 'Vector3', [1.0, 2.0, 3.0]);
    final reader = PropsReader()..apply(s.takeTables());
    var frame = s.publish();
    expect(reader.bind(s.storesMade, frame), isTrue);
    final k = reader.setOf('runtime:rkid');
    expect(k, greaterThan(0));
    expect(reader.valueAt(reader.get(k, 1)), 1.5);
    expect(reader.valueAt(reader.get(k, 2)), 'two');
    expect(reader.valueAt(reader.get(k, 3)), [1.0, 2.0, 3.0]);
    expect(reader.typeAt(reader.get(k, 3)), 'Vector3');
    expect(reader.get(k, 4), -1);
    // The next frame's writes show once its slot is bound.
    kid.setLocal(1, 'float', 7.5);
    base.removeKey(2);
    reader.apply(s.takeTables());
    frame = s.publish();
    expect(reader.valueAt(reader.get(k, 1)), 1.5);
    expect(reader.bind(s.storesMade, frame), isTrue);
    expect(reader.valueAt(reader.get(k, 1)), 7.5);
    expect(reader.get(k, 2), -1);
    // A store made again sends itself whole, and the reader attaches to it.
    final made = s.storesMade;
    for (var n = 0; n < 1500; n++) {
      s.named('rmore$n').setLocal(5, 'int32', n);
    }
    expect(s.storesMade, greaterThan(made));
    for (var f = 0; f < 3; f++) {
      kid.setLocal(6, 'int32', f);
      reader.apply(s.takeTables());
      frame = s.publish();
      expect(reader.bind(s.storesMade, frame), isTrue);
      expect(reader.valueAt(reader.get(reader.setOf('runtime:rkid'), 6)), f);
      expect(
        reader.valueAt(reader.get(reader.setOf('runtime:rmore77'), 5)),
        77,
      );
      expect(reader.valueAt(reader.get(reader.setOf('runtime:rkid'), 1)), 7.5);
    }
    reader.close();
  });

  test('a reader that holds every slot makes the store again', () {
    // A reader that keeps every slot and binds none, as one on a busy
    // isolate does. The writer then copies its last published slot into a
    // new store, and the writes go on.
    final s = PropertyStore();
    final set = s.named('stall')..setLocal(1, 'int32', 0);
    final stalled = PropsReader(keepMost: 100)..apply(s.takeTables());
    final made = s.storesMade;
    for (var f = 1; f <= 20; f++) {
      set.setLocal(1, 'int32', f);
      s.named('stall$f').setLocal(2, 'String', 's$f');
      s.publish();
      expect(s.checkRows(), isNull);
    }
    expect(s.storesMade, greaterThan(made));
    expect(s.publishCensus, isNot(contains(' 0 slot waits')));
    // A reader of the new store reads the last frame.
    final fresh = PropsReader()..apply(s.takeTables());
    final frame = s.publish();
    expect(fresh.bind(s.storesMade, frame), isTrue);
    final e = fresh.setOf('runtime:stall');
    expect(fresh.valueAt(fresh.get(e, 1)), 20);
    expect(fresh.valueAt(fresh.get(fresh.setOf('runtime:stall9'), 2)), 's9');
    stalled.close();
    fresh.close();
  });

  test('values of the object form are bytes that a reader decodes', () {
    final s = PropertyStore();
    final set = s.named('bytes');
    final list = <Object?>[1, 'two', 3.5, null, true];
    set
      ..setLocal(1, 'DCArray<int>', list)
      ..setLocal(2, 'LocationInfo', {
        r'$type': 'LocationInfo',
        'node': 'root',
        'pos': [1.0, 2.0, 3.0],
      })
      ..setLocal(3, 'Floats', Float32List.fromList([0.5, 1.5]))
      ..setLocal(4, 'Map<String,int>', {'a': 1, 'b': 2});
    final reader = PropsReader()..apply(s.takeTables());
    var frame = s.publish();
    expect(s.checkRows(), isNull);
    expect(reader.bind(s.storesMade, frame), isTrue);
    final e = reader.setOf('runtime:bytes');
    expect(reader.valueAt(reader.get(e, 1)), [1, 'two', 3.5, null, true]);
    expect(reader.valueAt(reader.get(e, 2)), {
      r'$type': 'LocationInfo',
      'node': 'root',
      'pos': [1.0, 2.0, 3.0],
    });
    expect(reader.valueAt(reader.get(e, 3)), [0.5, 1.5]);
    // A change in place encodes the value again, and the replaced values
    // go when the set's bytes are compacted.
    for (var n = 0; n < 200; n++) {
      list.add('more $n');
      PropSet.noteValueMutated(list, added: 'more $n');
      if (n % 3 == 0) set.setLocal(4, 'Map<String,int>', {'a': n});
      if (n % 50 == 0) {
        frame = s.publish();
        expect(s.checkRows(), isNull);
        expect(reader.bind(s.storesMade, frame), isTrue);
        final got = reader.valueAt(reader.get(e, 1))! as List;
        expect(got.length, list.length);
        expect(got.last, list.last);
      }
    }
    set.removeKey(2);
    frame = s.publish();
    expect(s.checkRows(), isNull);
    expect(reader.bind(s.storesMade, frame), isTrue);
    expect(reader.get(e, 2), -1);
    expect(reader.valueAt(reader.get(e, 4)), {'a': 198});
    reader.close();
  });

  test('a replica that takes tables reads in place and follows versions', () {
    final sim = PropertyStore();
    final base = sim.create('tbase.prop')!..setLocal(1, 'float', 1.5);
    sim.agent('bea')
      ..addParent(base)
      ..setLocal(2, 'DCArray<int>', [1, 2]);
    final replica = PropertyStore();
    final reader = PropsReader();
    replica.backing = reader;
    void frame() {
      final t = sim.takeTables();
      reader.apply(t);
      final store = sim.storesMade, f = sim.publish();
      expect(reader.bind(store, f), isTrue);
      replica.applyTables(t);
    }

    frame();
    // A set that only the sim made is found by its store key, read in place.
    final prefs = replica.byStoreKey('tbase.prop')!;
    expect(prefs.own(1)?.value, 1.5);
    expect(replica.byStoreKey('tnone.prop'), isNull);
    final r = replica.agent('bea');
    final b = replica.byStoreKey('tbase.prop') ?? replica.create('tbase.prop')!;
    expect(r.get(1)?.value, 1.5);
    expect(r.get(2)?.value, [1, 2]);
    expect(r.isOrInherits(b), isTrue);
    final v0 = r.deepVersion;
    final marks = replica.keyMarks, tick = marks.tick;
    base.setLocal(1, 'float', 4.5);
    frame();
    expect(r.get(1)?.value, 4.5);
    expect(r.deepVersion, isNot(v0));
    // A set that only the replica holds answers its parents' keys in place,
    // again after each write, while the structure clock stays.
    final local = replica.named('tlocal')..addParent(b);
    expect(local.get(1)?.value, 4.5);
    final struct = replica.structClock;
    base.setLocal(1, 'float', 4.75);
    frame();
    expect(local.get(1)?.value, 4.75);
    expect(replica.structClock, struct);
    expect(marks.tick, greaterThan(tick));
    expect(replica.applied, contains(r));
    // A store made again comes whole, with no written keys or changed sets
    // of its own: every key counts as written and every set as changed.
    replica.countKey(1);
    final clock = replica.keyClock(1)!;
    base.setLocal(1, 'float', 5.5);
    final made = sim.storesMade;
    for (var n = 0; n < 1500; n++) {
      sim.named('tgrow$n').setLocal(7, 'int32', n);
    }
    frame();
    expect(sim.storesMade, greaterThan(made));
    expect(r.get(1)?.value, 5.5);
    expect(replica.keyClock(1), greaterThan(clock));
    expect(replica.applied, contains(r));
    reader.close();
  });
}
