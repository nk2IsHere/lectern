import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'mixer.dart';
import 'model.dart';

/// One glTF sampler: key times and flat values (3 or 4 per key).
class _Sampler {
  _Sampler(this.times, this.values, this.width, this.step);
  final Float32List times, values;
  final int width;
  final bool step;

  /// Index of the last key with time ≤ [t] (−1 before the first).
  int _at(double t) {
    var lo = 0, hi = times.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (times[mid] <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }

  List<double> _key(int i) => [
    for (var k = 0; k < width; k++) values[i * width + k],
  ];

  /// (key a, key b, fraction): ends hold; STEP holds the earlier key.
  (List<double>, List<double>, double) span(double t) {
    final i = _at(t);
    if (i < 0) return (_key(0), _key(0), 0);
    if (i >= times.length - 1 || step) return (_key(i), _key(i), 0);
    final f = (t - times[i]) / (times[i + 1] - times[i]);
    return (_key(i), _key(i + 1), f);
  }

  Vector3 vec3(double t) {
    final (a, b, f) = span(t);
    return Vector3(
      a[0] + (b[0] - a[0]) * f,
      a[1] + (b[1] - a[1]) * f,
      a[2] + (b[2] - a[2]) * f,
    );
  }

  /// nlerp with a hemisphere check: what the engine does between keys
  /// (0x843910 decodes and lerps/nlerps).
  Quaternion quat(double t) {
    final (a, b, f) = span(t);
    final dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];
    final g = dot < 0 ? -f : f;
    return Quaternion(
      a[0] * (1 - f) + b[0] * g,
      a[1] * (1 - f) + b[1] * g,
      a[2] * (1 - f) + b[2] * g,
      a[3] * (1 - f) + b[3] * g,
    )..normalize();
  }
}

/// A joint's animated translation and rotation in one layer.
class JointTrack {
  JointTrack._(this._translation, this._rotation);
  final _Sampler? _translation, _rotation;
}

/// A converted clip (SP2c): `<clip>.glb` plus its `<clip>.json` sidecar.
/// Joints are named by their skeleton hash; `#root` layers aren't loaded
/// (the pose layer drives joint 0, REPORT-chores §10).
class Clip {
  Clip._(
    this.name,
    this.length,
    this.joints,
    this._rest,
    this.pose,
    this.additive,
    this.properties,
    this.movers,
    this.boneScale,
    this.boneRotationAdjust,
  ) : _index = {for (final (i, j) in joints.indexed) j: i};

  final String name;
  final double length;

  /// Joint names in node order (the skeleton's order).
  final List<String> joints;
  final List<JointValue> _rest;
  final Map<String, int> _index;

  /// The pose layer (local space) and the additive layer (stored space).
  final Map<String, JointTrack> pose, additive;

  /// Property values from the sidecar, by name (16-hex when unresolved), e.g.
  /// `adabdb16901a7989` (the mouth-shape String track).
  final Map<String, Control> properties;

  /// Kind-4 (mover) values from the sidecar: `absoluteNode` and the like,
  /// routed to the agent's Mover (REPORT-transform-values.md §4).
  final List<Control> movers;
  final List<double> boneScale;
  final List<Quaternion> boneRotationAdjust;

  int? jointIndex(String joint) => _index[joint];

  /// The ops that carry this clip's stored-space additive deltas onto a local
  /// pose at joint [j].
  JointOps jointOps(int j) => JointOps(
    scale: j < boneScale.length ? boneScale[j] : 1,
    adjust: j < boneRotationAdjust.length ? boneRotationAdjust[j] : null,
  );

  /// [joint]'s value at [t] in the pose (or [additive]) layer; null when the
  /// layer doesn't animate it. A missing path falls back to the rest node.
  JointValue? sample(String joint, double t, {bool additive = false}) {
    final track = (additive ? this.additive : pose)[joint];
    if (track == null) return null;
    final i = _index[joint]!;
    return JointValue(
      track._rotation?.quat(t) ??
          (additive ? Quaternion.identity() : _rest[i].rotation.clone()),
      track._translation?.vec3(t) ??
          (additive ? Vector3.zero() : _rest[i].translation.clone()),
    );
  }

  /// Loads `<path>` (a `.glb`) and the `.json` sidecar beside it, if any.
  /// A missing or malformed clip is a [FormatException] naming the file.
  static Clip load(String path) {
    final side = File('${path.substring(0, path.length - 4)}.json');
    final base = path.split('/').last;
    try {
      return Clip.parse(
        File(path).readAsBytesSync(),
        name: base.substring(0, base.length - 4),
        sidecar: side.existsSync()
            ? jsonDecode(side.readAsStringSync()) as Map<String, Object?>
            : null,
      );
    } on Object catch (e) {
      throw FormatException('$path: bad clip ($e)');
    }
  }

