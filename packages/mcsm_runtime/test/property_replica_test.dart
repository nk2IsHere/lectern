// The property store's replication (perf plan C2): a tracked store's
// coalesced set/key deltas rebuild an identical store elsewhere (the sim
// isolate's sets on the UI isolate's replica).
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
    expect(d.sets.single.keys, [kA]);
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
}
