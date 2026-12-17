import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart' show PoseReader, SkeletonData;
import 'package:prismarine_ecs/prismarine_ecs.dart';
import 'package:vector_math/vector_math.dart' show Matrix4, Vector3;

import '../../sim/packed_pose.dart' show PoseKeys;

/// The fields of the binds' asset table.
const _fields = [
  FieldDef('count', FieldType.u32),
  FieldDef('parent', FieldType.i32, pool: true),
  FieldDef('order', FieldType.i32, pool: true),
  FieldDef('slot', FieldType.i32, pool: true),
  FieldDef('rest', FieldType.f32, count: 7, pool: true),
  FieldDef('inverse', FieldType.f32, count: 16, pool: true),
];

/// The columns of a binds table on one isolate. Per row the joint count,
/// then per joint in runs from the row's offsets the parent, a joint order
/// with each parent before its children, the slot in the pose, the rest
/// value as rotation x, y, z, w and translation x, y, z, and the inverse of
/// the rest chain, 16 floats column by column.
final class JointBindViews {
  // alloc-cold: once per table and isolate
  JointBindViews(AssetTable t)
    : count = t.u32(0),
      parent = t.i32(1),
      parentAt = t.offsets(1),
      order = t.i32(2),
      orderAt = t.offsets(2),
      slot = t.i32(3),
      slotAt = t.offsets(3),
      rest = t.f32(4),
      restAt = t.offsets(4),
      inverse = t.f32(5),
      inverseAt = t.offsets(5);

  final Uint32List count;
  final Int32List parent, order, slot;
  final Uint32List parentAt, orderAt, slotAt, restAt, inverseAt;
  final Float32List rest, inverse;
}

/// The binds of the build's posed skeletons, one row per skeleton and pose
/// layout, made at the first pose of that pair and not changed after. A
/// table that is full is made again at twice its size with the same rows.
final class JointBinds {
  // alloc-cold: once per frame source
  JointBinds() {
    _make();
  }

  late AssetTable _t;
  late JointBindViews views;

  /// Moves with each table made.
  int generation = 0;
  int _rows = 32, _joints = 32 * 128;
  int _used = 0, _usedJoints = 0;

  /// The skeleton and layout of each row, in order.
  final _pairs = <(SkeletonData, Object?)>[];
  final _byPair = HashMap<SkeletonData, Map<Object?, int>>.identity();

  /// The tables that a pool may still read, freed by [takeRetired]'s caller.
  final _retired = <AssetTable>[];

  /// The layout of a pose whose values are by joint, slot k for joint k.
  static final byJoint = Object();

  AssetDescriptor describe() => _t.describe();

  /// Returns the row of [skeleton] under [layout]. [slots] gives the slot of
  /// each joint by name, a [PoseReader] or [PoseKeys]. A layout of
  /// [byJoint] has slot k for joint k and one of null no slots.
  int rowOf(SkeletonData skeleton, Object? layout, Object? slots) {
    final had = _byPair[skeleton]?[layout];
    if (had != null) return had;
    return _add(skeleton, layout, slots);
  }

  // alloc-cold: a skeleton's first pose of a layout
  int _add(SkeletonData sk, Object? layout, Object? slotOf) {
    final n = sk.joints.length;
    if (_used == _rows || _usedJoints + n > _joints) {
      while (_usedJoints + n > _joints) {
        _joints *= 2;
      }
      if (_used == _rows) _rows *= 2;
      _retired.add(_t);
      _make();
      for (final (s, l) in List.of(_pairs)) {
        _fill(s, l, _slotOf(s, l, null));
      }
    }
    final slots = _slotOf(sk, layout, slotOf);
    final row = _fill(sk, layout, slots);
    _pairs.add((sk, layout));
    (_byPair[sk] ??= HashMap.identity())[layout] = row;
    return row;
  }

  /// The slots of the rows made so far, kept for a table made again.
  final _slots = <Int32List>[];