  /// A prop clip (a skeleton-less agent's, `animations/_props/<clip>.json`):
  /// its sidecar's properties and movers, no joints (REPORT-attachments §7).
  factory Clip.sidecarOnly(String name, Map<String, Object?> sidecar) {
    final (properties, movers) = _sidecarValues(sidecar);
    return Clip._(
      name,
      (sidecar['length'] as num?)?.toDouble() ?? 0,
      const [],
      const [],
      const {},
      const {},
      properties,
      movers,
      const [],
      const [],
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

  factory Clip.parse(
    Uint8List glb, {
    required String name,
    Map<String, Object?>? sidecar,
  }) {
    final d = ByteData.sublistView(glb);
    if (glb.length < 20 || d.getUint32(0, Endian.little) != 0x46546C67) {
      throw FormatException('not a GLB', name);
    }
    final jsonLen = d.getUint32(12, Endian.little);
    final json =
        jsonDecode(utf8.decode(glb.sublist(20, 20 + jsonLen)))
            as Map<String, Object?>;
    final binAt = 20 + jsonLen;
    final bin = binAt + 8 <= glb.length
        ? Uint8List.sublistView(
            glb,
            binAt + 8,
            binAt + 8 + d.getUint32(binAt, Endian.little),
          )
        : Uint8List(0);
    final views = (json['bufferViews'] as List? ?? const []).cast<Map>();
    final accessors = (json['accessors'] as List? ?? const []).cast<Map>();
    Float32List floats(int a) {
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
      final n = (acc['count'] as int) * width;
      return Float32List.fromList(
        bin.buffer.asFloat32List(bin.offsetInBytes + off, n),
      );
    }

    final nodes = (json['nodes'] as List? ?? const []).cast<Map>();
    final joints = [for (final n in nodes) n['name'] as String];
    List<double> nums(Object? v, List<double> or) =>
        v == null ? or : [for (final x in v as List) (x as num).toDouble()];
    final rest = [
      for (final n in nodes)
        () {
          final r = nums(n['rotation'], const [0, 0, 0, 1]);
          final t = nums(n['translation'], const [0, 0, 0]);
          return JointValue(
            Quaternion(r[0], r[1], r[2], r[3]),
            Vector3(t[0], t[1], t[2]),
          );
        }(),
    ];
    final pose = <String, JointTrack>{}, additive = <String, JointTrack>{};
    for (final a in (json['animations'] as List? ?? const []).cast<Map>()) {
      final ex = (a['extras'] as Map?) ?? const {};
      if (ex['layer'] != 'pose') continue;
      final into = ex['additive'] == true ? additive : pose;
      final samplers = (a['samplers'] as List).cast<Map>();
      final t = <int, _Sampler>{}, r = <int, _Sampler>{};
      for (final c in (a['channels'] as List).cast<Map>()) {
        final target = c['target'] as Map;
        final s = samplers[c['sampler'] as int];
        final interp = s['interpolation'] as String? ?? 'LINEAR';
        if (interp != 'LINEAR' && interp != 'STEP') {
          throw FormatException('$interp sampler', name);
        }
        final rot = target['path'] == 'rotation';
        final sampler = _Sampler(
          floats(s['input'] as int),
          floats(s['output'] as int),
          rot ? 4 : 3,
          interp == 'STEP',
        );
        switch (target['path']) {
          case 'translation':
            t[target['node'] as int] = sampler;
          case 'rotation':
            r[target['node'] as int] = sampler;
        }
      }
      for (final n in {...t.keys, ...r.keys}) {
        into[joints[n]] = JointTrack._(t[n], r[n]);
      }
    }
    final ex = (json['extras'] as Map?) ?? const {};
    final (properties, movers) = _sidecarValues(sidecar);
    return Clip._(
      name,
      (ex['length'] as num?)?.toDouble() ??
          (sidecar?['length'] as num?)?.toDouble() ??
          0,
      joints,
      rest,
      pose,
      additive,
      properties,
      movers,
      [
        for (final x in ex['boneScale'] as List? ?? const [])
          (x as num).toDouble(),
      ],
      [
        for (final q in ex['boneRotationAdjust'] as List? ?? const [])
          () {
            final v = nums(q, const [0, 0, 0, 1]);
            return Quaternion(v[0], v[1], v[2], v[3]);
          }(),
      ],
    );
  }
}
