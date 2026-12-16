part of 'world.dart';

/// One agent's skeleton under a pose, posing joints in its root space
/// (AgentWorld.jointLocal).
final class JointPoser {
  JointPoser._(this._sk, this._pose, this._byIndex);
  SkeletonData _sk;
  Map<String, JointValue> _pose;
  List<JointValue>? _byIndex;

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
      _localInto(k, t, slots, reader);
      m.multiply(t);
      prefixes?.keep(k, m);
    }
    return m;
  }

  /// Writes joint [k]'s own transform under the pose into [t].
  void _localInto(int k, Matrix4 t, Int32List? slots, PoseReader? reader) {
    final j = _sk.joints[k];
    final slot = slots == null ? -1 : slots[k];
    if (slot >= 0) {
      reader!.readSlot(slot, _readRotation, _readTranslation);
      t.setFromTranslationRotationScale(_readTranslation, _readRotation, _one);
    } else if (slots == null &&
        reader != null &&
        reader.readJoint(j.name, _readRotation, _readTranslation)) {
      t.setFromTranslationRotationScale(_readTranslation, _readRotation, _one);
    } else {
      final byIndex = _byIndex;
      final v = byIndex != null ? byIndex[k] : (_pose[j.name] ?? j.rest);
      t.setFromTranslationRotationScale(v.translation, v.rotation, _one);
    }
  }

  /// Writes joint [i] in the agent's root space, as [localAt] makes it,
  /// into [table] at `i * 16` with its parents first. Each joint made is
  /// marked with [stamp] in [stamps]. A joint whose stamp is [stamp] is not
  /// made again.
  void globalInto(int i, Float32List table, Int32List stamps, int stamp) {
    if (stamps[i] == stamp) return;
    final byIndex = _byIndex, p = _pose;
    final reader = byIndex == null && p is PoseReader ? p as PoseReader : null;
    _globalInto(
      i,
      table,
      stamps,
      stamp,
      reader == null ? null : _slotsOf(_sk, reader),
      reader,
    );
  }

  void _globalInto(
    int i,
    Float32List table,
    Int32List stamps,
    int stamp,
    Int32List? slots,
    PoseReader? reader,
  ) {
    if (stamps[i] == stamp) return;
    final parent = _sk.joints[i].parent;
    if (parent >= 0) _globalInto(parent, table, stamps, stamp, slots, reader);
    _localInto(i, _scratch, slots, reader);
    if (parent < 0) {
      _product(_identity, 0, table, i * 16);
    } else {
      _product(table, parent * 16, table, i * 16);
    }
    stamps[i] = stamp;
  }

  /// Writes the product of the 16 floats of [a] from [at] and [_scratch]
  /// into [out] from [to], in [Matrix4.multiply]'s order and rounding.
  static void _product(Float32List a, int at, Float32List out, int to) {
    final m00 = a[at], m10 = a[at + 1], m20 = a[at + 2], m30 = a[at + 3];
    final m01 = a[at + 4], m11 = a[at + 5], m21 = a[at + 6], m31 = a[at + 7];
    final m02 = a[at + 8], m12 = a[at + 9], m22 = a[at + 10], m32 = a[at + 11];
    final m03 = a[at + 12], m13 = a[at + 13], m23 = a[at + 14];
    final m33 = a[at + 15];
    final n = _scratch.storage;
    final n00 = n[0], n10 = n[1], n20 = n[2], n30 = n[3];
    final n01 = n[4], n11 = n[5], n21 = n[6], n31 = n[7];
    final n02 = n[8], n12 = n[9], n22 = n[10], n32 = n[11];
    final n03 = n[12], n13 = n[13], n23 = n[14], n33 = n[15];
    out[to] = (m00 * n00) + (m01 * n10) + (m02 * n20) + (m03 * n30);
    out[to + 4] = (m00 * n01) + (m01 * n11) + (m02 * n21) + (m03 * n31);
    out[to + 8] = (m00 * n02) + (m01 * n12) + (m02 * n22) + (m03 * n32);
    out[to + 12] = (m00 * n03) + (m01 * n13) + (m02 * n23) + (m03 * n33);
    out[to + 1] = (m10 * n00) + (m11 * n10) + (m12 * n20) + (m13 * n30);
    out[to + 5] = (m10 * n01) + (m11 * n11) + (m12 * n21) + (m13 * n31);
    out[to + 9] = (m10 * n02) + (m11 * n12) + (m12 * n22) + (m13 * n32);
    out[to + 13] = (m10 * n03) + (m11 * n13) + (m12 * n23) + (m13 * n33);
    out[to + 2] = (m20 * n00) + (m21 * n10) + (m22 * n20) + (m23 * n30);
    out[to + 6] = (m20 * n01) + (m21 * n11) + (m22 * n21) + (m23 * n31);
    out[to + 10] = (m20 * n02) + (m21 * n12) + (m22 * n22) + (m23 * n32);
    out[to + 14] = (m20 * n03) + (m21 * n13) + (m22 * n23) + (m23 * n33);
    out[to + 3] = (m30 * n00) + (m31 * n10) + (m32 * n20) + (m33 * n30);
    out[to + 7] = (m30 * n01) + (m31 * n11) + (m32 * n21) + (m33 * n31);
    out[to + 11] = (m30 * n02) + (m31 * n12) + (m32 * n22) + (m33 * n32);
    out[to + 15] = (m30 * n03) + (m31 * n13) + (m32 * n23) + (m33 * n33);
  }

  static final _identity = Matrix4.identity().storage;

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
