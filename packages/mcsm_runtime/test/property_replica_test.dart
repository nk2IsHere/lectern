// The property store's replication: a tracked store's
// coalesced set/key deltas rebuild an identical store elsewhere (the sim
// isolate's sets on the UI isolate's replica).
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

const kA = 0x1000, kB = 0x2000, kC = 0x3000;

Map<String, Object?> _record(List<String> parents, Map<int, Object?> props) => {
  'version': 2,
  'flags': 0,
  'parents': [
    for (final p in parents) {r'$handle': '0000000000000aaa', 'file': p},
  ],
  'props': [
    for (final MapEntry(:key, :value) in props.entries)
      {
        'type': value is bool ? 'bool' : (value is int ? 'int32' : 'float'),
        'key': {r'$sym': key.toRadixString(16).padLeft(16, '0')},
        'value': value,
      },
  ],
};

final _records = <String, Map<String, Object?>>{
  'base.prop': _record([], {kA: 1, kB: false}),
  'mid.prop': _record(['base.prop'], {kC: 0.5}),
};

PropertyStore _store() => PropertyStore(loadRecord: (f) => _records[f]);

/// Every set [a] names (by its store key) reads the same in [b]: own keys,
/// parents (by name) and resolved values for [keys].
void expectSame(PropertyStore a, PropertyStore b, List<int> keys) {
  for (final s in a.sets) {
    final key = s.storeKey;
    if (key == null) continue;
    final r = b.byStoreKey(key);
    expect(r, isNotNull, reason: 'replica lacks $key');
    expect(
      [for (final p in r!.parents) p.storeKey],
      [for (final p in s.parents) p.storeKey],
      reason: '$key parents',
    );
    expect(r.flags, s.flags, reason: '$key flags');
    expect(r.writeTarget?.storeKey, s.writeTarget?.storeKey);
    expect(r.ownKeys.toSet(), s.ownKeys.toSet(), reason: '$key own keys');
    for (final k in keys) {
      expect(
        '${r.get(k)?.type} ${r.get(k)?.value}',
        '${s.get(k)?.type} ${s.get(k)?.value}',
        reason: '$key key $k',
      );
    }
  }
}

