// The pose mix writes each placed pose into the open slot of a target store,
// on the engine's isolate and on worker isolates: the target holds each
// agent's world pose bit for bit, frame after frame.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show calloc;
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

/// A target of two slots in native memory, each [floats] floats long, the
/// frame's slot open.
final class _Target implements PoseTarget {
  _Target(int floats)
    : poolFloats = floats,
      _raw = [for (var s = 0; s < 2; s++) calloc<Float>(floats)];

  final List<Pointer<Float>> _raw;

  @override
  final int poolFloats;

  @override
  List<int> get poolAddresses => [for (final p in _raw) p.address];

  @override
  int openSlot = 0;

  @override
  int openFrame = 1;

  Uint32List bits(int slot) =>
      _raw[slot].cast<Uint32>().asTypedList(poolFloats);

  void free() {
    for (final p in _raw) {
      calloc.free(p);
    }
  }
}

final _f = Float32List(1);
final _u = Uint32List.view(_f.buffer);

int _bitsOf(double x) {
  _f[0] = x;
  return _u[0];
}

List<int> _pose(Map<String, JointValue> p) => [
  for (final v in p.values) ...[
    for (final x in v.rotation.storage) _bitsOf(x),
    for (final x in v.translation.storage) _bitsOf(x),
  ],
];

void main() {
  useSliceFixture();

  for (final workers in [0, 2]) {
    test(
      'the placed poses are in the open slot of the target on $workers '
      'workers',
      () => _target(workers),
    );
  }
}

Future<void> _target(int workers) async {
  const agents = 12;
  fx
    ..json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        for (var i = 0; i < agents; i++)
          {'name': 'J$i', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
      ],
    })
    ..clip('walk', keys: [(0, 0), (1, 1), (2, 0.5), (4, 2)])
    ..chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [anm('walk', 100)],
        [
          for (var i = 0; i < agents; i++) ('J$i', [0]),
        ],
      ),
    );
  final e = engine();
  final target = _Target(agents * 4096);
  e.poses.setTarget(target);
  if (workers > 0) {
    await e.poses.startWorkers(workers);
    e.poses.parallelOps = 0;
  }
  e
    ..play('c.chore')
    ..advance(1 / 30);
  var placed = false;
  for (var f = 0; f < 60; f++) {
    // Each frame writes the other slot, which starts with the last one's
    // floats as a store's copy forward gives them.
    target
      ..openSlot = f & 1
      ..openFrame = f + 1;
    target.bits(f & 1).setAll(0, target.bits((f + 1) & 1));
    final got = e.evaluate();
    for (var i = 0; i < agents; i++) {
      final view = got['J$i']!.pose as PoseView;
      final entity = view.entity, slots = entity.slots!;
      if (!placed) {
        e.poses.placeOut(entity.id, i * 4096, slots.length, slots.row);
        continue;
      }
      expect(
        e.poses.wroteOut(entity.id, f + 1, view.range, slots.length, slots.row),
        isTrue,
        reason: 'J$i $f',
      );
      final want = _pose(view);
      final bits = target.bits(f & 1);
      expect(
        bits.sublist(i * 4096, i * 4096 + want.length),
        want,
        reason: 'J$i $f',
      );
    }
    placed = true;
    e.advance(1 / 30);
    if (e.poses.starting case final s?) await s;
  }
  if (workers > 0) expect(e.poses.pooledRuns, greaterThan(40));
  await e.closePoses();
  target.free();
}