  // alloc-cold: a skeleton's first pose of a layout
  Int32List _slotOf(SkeletonData sk, Object? layout, Object? slotOf) {
    final i = _pairs.indexWhere(
      (p) => identical(p.$1, sk) && identical(p.$2, layout),
    );
    if (i >= 0) return _slots[i];
    final n = sk.joints.length;
    final slots = Int32List(n);
    for (var k = 0; k < n; k++) {
      final name = sk.joints[k].name;
      slots[k] = identical(layout, byJoint)
          ? k
          : switch (slotOf) {
                  final PoseReader r => r.slotOf(name),
                  final PoseKeys keys => keys.indexOf(name),
                  _ => null,
                } ??
                -1;
    }
    _slots.add(slots);
    return slots;
  }

  // alloc-cold: a table made
  void _make() {
    _t = AssetTable.create(
      'joint binds',
      rows: _rows,
      fields: _fields,
      pools: {
        'parent': _joints,
        'order': _joints,
        'slot': _joints,
        'rest': _joints,
        'inverse': _joints,
      },
    );
    views = JointBindViews(_t);
    _used = 0;
    _usedJoints = 0;
    generation++;
  }

  // alloc-cold: a skeleton's first pose of a layout
  int _fill(SkeletonData sk, Object? layout, Int32List slots) {
    final row = _used++;
    final n = sk.joints.length;
    _usedJoints += n;
    final t = _t, v = views;
    v.count[row] = n;
    final p0 = t.place(1, row, n), o0 = t.place(2, row, n);
    final s0 = t.place(3, row, n), r0 = t.place(4, row, n);
    final i0 = t.place(5, row, n);
    final done = Uint8List(n);
    var next = 0;
    void visit(int k) {
      if (done[k] != 0) return;
      done[k] = 1;
      final p = sk.joints[k].parent;
      if (p >= 0 && p < n) visit(p);
      v.order[o0 + next++] = k;
    }

    for (var k = 0; k < n; k++) {
      final j = sk.joints[k];
      v.parent[p0 + k] = j.parent;
      v.slot[s0 + k] = slots[k];
      final q = j.rest.rotation, tr = j.rest.translation;
      v.rest
        ..[r0 + k * 7] = q.x
        ..[r0 + k * 7 + 1] = q.y
        ..[r0 + k * 7 + 2] = q.z
        ..[r0 + k * 7 + 3] = q.w
        ..[r0 + k * 7 + 4] = tr.x
        ..[r0 + k * 7 + 5] = tr.y
        ..[r0 + k * 7 + 6] = tr.z;
      visit(k);
    }
    // The rest chain of each joint as World.jointLocal makes it over an
    // empty pose, inverted by Matrix4.inverted.
    final chains = List<Matrix4?>.filled(n, null);
    final local = Matrix4.zero();
    for (var i = 0; i < n; i++) {
      final k = v.order[o0 + i];
      final j = sk.joints[k];
      local.setFromTranslationRotationScale(
        j.rest.translation,
        j.rest.rotation,
        _one,
      );
      final p = j.parent;
      final m = p >= 0 && p < n ? chains[p]!.clone() : Matrix4.identity();
      m.multiply(local);
      chains[k] = m;
      // A rest chain without an inverse skins its joint at the identity.
      final inverse = Matrix4.identity();
      if (inverse.copyInverse(m) == 0.0) inverse.setIdentity();
      v.inverse.setAll(i0 + k * 16, inverse.storage);
    }
    return row;
  }

  static final _one = Vector3(1, 1, 1);

  /// Returns the tables made before the current one and forgets them.
  List<AssetTable> takeRetired() {
    final out = List.of(_retired);
    _retired.clear();
    return out;
  }

  /// Frees every table.
  void close() {
    for (final t in _retired) {
      t.close();
    }
    _retired.clear();
    _t.close();
  }
}