void main() {
  // perf (the build isolate): the replica's sets keep their parents'
  // answers for keys they lack while each frame's delta writes and removes
  // keys; every answer matches the sim's.
  test('inherited answers on the replica follow each delta', () {
    final sim = _store()..startTracking();
    final sets = [for (var i = 0; i < 12; i++) sim.named('agent-runtime:s$i')];
    for (var i = 1; i < sets.length; i++) {
      sets[i].addParent(sets[i ~/ 2]);
    }
    final replica = _store()..applyDelta(sim.takeDelta());
    var seed = 99;
    int next(int n) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    }

    const keys = [kA, kB, kC];
    for (var frame = 0; frame < 400; frame++) {
      for (var w = 0; w < 3; w++) {
        final s = sets[next(sets.length)];
        final k = keys[next(keys.length)];
        if (next(3) == 0) {
          s.removeKey(k);
        } else {
          s.setLocal(k, 'int32', frame * 10 + w);
        }
      }
      replica.applyDelta(sim.takeDelta());
      for (final s in sets) {
        final r = replica.byStoreKey(s.storeKey!)!;
        for (final k in keys) {
          expect(r.get(k)?.value, s.get(k)?.value, reason: 'frame $frame');
        }
      }
    }
  });

  test('an untracked store has no delta', () {
    final s = _store();
    s.named('x').put(kA, const PropValue('int32', 1));
    expect(s.takeDelta().sets, isEmpty);
  });

  test('sets made before tracking start are sent whole', () {
    final sim = _store();
    final x = sim.agent('jesse')..addParent(sim.resource('mid.prop')!);
    x.put(kB, const PropValue('bool', true));
    sim.startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    expectSame(sim, replica, [kA, kB, kC]);
    expect(replica.byStoreKey('agent:jesse')!.get(kA)?.value, 1);
  });

  test('a key removed and set again in a frame keeps the game\'s order', () {
    final sim = _store()..startTracking();
    final x = sim.named('agent-transient:scene');
    x
      ..setLocal(kA, 'int32', 1)
      ..setLocal(kB, 'int32', 2);
    final replica = _store()..applyDelta(sim.takeDelta());
    // kA leaves and comes back behind kB; kC is new after it.
    x
      ..removeKey(kA)
      ..setLocal(kA, 'int32', 3)
      ..setLocal(kC, 'float', 0.5)
      ..setLocal(kB, 'int32', 4);
    replica.applyDelta(sim.takeDelta());
    final r = replica.byStoreKey(x.storeKey!)!;
    expect(r.ownKeys.toList(), x.ownKeys.toList());
    expect(r.ownKeys.toList(), [kB, kA, kC]);
    expect(r.get(kB)?.value, 4);
  });

  test('writes, removals, clears, parents and write targets replicate', () {
    final sim = _store()..startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    final r = sim.named('agent-runtime:jesse');
    final x = sim.agent('jesse')
      ..addParent(r)
      ..writeTarget = r;
    r.addParent(sim.resource('mid.prop')!);
    replica.applyDelta(sim.takeDelta());
    expectSame(sim, replica, [kA, kB, kC]);

    x.set(kA, 7); // lands in r (the write target)
    x.setLocal(kB, 'bool', true);
    r.forceLocal(kC, 'float', 0.25);
    replica.applyDelta(sim.takeDelta());
    expectSame(sim, replica, [kA, kB, kC]);

    r.remove(kC);
    x.removeKey(kB);
    replica.applyDelta(sim.takeDelta());
    expectSame(sim, replica, [kA, kB, kC]);

    r.clearLocal();
    r.put(kB, const PropValue('bool', false));
    replica.applyDelta(sim.takeDelta());
    expectSame(sim, replica, [kA, kB, kC]);
  });

  test('a key written many times between deltas is sent once', () {
    final sim = _store()..startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    final s = sim.named('n');
    for (var i = 0; i < 50; i++) {
      s.setLocal(kA, 'int32', i);
    }
    final d = sim.takeDelta();
    expect(d.sets, hasLength(1));
    expect(d.keysOf(d.sets.single), [kA]);
    replica.applyDelta(d);
    expect(replica.byStoreKey('runtime:n')!.get(kA)?.value, 49);
  });

  test('a set the replica made first takes the sim\'s content', () {
    final sim = _store()..startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    // The replica reads mid.prop before the sim loads it.
    final early = replica.resource('mid.prop')!;
    expect(early.get(kA)?.value, 1);
    sim.resource('mid.prop')!.setLocal(kA, 'int32', 5);
    replica.applyDelta(sim.takeDelta());
    expect(identical(replica.resource('mid.prop'), early), isTrue);
    expectSame(sim, replica, [kA, kB, kC]);
    expect(early.get(kA)?.value, 5);
  });

  test('detached sets replicate by id as parents', () {
    final sim = _store()..startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    final d = sim.detached('embedded')..put(kA, const PropValue('int32', 3));
    sim.agent('a').addParent(d);
    replica.applyDelta(sim.takeDelta());
    expect(replica.byStoreKey('agent:a')!.get(kA)?.value, 3);
  });

  test('a replica change moves the set\'s version', () {
    final sim = _store()..startTracking();
    final replica = _store()..applyDelta(sim.takeDelta());
    sim.named('n').put(kA, const PropValue('int32', 1));
    replica.applyDelta(sim.takeDelta());
    final n = replica.byStoreKey('runtime:n')!;
    final v = n.deepVersion;
    sim.named('n').setLocal(kA, 'int32', 2);
    replica.applyDelta(sim.takeDelta());
    expect(n.deepVersion, greaterThan(v));
  });

  // A replica across isolates gets copies: a container the game changes in
  // place (ContainerInsertElement and the rest, no write to the set) reaches
  // it through the keys that hold the container.
  group('containers changed in place', () {
    Object? copy(Object? v) => switch (v) {
      final List l => [for (final x in l) copy(x)],
      final Map m => {for (final e in m.entries) e.key: copy(e.value)},
      _ => v,
    };
    PropDelta copied(PropDelta d) => PropDelta(
      d.sets,
      keys: Int64List.fromList(d.keys),
      objects: [for (final v in d.objects) PropValue(v.type, copy(v.value))],
      typesFrom: d.typesFrom,
      types: [...d.types],
      stringIds: [...d.stringIds],
      strings: [...d.strings],
    );

    test('a copied replica sees an array grow', () {
      final sim = _store()..startTracking();
      final replica = _store();
      final r = sim.named('agent-runtime:group');
      final members = <Object?>['a'];
      r.put(kA, PropValue('DCArray<String>', members));
      replica.applyDelta(copied(sim.takeDelta()));
      members.add('b');
      PropSet.noteValueMutated(members, added: 'b');
      replica.applyDelta(copied(sim.takeDelta()));
      expect(replica.byStoreKey(r.storeKey!)!.own(kA)!.value, ['a', 'b']);
    });

    test('a container inside one, and one added later', () {
      final sim = _store()..startTracking();
      final replica = _store();
      final r = sim.named('agent-runtime:group');
      final inner = <Object?>[1];
      final outer = <String, Object?>{
        r'$map': [
          ['k', inner],
        ],
      };
      r.put(kB, PropValue('Map<String,DCArray<int>>', outer));
      replica.applyDelta(copied(sim.takeDelta()));
      inner.add(2);
      PropSet.noteValueMutated(inner);
      replica.applyDelta(copied(sim.takeDelta()));
      Object? held() => replica.byStoreKey(r.storeKey!)!.own(kB)!.value;
      expect(held(), {
        r'$map': [
          [
            'k',
            [1, 2],
          ],
        ],
      });
      final later = <Object?>[];
      (outer[r'$map']! as List).add(['l', later]);
      PropSet.noteValueMutated(outer, added: ['l', later]);
      later.add(3);
      PropSet.noteValueMutated(later);
      replica.applyDelta(copied(sim.takeDelta()));
      expect(held(), {
        r'$map': [
          [
            'k',
            [1, 2],
          ],
          [
            'l',
            [3],
          ],
        ],
      });
    });

    test('a key that no longer holds the container is not sent', () {
      final sim = _store()..startTracking();
      final r = sim.named('agent-runtime:group');
      final old = <Object?>['a'];
      r.put(kA, PropValue('DCArray<String>', old));
      r.put(kA, PropValue('DCArray<String>', <Object?>['z']));
      sim.takeDelta();
      old.add('b');
      PropSet.noteValueMutated(old);
      expect(sim.takeDelta().sets, isEmpty);
    });
  });

  test('a local detached set reaches the replica only once referenced', () {
    final sim = _store()..startTracking();
    final ui = _store();
    final base = sim.resource('base.prop')!;
    ui.applyDelta(sim.takeDelta());
    final copy = sim.detached('bundle:save/a', local: true)
      ..addParent(base)
      ..put(kC, PropValue('float', 2.0));
    expect(sim.takeDelta().sets, isEmpty);
    expect(copy.local, isTrue);
    sim.named('live').addParent(copy);
    final d = sim.takeDelta();
    expect([for (final c in d.sets) c.name], containsAll(['live', copy.name]));
    expect(copy.local, isFalse);
    ui.applyDelta(d);
    expect(ui.byStoreKey('runtime:live')!.get(kC)?.value, 2.0);
    expect(ui.byStoreKey('runtime:live')!.get(kA)?.value, 1);
  });

  // The delta sends a value from its record's words. The replica gets the
  // same value back with the same element types and key order, and a value
  // that the words cannot hold goes whole.
  test('every value form reaches the replica as the same value', () {
    final sim = _store()..startTracking();
    final ui = _store()..applyDelta(sim.takeDelta());
    final values = <(String, Object?)>[
      ('bool', true),
      ('int32', 7),
      ('int64', 1 << 62),
      ('float', -0.0),
      ('float', double.nan),
      ('String', 'text'),
      ('Symbol', <String, dynamic>{r'$sym': 'abc'}),
      ('Symbol', <String, dynamic>{r'$sym': 'abc', 'name': 'x'}),
      ('Symbol', <String, dynamic>{'name': 'x', r'$sym': 'abc'}),
      ('Handle<>', <String, dynamic>{r'$handle': 'h', 'file': 'f.prop'}),
      ('Vector3', <double>[1, 2, 3]),
      ('Vector2', <dynamic>[1, 2.5]),
      ('Color', <num>[1, 0.5, 0, 1]),
      ('Vector2', <int>[3, 4]),
      ('Vector3', Float32List.fromList([1, 2, 3])),
      ('Polar', <dynamic>[1, 2, 3, 4, 5]),
      ('Vector3', <Object>[1.0, 2.0, 3.0]),
      ('DCArray<float>', <double>[1, 2]),
      ('LocationInfo', <String, dynamic>{r'$type': 'LocationInfo'}),
    ];
    final set = sim.named('forms');
    for (final (i, (type, v)) in values.indexed) {
      set.put(0x9000 + i, PropValue(type, v));
    }
    ui.applyDelta(sim.takeDelta());
    final got = ui.byStoreKey('runtime:forms')!;
    for (final (i, (type, v)) in values.indexed) {
      final r = got.get(0x9000 + i)!;
      expect(r.type, type);
      expect(r.value.runtimeType, v.runtimeType, reason: '$type $v');
      if (v is double) {
        expect(
          (r.value! as double).isNegative == v.isNegative &&
              ((r.value! as double).isNaN == v.isNaN),
          isTrue,
        );
        if (!v.isNaN) expect(r.value, v);
      } else if (v is Map) {
        expect((r.value! as Map).keys.toList(), v.keys.toList());
        expect(r.value, v);
      } else {
        expect(r.value, v);
      }
    }
  });

  test('a String id let go and taken again sends the new String', () {
    final sim = _store()..startTracking();
    final ui = _store()..applyDelta(sim.takeDelta());
    final set = sim.named('texts')
      ..put(kA, const PropValue('String', 'a'))
      ..put(kB, const PropValue('String', 'b'));
    ui.applyDelta(sim.takeDelta());
    set
      ..put(kA, const PropValue('String', 'c'))
      ..put(kC, const PropValue('String', 'd'));
    ui.applyDelta(sim.takeDelta());
    final got = ui.byStoreKey('runtime:texts')!;
    expect(
      [got.get(kA)?.value, got.get(kB)?.value, got.get(kC)?.value],
      ['c', 'b', 'd'],
    );
  });
}
