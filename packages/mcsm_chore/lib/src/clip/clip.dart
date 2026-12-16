import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:vector_math/vector_math.dart';

import '../mix/mixer.dart';
import '../model/model.dart';
import '../slice/json_scan.dart';
import 'joint_frame.dart';
import 'mirror.dart';

part 'clip_pools.dart';
part 'clip_retarget.dart';
part 'clip_tables.dart';

/// One glTF sampler: key times and flat values (3 or 4 per key), [n] key
/// times from [t0] and their values from [v0] in [data]. A clip's samplers
/// share one [data] in the order the bound joints sample them.
class _Sampler {
  _Sampler(this.data, this.t0, this.n, this.v0, this.width, this.step)
    : _sorted = _ordered(data, t0, n);

  // alloc-cold: a clip's retarget
  /// A sampler over its own copy of [times] and [values].
  factory _Sampler.lists(
    Float32List times,
    Float32List values,
    int width,
    bool step,
  ) => _Sampler(
    Float32List(times.length + values.length)
      ..setAll(0, times)
      ..setAll(times.length, values),
    0,
    times.length,
    times.length,
    width,
    step,
  );

  /// The keys' pool, moved once into native memory ([Clip.settle]).
  Float32List data;
  final int t0, n, v0;
  final int width;
  final bool step;

  // alloc-cold: a clip's retarget
  Float32List get times => Float32List.sublistView(data, t0, t0 + n);
  // alloc-cold: a clip's retarget
  Float32List get values => Float32List.sublistView(data, v0, v0 + n * width);

  /// The key times never decrease (and none is NaN): past the ends and the
  /// segment of the last call then answer [_at] without its search (perf).
  final bool _sorted;
  int _hint = 0;

  static bool _ordered(Float32List d, int t0, int n) {
    for (var k = t0; k < t0 + n; k++) {
      if (d[k].isNaN || (k > t0 && !(d[k - 1] <= d[k]))) return false;
    }
    return true;
  }

