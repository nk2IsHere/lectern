part of 'world.dart';

/// One agent's skeleton under a pose, posing joints in its root space
/// (AgentWorld.jointLocal).
final class JointPoser {
  JointPoser._(this._sk, this._pose);
  SkeletonData _sk;
  Map<String, JointValue> _pose;

  /// Joint [joint] (a name or its Symbol) in the agent's root space; null
  /// without such a joint.
  Matrix4? local(String joint, {Matrix4? into}) {
    final i = indexOf(joint);
    return i == null ? null : localAt(i, into: into);
  }

  /// The skeleton the joints' indices ([indexOf]) are of.
  Object get skeleton => _sk;

  /// The pose it reads.
  Map<String, JointValue> get pose => _pose;

  /// How many joints the skeleton has.
  int get jointCount => _sk.joints.length;

  /// Joint [joint]'s (a name or its Symbol) index in the skeleton; null
  /// without such a joint.
  int? indexOf(String joint) => indexIn(_sk, joint);

  /// Joint [joint]'s index in [sk], by its name or its Symbol, or null
  /// without such a joint.
  static int? indexIn(SkeletonData sk, String joint) {
    // Per skeleton and name (the look-at input asks every frame; perf).
    final byName = _jointIndex[sk] ??= {};
    return byName.containsKey(joint)
        ? byName[joint]
        : (byName[joint] = _find(sk, joint));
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
  Matrix4 localAt(int i, {Matrix4? into}) {
    final sk = _sk;
    // The chain from the root joint, per skeleton and joint (perf).
    final chains = _chains[sk] ??= List.filled(sk.joints.length, null);
    final chain = chains[i] ??= _chain(sk, i);
    final p = _pose;
    final reader = p is PoseReader ? p as PoseReader : null;
    final slots = reader == null ? null : _slotsOf(sk, reader);
    // `m = m * compose(...)` per joint, in place with one scratch matrix
    // (the same floats).
    final m = into == null ? Matrix4.identity() : (into..setIdentity());
    final t = _scratch;
    for (var c = 0; c < chain.length; c++) {
      _localInto(chain[c], t, slots, reader);
      m.multiply(t);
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
      final v = _pose[j.name] ?? j.rest;
      t.setFromTranslationRotationScale(v.translation, v.rotation, _one);
    }
  }

  /// Each skeleton joint's slot in [reader]'s pose (-1 without one), made
  /// once per skeleton and pose layout; null for a reader without a layout.
  Int32List? _slotsOf(SkeletonData sk, PoseReader reader) {
    final layout = reader.layout;
    if (layout == null) return null;
    if (identical(layout, _slotLayout) && identical(sk, _slotSkeleton)) {
      return _slots;
    }
    final kept = _slotsByLayout[layout];
    final slots = kept != null && identical(kept.$1, sk)
        ? kept.$2
        : _newSlots(sk, reader, layout);
    _slotLayout = layout;
    _slotSkeleton = sk;
    return _slots = slots;
  }

  // alloc-cold: a skeleton's first pose of a layout
  static Int32List _newSlots(
    SkeletonData sk,
    PoseReader reader,
    Object layout,
  ) {
    final slots = Int32List(sk.joints.length);
    for (var k = 0; k < slots.length; k++) {
      slots[k] = reader.slotOf(sk.joints[k].name) ?? -1;
    }
    _slotsByLayout[layout] = (sk, slots);
    return slots;
  }

  Object? _slotLayout;
  SkeletonData? _slotSkeleton;
  Int32List? _slots;

  /// The slots of the last skeleton that read each pose layout, shared by
  /// the posers that a caller's pose makes each frame.
  static final _slotsByLayout = Expando<(SkeletonData, Int32List)>(
    'joint slots',
  );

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
