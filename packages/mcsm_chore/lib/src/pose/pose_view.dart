import 'dart:collection';
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart' show JointValue;
import '../slice/slice_index.dart' show SkeletonData;
import 'pose_store.dart';
import 'poses.g.dart';

/// A pose whose joints read into the caller's vector_math objects, the
/// same float32 values its [Map] view gives as a new [JointValue].
abstract interface class PoseReader {
  /// Joint [name]'s rotation and translation into [q] and [t]. Returns
  /// false when the pose lacks the joint.
  bool readJoint(String name, Quaternion q, Vector3 t);

  /// One object per order of joints that poses share, or null when the pose
  /// has none. [slotOf] answers the same for poses of one layout.
  Object? get layout;

  /// Joint [name]'s slot for [readSlot], or null when the pose lacks it.
  int? slotOf(String name);

  /// The rotation and translation at [slot] into [q] and [t], the values
  /// that [readJoint] reads for the joint of that slot.
  void readSlot(int slot, Quaternion q, Vector3 t);
}

/// The names of a skeleton's slots in the pose store. A skeleton with unique
/// joint names has one slot per joint, any other one slot per name in the
/// order of its first joint.
final class PoseSlots {
  // alloc-cold: once per skeleton
  factory PoseSlots(SkeletonData skeleton, int row) {
    if (skeleton.uniqueNames) {
      return PoseSlots._(skeleton, row, true, skeleton.names, null);
    }
    final slots = <String, int>{};
    for (final n in skeleton.names) {
      slots.putIfAbsent(n, () => slots.length);
    }
    return PoseSlots._(
      skeleton,
      row,
      false,
      List.unmodifiable(slots.keys),
      slots,
    );
  }

  PoseSlots._(this.skeleton, this.row, this.unique, this.names, this._slots);

  final SkeletonData skeleton;

  /// The skeleton's row in the asset tables.
  final int row;
  final bool unique;
  final List<String> names;
  final Map<String, int>? _slots;

  int get length => names.length;

  int? slotOf(String name) => unique ? skeleton.indexOf(name) : _slots![name];
}

/// One agent's entity in the pose store and the slots of the skeleton that
/// its `PoseLocal` holds. The engine keeps one per agent.
final class PoseEntity {
  /// The store of the entity, null until it has one.
  ChorePoses? store;
  int id = -1;
  PoseSlots? slots;

  /// The engine's object that owns the entity.
  Object? owner;
}

/// One range of an agent's pose or absolute pose in the bound slot of the
/// pose store, read where it is asked for. Read-only. Each read of a joint
/// as a value makes a new [JointValue].
final class PoseView extends MapBase<String, JointValue> implements PoseReader {
  PoseView(this.entity, {required this.world, required this.range});

  final PoseEntity entity;

  PosesTables get _t => entity.store!.tables;

  /// The pose, else the absolute pose.
  final bool world;

  /// The range, 0 or 1.
  final int range;

  PoseSlots get _s => entity.slots!;

  /// The slots of the entity, null before its first finish or after its
  /// agent was forgotten. The view is empty then.
  PoseSlots? get _slots => entity.slots;

  /// The skeleton of a pose over one with unique joint names, else null.
  SkeletonData? get skeleton {
    final s = _slots;
    return s != null && s.unique ? s.skeleton : null;
  }

  /// The pool of the bound slot that holds the floats from [offset] on.
  Float32List get data =>
      world ? _t.poseWorld.jointsData : _t.poseAbsolute.jointsData;

  /// The first float of the range.
  int get offset =>
      (world
          ? _t.poseWorld.jointsOffset(entity.id)
          : _t.poseAbsolute.jointsOffset(entity.id)) +
      range * _s.length * 7;

  JointValue _at(int i) {
    final o = offset + i * 7, d = data;
    return JointValue(
      Quaternion(d[o], d[o + 1], d[o + 2], d[o + 3]),
      Vector3(d[o + 4], d[o + 5], d[o + 6]),
    );
  }

  @override
  bool readJoint(String name, Quaternion q, Vector3 t) {
    final i = _slots?.slotOf(name);
    if (i == null) return false;
    readSlot(i, q, t);
    return true;
  }

  @override
  Object? get layout => _slots;

  @override
  int? slotOf(String name) => _slots?.slotOf(name);

  @override
  void readSlot(int slot, Quaternion q, Vector3 t) {
    final o = offset + slot * 7, d = data;
    q.setValues(d[o], d[o + 1], d[o + 2], d[o + 3]);
    t.setValues(d[o + 4], d[o + 5], d[o + 6]);
  }

  @override
  JointValue? operator [](Object? key) {
    if (key is! String) return null;
    final i = _slots?.slotOf(key);
    return i == null ? null : _at(i);
  }

  @override
  bool containsKey(Object? key) => key is String && _slots?.slotOf(key) != null;

  @override
  Iterable<String> get keys => _slots?.names ?? const [];

  @override
  int get length => _slots?.length ?? 0;

  @override
  bool get isEmpty => length == 0;

  @override
  bool get isNotEmpty => length != 0;

  @override
  Iterable<JointValue> get values => [for (var i = 0; i < length; i++) _at(i)];

  @override
  void forEach(void Function(String key, JointValue value) action) {
    final names = _slots?.names ?? const <String>[];
    for (var i = 0; i < names.length; i++) {
      action(names[i], _at(i));
    }
  }

  @override
  void operator []=(String key, JointValue value) =>
      throw UnsupportedError('a chore pose is read-only');

  @override
  JointValue? remove(Object? key) =>
      throw UnsupportedError('a chore pose is read-only');

  @override
  void clear() => throw UnsupportedError('a chore pose is read-only');
}