  /// Index of the last key with time ≤ [t] (−1 before the first), from
  /// the search hint [h] (any index gives the same answer).
  @pragma('vm:prefer-inline')
  int _at(double t, int h) {
    final n = this.n, d = data, t0 = this.t0;
    if (_sorted && n > 0) {
      // The hinted segment first: its two keys share a cache line, where
      // the ends are apart from them and from each other.
      if (h >= 0 && h < n - 1 && d[t0 + h] <= t) {
        if (t < d[t0 + h + 1]) return h;
        // The next segment, where a clip playing on moves to.
        if (h < n - 2 && t < d[t0 + h + 2]) return h + 1;
      }
      if (t >= d[t0 + n - 1]) return n - 1;
      if (t < d[t0]) return -1;
    }
    var lo = 0, hi = n - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (d[t0 + mid] <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }

  // The span at the last [_span] call: key a's and key b's value offsets and
  // the fraction. Ends hold; STEP holds the earlier key. (Offsets rather
  // than key lists: sampling allocates nothing but its result, perf.)
  int _a = 0, _b = 0;
  double _f = 0;

  /// [_at] with the hint of one player of the clip at [k] of [hints] (a
  /// chore resource's, a hint per track), kept up. Without [hints] the
  /// sampler's own hint serves every player.
  @pragma('vm:prefer-inline')
  int _key(double t, Int32List? hints, int k) {
    if (hints == null) {
      final i = _at(t, _hint);
      if (i >= 0) _hint = i;
      return i;
    }
    final i = _at(t, hints[k]);
    if (i >= 0) hints[k] = i;
    return i;
  }

  /// The span at [t] into [_a], [_b] and [_f].
  @pragma('vm:prefer-inline')
  void _span(double t, [Int32List? hints, int k = 0]) {
    final i = _key(t, hints, k);
    final v0 = this.v0;
    if (i < 0) {
      _a = _b = v0;
      _f = 0;
    } else if (i >= n - 1 || step) {
      _a = _b = v0 + i * width;
      _f = 0;
    } else {
      final d = data, k = t0 + i;
      _a = v0 + i * width;
      _b = v0 + (i + 1) * width;
      _f = (t - d[k]) / (d[k + 1] - d[k]);
    }
  }

  Vector3 vec3(double t) => vec3Into(Vector3.zero(), t);

  /// [vec3] into [out].
  Vector3 vec3Into(Vector3 out, double t) {
    _span(t);
    final a = _a, b = _b, f = _f, v = data;
    return out..setValues(
      v[a] + (v[b] - v[a]) * f,
      v[a + 1] + (v[b + 1] - v[a + 1]) * f,
      v[a + 2] + (v[b + 2] - v[a + 2]) * f,
    );
  }

  /// nlerp with a hemisphere check: what the engine does between keys (see
  /// formats/telltale/visual/animation.md, "Combine and playback").
  Quaternion quat(double t) => quatInto(Quaternion(0, 0, 0, 0), t);

  /// [quat] into [out].
  Quaternion quatInto(Quaternion out, double t) {
    _span(t);
    final a = _a, b = _b, f = _f, v = data;
    final a0 = v[a], a1 = v[a + 1], a2 = v[a + 2], a3 = v[a + 3];
    final b0 = v[b], b1 = v[b + 1], b2 = v[b + 2], b3 = v[b + 3];
    final dot = a0 * b0 + a1 * b1 + a2 * b2 + a3 * b3;
    final g = dot < 0 ? -f : f;
    return out
      ..setValues(
        a0 * (1 - f) + b0 * g,
        a1 * (1 - f) + b1 * g,
        a2 * (1 - f) + b2 * g,
        a3 * (1 - f) + b3 * g,
      )
      ..normalize();
  }

  /// The value of a track with one key, which every time samples alike,
  /// made by the first sample at its key.
  Float32List? _one;

  Float32List _oneValue() {
    // alloc: once per one-key track
    final c = Float32List(width);
    if (width == 4) {
      _quatAt(c, 0, data[t0], null, 0);
    } else {
      _vec3At(c, 0, data[t0], null, 0);
    }
    return _one = c;
  }

  /// [vec3Into] into [out][o..o+2] (a [JointFrame] slot's translation).
  void vec3At(Float32List out, int o, double t, [Int32List? hints, int k = 0]) {
    if (n == 1) {
      final c = _one ?? _oneValue();
      out[o + 2] = c[2];
      out[o + 1] = c[1];
      out[o] = c[0];
      return;
    }
    _vec3At(out, o, t, hints, k);
  }

  void _vec3At(Float32List out, int o, double t, Int32List? hints, int k) {
    final i = _key(t, hints, k), v = data;
    // [_span]'s span in locals.
    final int a, b;
    final double f;
    if (i < 0) {
      a = b = v0;
      f = 0.0;
    } else if (i >= n - 1 || step) {
      a = b = v0 + i * width;
      f = 0.0;
    } else {
      a = v0 + i * width;
      b = a + width;
      f = (t - v[t0 + i]) / (v[t0 + i + 1] - v[t0 + i]);
    }
    // Vector3.setValues stores z, y, x.
    out[o + 2] = v[a + 2] + (v[b + 2] - v[a + 2]) * f;
    out[o + 1] = v[a + 1] + (v[b + 1] - v[a + 1]) * f;
    out[o] = v[a] + (v[b] - v[a]) * f;
  }

  /// [quatInto] into [out][o..o+3] (a [JointFrame] slot's rotation): the
  /// same values stored, then Quaternion.normalize on them.
  void quatAt(Float32List out, int o, double t, [Int32List? hints, int k = 0]) {
    if (n == 1) {
      final c = _one ?? _oneValue();
      out[o] = c[0];
      out[o + 1] = c[1];
      out[o + 2] = c[2];
      out[o + 3] = c[3];
      return;
    }
    _quatAt(out, o, t, hints, k);
  }

  void _quatAt(Float32List out, int o, double t, Int32List? hints, int k) {
    final i = _key(t, hints, k), v = data;
    // [_span]'s span in locals.
    final int a, b;
    final double f;
    if (i < 0) {
      a = b = v0;
      f = 0.0;
    } else if (i >= n - 1 || step) {
      a = b = v0 + i * width;
      f = 0.0;
    } else {
      a = v0 + i * width;
      b = a + width;
      f = (t - v[t0 + i]) / (v[t0 + i + 1] - v[t0 + i]);
    }
    final a0 = v[a], a1 = v[a + 1], a2 = v[a + 2], a3 = v[a + 3];
    final b0 = v[b], b1 = v[b + 1], b2 = v[b + 2], b3 = v[b + 3];
    final dot = a0 * b0 + a1 * b1 + a2 * b2 + a3 * b3;
    final g = dot < 0 ? -f : f;
    out[o] = a0 * (1 - f) + b0 * g;
    out[o + 1] = a1 * (1 - f) + b1 * g;
    out[o + 2] = a2 * (1 - f) + b2 * g;
    out[o + 3] = a3 * (1 - f) + b3 * g;
    final x = out[o], y = out[o + 1], z = out[o + 2], w = out[o + 3];
    final l = math.sqrt((x * x) + (y * y) + (z * z) + (w * w));
    if (l == 0.0) return;
    final d = 1.0 / l;
    out[o] = out[o] * d;
    out[o + 1] = out[o + 1] * d;
    out[o + 2] = out[o + 2] * d;
    out[o + 3] = out[o + 3] * d;
  }
}

/// A joint's animated translation and rotation in one layer.
class JointTrack {
  JointTrack._(this._translation, this._rotation);
  final _Sampler? _translation, _rotation;
}

/// One animated joint of a clip layer bound to a skeleton: its track, its
/// node in the clip and its joint in the skeleton, resolved once per clip
/// and skeleton ([Clip.bind]; perf: no name lookups per frame).
class ClipJoint {
  ClipJoint._(this.name, this.track, this.node, this.joint, this.mirrors)
    : _rotation = track._rotation,
      _translation = track._translation;

