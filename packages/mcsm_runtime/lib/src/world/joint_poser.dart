part of 'world.dart';

/// One agent's skeleton under a pose, posing joints in its root space
/// (AgentWorld.jointLocal).
final class JointPoser {
  JointPoser._(this._sk, this._pose, this._byIndex);
  SkeletonData _sk;
  Map<String, JointValue> _pose;
  List<JointValue>? _byIndex;

  /// Made for the world's pose of its agent (refilled as it moves).
  bool _world = false;

  /// Joint [joint] (a name or its Symbol) in the agent's root space; null
  /// without such a joint. [prefixes] as AgentWorld.jointLocal takes them.
  Matrix4? local(String joint, {JointPrefixes? prefixes, Matrix4? into}) {
    final i = indexOf(joint);
    return i == null ? null : localAt(i, prefixes: prefixes, into: into);
  }

  /// The skeleton the joints' indices ([indexOf]) are of.
  Object get skeleton => _sk;

  /// The pose it reads.
  Map<String, JointValue> get pose => _pose;

  /// How many joints the skeleton has.
  int get jointCount => _sk.joints.length;

  /// Joint [joint]'s (a name or its Symbol) index in the skeleton; null
  /// without such a joint.
  int? indexOf(String joint) {
    // Per skeleton and name (the look-at input asks every frame; perf).
    final byName = _jointIndex[_sk] ??= {};
    return byName.containsKey(joint)
        ? byName[joint]
        : (byName[joint] = _find(_sk, joint));
  }

  static int? _find(SkeletonData sk, String j) {
    for (final (i, x) in sk.joints.indexed) {
      if (x.name == j || symbolOf(x.name) == j || x.name == symbolOf(j)) {
        return i;
      }
    }
    return null;
  }

  /// Joint [i] ([indexOf]) in the agent's root space, as [local]; written
  /// into [into] when given (returned), else into a new matrix.
  Matrix4 localAt(int i, {JointPrefixes? prefixes, Matrix4? into}) {
    final sk = _sk;
    // The chain from the root joint, per skeleton and joint (perf).
    final chains = _chains[sk] ??= List.filled(sk.joints.length, null);
    final chain = chains[i] ??= _chain(sk, i);
    final byIndex = _byIndex, p = _pose;
    final reader = byIndex == null && p is PoseReader ? p as PoseReader : null;
    final slots = reader == null ? null : _slotsOf(sk, reader);
    // `m = m * compose(...)` per joint, in place with one scratch matrix
    // (the same floats).
    final m = into == null ? Matrix4.identity() : (into..setIdentity());
    final t = _scratch;
    var from = 0;
    if (prefixes != null) {
      for (var c = chain.length - 1; c >= 0; c--) {
        if (prefixes[chain[c]] case final known?) {
          m.setFrom(known);
          from = c + 1;
          break;
        }
      }
    }
    for (var c = from; c < chain.length; c++) {
      final k = chain[c];
      final j = sk.joints[k];
      final slot = slots == null ? -1 : slots[k];
      if (slot >= 0) {
        reader!.readSlot(slot, _readRotation, _readTranslation);
        t.setFromTranslationRotationScale(
          _readTranslation,
          _readRotation,
          _one,
        );
      } else if (slots == null &&
          reader != null &&
          reader.readJoint(j.name, _readRotation, _readTranslation)) {
        t.setFromTranslationRotationScale(
          _readTranslation,
          _readRotation,
          _one,
        );
      } else {
        final v = byIndex != null ? byIndex[k] : (p[j.name] ?? j.rest);
        t.setFromTranslationRotationScale(v.translation, v.rotation, _one);
      }
      m.multiply(t);
      prefixes?.keep(k, m);
    }
    return m;
  }

  /// Each skeleton joint's slot in [reader]'s pose (-1 without one), made
  /// once per skeleton and pose layout; null for a reader without a layout.
  Int32List? _slotsOf(SkeletonData sk, PoseReader reader) {
    final layout = reader.layout;
    if (layout == null) return null;
    if (identical(layout, _slotLayout) && identical(sk, _slotSkeleton)) {
      return _slots;
    }
    return _newSlots(sk, reader, layout);
  }

  // alloc-cold: a poser's first pose of a skeleton and layout
  Int32List _newSlots(SkeletonData sk, PoseReader reader, Object layout) {
    final slots = Int32List(sk.joints.length);
    for (var k = 0; k < slots.length; k++) {
      slots[k] = reader.slotOf(sk.joints[k].name) ?? -1;
    }
    _slotLayout = layout;
    _slotSkeleton = sk;
    return _slots = slots;
  }

  Object? _slotLayout;
  SkeletonData? _slotSkeleton;
  Int32List? _slots;

  static Int32List _chain(SkeletonData sk, int i) {
    final up = <int>[];
    for (var k = i; k >= 0; k = sk.joints[k].parent) {
      up.add(k);
    }
    return Int32List.fromList(up.reversed.toList());
  }

  static final _jointIndex = Expando<Map<String, int?>>('joint index');
  static final _chains = Expando<List<Int32List?>>('joint chains');
  static final _scratch = Matrix4.zero();

  /// A [PoseReader]'s joint as read (no JointValue per joint read).
  static final _readRotation = Quaternion.identity();
  static final _readTranslation = Vector3.zero();
  static final _one = Vector3(1, 1, 1);
}

/// Chain products by joint index for one agent and pose (JointPoser.localAt
/// continues a joint from its nearest ancestor's): its matrices are kept
/// from frame to frame, and [clear] only moves the stamp that says which
/// hold (perf: a palette's joints made a matrix each, every frame).
final class JointPrefixes {
  final _matrices = <Matrix4?>[];
  var _stamps = Int32List(0);
  int _stamp = 1;

  void clear() => _stamp++;

  Matrix4? operator [](int k) =>
      k < _stamps.length && _stamps[k] == _stamp ? _matrices[k] : null;

  void keep(int k, Matrix4 m) {
    if (k >= _stamps.length) {
      _stamps = Int32List(k + 32)..setAll(0, _stamps);
      while (_matrices.length < _stamps.length) {
        _matrices.add(null);
      }
    }
    (_matrices[k] ??= Matrix4.zero()).setFrom(m);
    _stamps[k] = _stamp;
  }
}

/// A pose whose joints read into the caller's vector_math objects, the
/// same float32 values its [Map] view gives as a new [JointValue] (perf:
/// the replica's packed poses made one per joint of every chain walked).
abstract interface class PoseReader {
  /// Joint [name]'s rotation and translation into [q] and [t]; false when
  /// the pose lacks the joint.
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
