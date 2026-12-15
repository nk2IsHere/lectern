// The tables that every clip of one skeleton has alike.
part of 'clip.dart';

/// A clip's skeleton tables: its nodes' names and rest values in node order
/// and the bones' S, R and A. Every clip of a skeleton holds the same ones,
/// and clips whose tables are equal share one instance within an isolate.
/// The tables are not changed after they are made.
final class _ClipTables {
  // alloc-cold: a clip's load.
  _ClipTables(
    this.joints,
    this.rest,
    this.boneScale,
    this.boneRotationAdjust,
    this.boneAnimScale,
  ) : index = {for (final (i, j) in joints.indexed) j: i};

  static final empty = _ClipTables(
    const [],
    const [],
    const [],
    const [],
    const [],
  ).._shared = true;

  final List<String> joints;
  final List<JointValue> rest;
  final Map<String, int> index;
  final List<double> boneScale;
  final List<Quaternion> boneRotationAdjust;
  final List<Vector3> boneAnimScale;

  /// [Clip.jointOps] by joint, made once per joint.
  final jointOps = <int, JointOps>{};

  /// Whether this instance is the one that [shared] answers.
  bool _shared = false;

  // alloc-cold: once per clip's load.
  /// The instance of this isolate whose tables equal these, this one when
  /// no other has them. The values of the two are the same bit for bit.
  _ClipTables shared() {
    if (_shared) return this;
    final h = _hash();
    final bucket = _byHash[h];
    if (bucket != null) {
      bucket.removeWhere((w) => w.target == null);
      for (final w in bucket) {
        final t = w.target;
        if (t != null && t._equals(this)) return t;
      }
    }
    _shared = true;
    (_byHash[h] ??= []).add(WeakReference(this));
    if (++_adds % 256 == 0) {
      _byHash.removeWhere((_, b) {
        b.removeWhere((w) => w.target == null);
        return b.isEmpty;
      });
    }
    return this;
  }

  static final _byHash = <int, List<WeakReference<_ClipTables>>>{};
  static int _adds = 0;

  static final _bits = ByteData(8);

  static int _f64(double v) => (_bits..setFloat64(0, v)).getInt64(0);

  static int _mix(int h, int v) => ((h ^ v) * 0x100000001b3) & 0xFFFFFFFFFFFF;

  int _hash() {
    var h = 0xcbf29ce484;
    h = _mix(h, joints.length);
    for (final j in joints) {
      h = _mix(h, j.hashCode);
    }
    for (final r in rest) {
      h = _floats(h, r.rotation.storage);
      h = _floats(h, r.translation.storage);
    }
    for (final s in boneScale) {
      h = _mix(h, _f64(s));
    }
    for (final q in boneRotationAdjust) {
      h = _floats(h, q.storage);
    }
    for (final a in boneAnimScale) {
      h = _floats(h, a.storage);
    }
    return h;
  }

  static int _floats(int h, Float32List f) {
    final u = Uint32List.view(f.buffer, f.offsetInBytes, f.length);
    for (var i = 0; i < u.length; i++) {
      h = _mix(h, u[i]);
    }
    return h;
  }

  static bool _sameFloats(Float32List a, Float32List b) {
    if (a.length != b.length) return false;
    final x = Uint32List.view(a.buffer, a.offsetInBytes, a.length);
    final y = Uint32List.view(b.buffer, b.offsetInBytes, b.length);
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  bool _equals(_ClipTables o) {
    if (joints.length != o.joints.length ||
        rest.length != o.rest.length ||
        boneScale.length != o.boneScale.length ||
        boneRotationAdjust.length != o.boneRotationAdjust.length ||
        boneAnimScale.length != o.boneAnimScale.length) {
      return false;
    }
    for (var i = 0; i < joints.length; i++) {
      if (joints[i] != o.joints[i]) return false;
    }
    for (var i = 0; i < rest.length; i++) {
      if (!_sameFloats(rest[i].rotation.storage, o.rest[i].rotation.storage) ||
          !_sameFloats(
            rest[i].translation.storage,
            o.rest[i].translation.storage,
          )) {
        return false;
      }
    }
    for (var i = 0; i < boneScale.length; i++) {
      if (_f64(boneScale[i]) != _f64(o.boneScale[i])) return false;
    }
    for (var i = 0; i < boneRotationAdjust.length; i++) {
      if (!_sameFloats(
        boneRotationAdjust[i].storage,
        o.boneRotationAdjust[i].storage,
      )) {
        return false;
      }
    }
    for (var i = 0; i < boneAnimScale.length; i++) {
      if (!_sameFloats(boneAnimScale[i].storage, o.boneAnimScale[i].storage)) {
        return false;
      }
    }
    return true;
  }
}