  /// The joint's name (the layer's key).
  final String name;
  final JointTrack track;

  /// [track]'s samplers, read without the track.
  final _Sampler? _rotation, _translation;

  /// The clip node (its rest value) and the skeleton joint.
  final int node, joint;

  /// [Clip.mirrors] for this joint and layer.
  final bool mirrors;
}

/// A converted clip: `<clip>.glb` plus its `<clip>.json` sidecar. Joints are
/// named by their skeleton hash; `#root` layers aren't loaded (the pose layer
/// drives joint 0; see formats/telltale/visual/animation.md, "Joint 0 comes
/// from the pose layer").
class Clip {
  Clip._(
    this.name,
    this.length,
    _ClipTables tables,
    this.pose,
    this.additive,
    this.properties,
    this.movers, {
    this.nonHomogeneous = const {},
    this.boneValues = const {},
    this.additiveBoneValues = const {},
    this.unboundBones = const {},
  }) : _tables = tables.shared();

  final String name;
  final double length;

  /// The skeleton tables, shared with the clips of this isolate that have
  /// equal ones.
  _ClipTables _tables;

  /// Joint names in node order (the skeleton's order).
  List<String> get joints => _tables.joints;
  List<JointValue> get _rest => _tables.rest;

  /// The nodes' rest values, in [joints]' order.
  List<JointValue> get rest => _tables.rest;
  Map<String, int> get _index => _tables.index;

  // alloc-cold: once per clip that a worker parsed.
  /// Shares the skeleton tables with this isolate's clips that have equal
  /// ones and moves the key pools into native memory, for a clip that
  /// another isolate parsed. The values stay the same.
  void settle() {
    _tables = _tables.shared();
    _movePools(pose);
    _movePools(additive);
  }

  /// The pose layer (local space) and the additive layer (stored space).
  final Map<String, JointTrack> pose, additive;

  /// Property values from the sidecar, by name (16-hex when unresolved), e.g.
  /// `adabdb16901a7989` (the mouth-shape String track).
  final Map<String, Control> properties;

  /// [properties]' values in order, for the per-frame walks (perf).
  late final List<Control> propertyList = properties.values.toList(
    growable: false,
  );

  /// Kind-4 (mover) values from the sidecar: `absoluteNode` and the like,
  /// routed to the agent's Mover.
  final List<Control> movers;
  List<double> get boneScale => _tables.boneScale;
  List<Quaternion> get boneRotationAdjust => _tables.boneRotationAdjust;

  /// Per joint, `mAnimTranslationScale` (A: a non-homogeneous bone's T scale).
  List<Vector3> get boneAnimScale => _tables.boneAnimScale;

  /// Pose-layer joints the converter composed with A, not S and R (a value
  /// without flag 0x200): `nonHomogeneous` in the layer's extras.
  final Set<String> nonHomogeneous;

  /// Joints a kind-3 single-bone `KeyframedValue<Transform>` drives in the
  /// pose / additive layer (`boneValues` in the layer's extras): its
  /// evaluation never reads the mirror bit. Empty in clips
  /// converted before the converter named them.
  final Set<String> boneValues, additiveBoneValues;

  /// Bones the animation moves that the clip's skeleton lacks
  /// (`unboundBones` in the document's extras): what a [retargetClip] copy
  /// can't move.
  final Set<String> unboundBones;

  int? jointIndex(String joint) => _index[joint];

  /// The ops that carry this clip's stored-space additive deltas onto a local
  /// pose at joint [j].
  /// Made once per joint (immutable; perf: one per mirrored sample).
  JointOps jointOps(int j) => _tables.jointOps[j] ??= JointOps(
    scale: j < boneScale.length ? boneScale[j] : 1,
    adjust: j < boneRotationAdjust.length ? boneRotationAdjust[j] : null,
  );

  /// Whether a mirrored resource mirrors [joint]'s value in the pose (or
  /// [additive]) layer: skeletal (SPV/CSPK) values do, kind-3 ones don't.
  bool mirrors(String joint, {bool additive = false}) =>
      !(additive ? additiveBoneValues : boneValues).contains(joint);

  /// [joint]'s value at [t] played by a mirrored resource, as the value of
  /// joint [to] (its skeleton entry's mMirrorBoneIndex): the stored value
  /// (the bone rule undone with [joint]'s S, R or A), reflected
  /// ([mirrorStored]), then [to]'s bone rule (see
  /// formats/telltale/visual/animation.md, "Mirroring"). Additive layers are
  /// stored space already.
  /// Null when the layer doesn't animate [joint] or [to] is not a joint.
  JointValue? sampleMirrored(
    String joint,
    String to,
    double t, {
    bool additive = false,
  }) {
    final v = sample(joint, t, additive: additive);
    if (v == null) return null;
    if (additive) {
      // The reflection of mirrorStored into an arena value.
      final q = v.rotation, vt = v.translation, out = freshJoint();
      out.rotation.setValues(q.x, -q.y, -q.z, q.w);
      out.translation.setValues(-vt.x, vt.y, vt.z);
      return out;
    }
    final i = _index[joint]!, k = _index[to];
    if (k == null) return null;
    // localToStored, mirrorStored, then storedToLocal, with the same
    // vector_math steps over scratch vectors, the result an arena value
    // (perf: six values and their vectors per mirrored joint a frame; the
    // one caller loads it into its frame at once).
    final vt = v.translation, st = _storedT;
    final ai = _animScaleOf(joint, i);
    if (ai != null) {
      st.setValues(_div(vt.x, ai.x), _div(vt.y, ai.y), _div(vt.z, ai.z));
    } else {
      final opsI = jointOps(i), r = opsI.adjust;
      if (r == null) {
        st.setFrom(vt);
      } else {
        JointOps.rotateInto(
          st,
          _conj
            ..setFrom(r)
            ..conjugate(),
          vt,
        );
      }
      st.scale(1 / opsI.scale);
    }
    // The reflection: T.x, Q.y and Q.z negated (mirrorStored).
    final q = v.rotation;
    final out = freshJoint();
    out.rotation.setValues(q.x, -q.y, -q.z, q.w);
    final mt = _mirroredT..setValues(-st.x, st.y, st.z);
    final ak = _animScaleOf(to, k);
    if (ak != null) {
      out.translation.setValues(mt.x * ak.x, mt.y * ak.y, mt.z * ak.z);
    } else {
      final opsK = jointOps(k);
      final scaled = mt..scale(opsK.scale);
      if (opsK.adjust case final adjust?) {
        JointOps.rotateInto(out.translation, adjust, scaled);
      } else {
        out.translation.setFrom(scaled);
      }
    }
    return out;
  }

  static double _div(double x, double s) => s == 0 ? 0 : x / s;
  static final _storedT = Vector3.zero(), _mirroredT = Vector3.zero();
  static final _conj = Quaternion(0, 0, 0, 0);

  // A method, where a closure capturing the sample's locals was made per
  // mirrored sample (perf).
  Vector3? _animScaleOf(String name, int j) => nonHomogeneous.contains(name)
      ? (j < boneAnimScale.length ? boneAnimScale[j] : Vector3(1, 1, 1))
      : null;

  /// [joint]'s value at [t] in the pose (or [additive]) layer; null when the
  /// layer doesn't animate it. A missing path falls back to the rest node.
  JointValue? sample(String joint, double t, {bool additive = false}) {
    final track = (additive ? this.additive : pose)[joint];
    if (track == null) return null;
    return _sample(track, _index[joint]!, t, additive);
  }

  /// [sample] for a bound joint ([bind]): the same value, no lookups.
  JointValue sampleJoint(ClipJoint j, double t, {bool additive = false}) =>
      _sample(j.track, j.node, t, additive);

  /// [sampleJoint] into a new slot of [f] (perf: the chore engine's joint
  /// values are struct-of-arrays); the same float32 bits.
  /// [hints] holds the search hints of one player of the clip, the
  /// rotation's at [k] and the translation's at k + 1.
  int sampleJointSlot(
    ClipJoint j,
    double t,
    bool additive,
    JointFrame f, [
    Int32List? hints,
    int k = 0,
  ]) {
    final s = f.slot();
    final v = f.v, o = s * 8;
    if (j._rotation case final r?) {
      r.quatAt(v, o, t, hints, k);
    } else if (additive) {
      v[o] = 0;
      v[o + 1] = 0;
      v[o + 2] = 0;
      v[o + 3] = 1;
    } else {
      final q = _rest[j.node].rotation.storage;
      v[o] = q[0];
      v[o + 1] = q[1];
      v[o + 2] = q[2];
      v[o + 3] = q[3];
    }
    if (j._translation case final tr?) {
      tr.vec3At(v, o + 4, t, hints, k + 1);
    } else if (additive) {
      v[o + 4] = 0;
      v[o + 5] = 0;
      v[o + 6] = 0;
    } else {
      final p = _rest[j.node].translation.storage;
      v[o + 4] = p[0];
      v[o + 5] = p[1];
      v[o + 6] = p[2];
    }
    return s;
  }

  JointValue _sample(JointTrack track, int i, double t, bool additive) {
    // Into the chore engine's arena while one is active (perf).
    final out = freshJoint();
    if (track._rotation case final r?) {
      r.quatInto(out.rotation, t);
    } else if (additive) {
      out.rotation.setValues(0, 0, 0, 1);
    } else {
      out.rotation.setFrom(_rest[i].rotation);
    }
    if (track._translation case final tr?) {
      tr.vec3Into(out.translation, t);
    } else if (additive) {
      out.translation.setZero();
    } else {
      out.translation.setFrom(_rest[i].translation);
    }
    return out;
  }

  final _bound = <Object, (List<ClipJoint>, List<ClipJoint>)>{};

  /// The pose and additive layers' joints that [indexOf] finds, in layer
  /// order, each with its joint index: what iterating [pose] / [additive]
  /// and looking each name up gives, computed once per [skeleton] (the
  /// owner of [indexOf], the cache key by identity).
  (List<ClipJoint>, List<ClipJoint>) bind(
    Object skeleton,
    int? Function(String joint) indexOf,
  ) => _bound[skeleton] ??= (
    _bindLayer(pose, false, indexOf),
    _bindLayer(additive, true, indexOf),
  );

  List<ClipJoint> _bindLayer(
    Map<String, JointTrack> layer,
    bool additive,
    int? Function(String joint) indexOf,
  ) => [
    for (final MapEntry(key: name, value: track) in layer.entries)
      if (indexOf(name) case final j?)
        ClipJoint._(
          name,
          track,
          _index[name]!,
          j,
          mirrors(name, additive: additive),
        ),
  ];

  /// Loads the clip [f] (a `.glb`) and the `.json` sidecar beside it, if
  /// any. A missing or malformed clip is a [FormatException] with the file.
  /// [native] keeps the key pools in native memory, which this isolate
  /// frees with them. A clip for another isolate keeps them in the heap.
  static Clip load(GameFile f, {bool native = false}) {
    final base = f.baseName;
    final stem = base.substring(0, base.length - 4);
    // The file is read into native memory and freed after the parse, which
    // copies what the clip keeps.
    final glb = f.readOwned();
    try {
      final side = f.sibling('$stem.json');
      return Clip.parse(
        glb.bytes,
        name: stem,
        native: native,
        sidecar: side == null ? null : _json(side),
      );
    } on Object catch (e) {
      throw FormatException('$f: bad clip ($e)');
    } finally {
      glb.free();
    }
  }

  /// The JSON object of the file [f], read and freed.
  static Map<String, Object?> _json(GameFile f) {
    final b = f.readOwned();
    try {
      return jsonFromBytes(b.bytes) as Map<String, Object?>;
    } finally {
      b.free();
    }
  }

  /// A prop clip (a skeleton-less agent's, `animations/_props/<clip>.json`):
  /// its sidecar's properties and movers, no joints (see
  /// formats/telltale/chore.md, "Animations owned by props").
  factory Clip.sidecarOnly(String name, Map<String, Object?> sidecar) {
    final (properties, movers) = _sidecarValues(sidecar);
    return Clip._(
      name,
      (sidecar['length'] as num?)?.toDouble() ?? 0,
      _ClipTables.empty,
      const {},
      const {},
      properties,
      movers,
    );
  }

  static (Map<String, Control>, List<Control>) _sidecarValues(
    Map<String, Object?>? sidecar,
  ) {
    final properties = <String, Control>{};
    final movers = <Control>[];
    for (final v in (sidecar?['values'] as List? ?? const []).cast<Map>()) {
      switch (v['kind']) {
        case 'property':
          final c = Control.fromKeyframed((v['value'] as Map).cast());
          properties[v['name'] as String? ?? c.name] = c;
        case 'mover':
          movers.add(Control.fromKeyframed((v['value'] as Map).cast()));
      }
    }
    return (properties, movers);
  }

  // alloc-cold: a clip's load
  /// Puts the tracks of clip layer [a], a glTF animation, into [into] by
  /// joint name. The layer's samplers share one pool, each joint's rotation
  /// and then its translation in the order of the layer's joints, which is
  /// the order of a clip's bound joints. [floats] gives an accessor's first
  /// float in [buffer] and its float count.
  static void _layerTracks(
    Map a,
    (int, int) Function(int accessor) floats,
    ByteBuffer buffer,
    List<String> joints,
    Map<String, JointTrack> into,
    String name,
    bool native,
  ) {
    final samplers = (a['samplers'] as List).cast<Map>();
    // Each joint's input and output floats and its STEP flag, by node.
    final t = <int, ((int, int), (int, int), bool)>{};
    final r = <int, ((int, int), (int, int), bool)>{};
    for (final c in (a['channels'] as List).cast<Map>()) {
      final target = c['target'] as Map;
      final s = samplers[c['sampler'] as int];
      final interp = s['interpolation'] as String? ?? 'LINEAR';
      if (interp != 'LINEAR' && interp != 'STEP') {
        throw FormatException('$interp sampler', name);
      }
      final spec = (
        floats(s['input'] as int),
        floats(s['output'] as int),
        interp == 'STEP',
      );
      switch (target['path']) {
        case 'translation':
          t[target['node'] as int] = spec;
        case 'rotation':
          r[target['node'] as int] = spec;
      }
    }
    final nodes = {...t.keys, ...r.keys};
    var size = 0;
    for (final n in nodes) {
      for (final spec in [r[n], t[n]]) {
        if (spec != null) size += spec.$1.$2 + spec.$2.$2;
      }
    }
    final pool = native ? _nativeFloats(size) : Float32List(size);
    var at = 0;
    int copy((int, int) range) {
      final (from, count) = range;
      pool.setAll(at, buffer.asFloat32List(from, count));
      at += count;
      return count;
    }

    _Sampler? place(((int, int), (int, int), bool)? spec, int width) {
      if (spec == null) return null;
      final t0 = at, n = copy(spec.$1), v0 = at;
      copy(spec.$2);
      return _Sampler(pool, t0, n, v0, width, spec.$3);
    }

    for (final n in nodes) {
      final rot = place(r[n], 4);
      into[joints[n]] = JointTrack._(place(t[n], 3), rot);
    }
  }

  factory Clip.parse(
    Uint8List glb, {
    required String name,
    Map<String, Object?>? sidecar,
    bool native = false,
  }) {
    final d = ByteData.sublistView(glb);
    if (glb.length < 20 || d.getUint32(0, Endian.little) != 0x46546C67) {
      throw FormatException('not a GLB', name);
    }
    final jsonLen = d.getUint32(12, Endian.little);
    // The document walked in place: a clip's JSON is its skeleton's nodes
    // and bone tables (the same in every clip of the skeleton, 99 % of the
    // file) around a few accessors and channels, so the nodes and tables
    // are read straight from the bytes and only the small members are
    // decoded (perf: the whole object graph per clip, some twenty times the
    // file; the preload pool loads hundreds of clips ahead of a dialog).
    final scan = JsonScan(Uint8List.sublistView(glb, 20, 20 + jsonLen));
    var nodesAt = -1, extrasAt = -1;
    Object? viewsJson, accessorsJson, animationsJson;
    scan.members(0, (key, start, end) {
      switch (key) {
        case 'nodes':
          nodesAt = start;
        case 'extras':
          extrasAt = start;
        case 'bufferViews':
          viewsJson = scan.decode(start, end);
        case 'accessors':
          accessorsJson = scan.decode(start, end);
        case 'animations':
          animationsJson = scan.decode(start, end);
      }
    });
    final binAt = 20 + jsonLen;
    final bin = binAt + 8 <= glb.length
        ? Uint8List.sublistView(
            glb,
            binAt + 8,
            binAt + 8 + d.getUint32(binAt, Endian.little),
          )
        : Uint8List(0);
    final views = (viewsJson as List? ?? const []).cast<Map>();
    final accessors = (accessorsJson as List? ?? const []).cast<Map>();
    // Accessor [a]'s first float in the binary and its float count.
    (int, int) floats(int a) {
      final acc = accessors[a];
      if (acc['componentType'] != 5126) {
        throw FormatException('accessor $a is not FLOAT', name);
      }
      final view = views[acc['bufferView'] as int];
      if (view['byteStride'] != null) {
        throw FormatException('strided accessor $a', name);
      }
      final width = const {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[acc['type']];
      if (width == null) throw FormatException('accessor $a type', name);
      final off =
          (view['byteOffset'] as int? ?? 0) + (acc['byteOffset'] as int? ?? 0);
      return (bin.offsetInBytes + off, (acc['count'] as int) * width);
    }

    final joints = <String>[];
    final rest = <JointValue>[];
    if (nodesAt >= 0) _readNodes(scan, nodesAt, joints, rest);
    final pose = <String, JointTrack>{}, additive = <String, JointTrack>{};
    final nonHomogeneous = <String>{};
    final boneValues = <String>{}, additiveBoneValues = <String>{};
    for (final a in (animationsJson as List? ?? const []).cast<Map>()) {
      final ex = (a['extras'] as Map?) ?? const {};
      if (ex['layer'] != 'pose') continue;
      final into = ex['additive'] == true ? additive : pose;
      if (ex['additive'] != true) {
        nonHomogeneous.addAll(
          (ex['nonHomogeneous'] as List? ?? const []).cast(),
        );
      }
      (ex['additive'] == true ? additiveBoneValues : boneValues).addAll(
        (ex['boneValues'] as List? ?? const []).cast(),
      );
      _layerTracks(a, floats, bin.buffer, joints, into, name, native);
    }
    final ex = _ClipExtras();
    if (extrasAt >= 0) ex.read(scan, extrasAt);
    final (properties, movers) = _sidecarValues(sidecar);
    return Clip._(
      name,
      ex.length ?? (sidecar?['length'] as num?)?.toDouble() ?? 0,
      _ClipTables(
        joints,
        rest,
        ex.boneScale,
        ex.boneRotationAdjust,
        ex.boneAnimScale,
      ),
      pose,
      additive,
      properties,
      movers,
      nonHomogeneous: nonHomogeneous,
      boneValues: boneValues,
      additiveBoneValues: additiveBoneValues,
      unboundBones: ex.unboundBones,
    );
  }

  /// The document's nodes at [at]: each one's name into [joints] and its
  /// rest rotation and translation (the identity and the origin when it has
  /// none) into [rest].
  static void _readNodes(
    JsonScan scan,
    int at,
    List<String> joints,
    List<JointValue> rest,
  ) {
    final v = Float64List(7);
    String? nodeName;
    void member(int ks, int ke, int start, int end) {
      if (scan.keyIs(ks, ke, 'name')) {
        nodeName = scan.string(start, end);
      } else if (scan.keyIs(ks, ke, 'rotation')) {
        if (!scan.isNull(start)) scan.numbers(start, v, 0, 4);
      } else if (scan.keyIs(ks, ke, 'translation')) {
        if (!scan.isNull(start)) scan.numbers(start, v, 4, 3);
      }
    }

    scan.elements(at, (start, end) {
      nodeName = null;
      v
        ..fillRange(0, 7, 0)
        ..[3] = 1;
      scan.membersRaw(start, member);
      final n = nodeName;
      if (n == null) throw const FormatException('a node without a name');
      joints.add(n);
      rest.add(
        JointValue(
          Quaternion(v[0], v[1], v[2], v[3]),
          Vector3(v[4], v[5], v[6]),
        ),
      );
    });
  }
}

/// A clip document's `extras`, read from its bytes: the length and the
/// per-bone tables.
final class _ClipExtras {
  double? length;
  List<double> boneScale = const [];
  List<Quaternion> boneRotationAdjust = const [];
  List<Vector3> boneAnimScale = const [];
  Set<String> unboundBones = const {};

  void read(JsonScan scan, int at) {
    final v = Float64List(4);
    scan.membersRaw(at, (ks, ke, start, end) {
      if (scan.keyIs(ks, ke, 'length')) {
        if (!scan.isNull(start)) length = scan.number(start, end);
      } else if (scan.keyIs(ks, ke, 'boneScale')) {
        if (scan.isNull(start)) return;
        final out = boneScale = <double>[];
        scan.elements(start, (s, e) => out.add(scan.number(s, e)));
      } else if (scan.keyIs(ks, ke, 'boneRotationAdjust')) {
        if (scan.isNull(start)) return;
        final out = boneRotationAdjust = <Quaternion>[];
        scan.elements(start, (s, e) {
          if (scan.isNull(s)) {
            out.add(Quaternion(0, 0, 0, 1));
          } else {
            scan.numbers(s, v, 0, 4);
            out.add(Quaternion(v[0], v[1], v[2], v[3]));
          }
        });
      } else if (scan.keyIs(ks, ke, 'unboundBones')) {
        if (scan.isNull(start)) return;
        // alloc: a clip's load, once per clip
        final out = unboundBones = <String>{};
        // alloc: a clip's load, once per clip
        scan.elements(start, (s, e) => out.add(scan.string(s, e)));
      } else if (scan.keyIs(ks, ke, 'boneAnimScale')) {
        if (scan.isNull(start)) return;
        final out = boneAnimScale = <Vector3>[];
        scan.elements(start, (s, e) {
          if (scan.isNull(s)) {
            out.add(Vector3(1, 1, 1));
          } else {
            scan.numbers(s, v, 0, 3);
            out.add(Vector3(v[0], v[1], v[2]));
          }
        });
      }
    });
  }
}
