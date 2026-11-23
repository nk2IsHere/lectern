import 'dart:math';
import 'dart:typed_data';

import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:telltale/telltale.dart';

import '../skeleton_nodes.dart';
import 'bone_adjust.dart';

part 'cspk2_tracks.dart';

class ConvertedAnimation {
  ConvertedAnimation(this.glb, this.sidecar);
  final Uint8List glb;

  /// Values the clip doesn't carry (mover, property, …) as typed JSON.
  final Map<String, Object?> sidecar;
}

/// One joint's keys in one layer: local (or, for additive layers, stored) T and Q.
class _Track {
  _Track(this.interpolation);
  final String interpolation;
  final times = <double>[], t = <double>[], q = <double>[];

  /// Translation times when the channels have their own (S2's compressed
  /// keys); [times] then belong to the rotations alone.
  List<double>? tTimes;
}

/// A glTF animation: the pose or root mixer, absolute or additive.
class _Layer {
  _Layer(this.name, this.layer, this.additive);
  final String name, layer;
  final bool additive;
  final tracks = <int, _Track>{};
  final nonHomogeneous = <String>{}, conflicts = <String>{};

  /// Joints driven by a kind-3 single-bone `KeyframedValue<Transform>`: its
  /// evaluation never reads the controller's mirror bit, unlike SPV and CSPK,
  /// so a mirrored resource leaves them be (see formats/telltale/visual/
  /// animation.md "Mirroring").
  final boneValues = <String>{};
}

/// S1 Animation → glTF clip animating [skeleton]'s joints (see
/// formats/telltale/visual/animation.md "Animation → bone transforms").
ConvertedAnimation convertAnimation(
  AnimationData anim, {
  required SkeletonInfo skeleton,
  required String name,
  String? skeletonName,
  SymbolNames? names,
}) {
  final b = GltfBuilder(generator: 'mcsm_convert');
  final joints = skeleton.joints;
  final adj = [for (final j in joints) BoneAdjust.of(j)];
  final nodes = addSkeletonNodes(b, skeleton, names);
  final layers = {
    for (final (layer, additive, suffix) in const [
      ('pose', false, ''),
      ('pose', true, '#additive'),
      ('root', false, '#root'),
      ('root', true, '#root+additive'),
    ])
      (layer, additive): _Layer('$name$suffix', layer, additive),
  };
  final unbound = <String>{};
  final sidecar = <Map<String, Object?>>[];

  // Stored → local translation for joint j (additive layers stay in stored space).
  List<double> local(
    int j,
    bool additive,
    bool homogeneous,
    double x,
    double y,
    double z,
  ) {
    if (additive) return [x, y, z];
    if (homogeneous) return adj[j].apply(x, y, z);
    final a = joints[j].animTranslationScale;
    return [a[0] * x, a[1] * y, a[2] * z];
  }

  _Track? track(_Layer l, int j, String interpolation) {
    if (l.tracks.containsKey(j)) {
      l.conflicts.add(jointName(joints[j].name, names));
      return null;
    }
    return l.tracks[j] = _Track(interpolation);
  }

  void keys(
    _Layer l,
    int j,
    bool homogeneous,
    String interpolation,
    int n,
    double Function(int) time,
    List<double> Function(int) ts,
    List<double> Function(int) qs, {
    bool boneValue = false,
  }) {
    final tr = track(l, j, interpolation);
    if (tr == null) return;
    // Flagged in every layer: the harness composes these with A, not S and R.
    if (!homogeneous) l.nonHomogeneous.add(jointName(joints[j].name, names));
    if (boneValue) l.boneValues.add(jointName(joints[j].name, names));
    for (var k = 0; k < n; k++) {
      final t = ts(k);
      tr.times.add(time(k));
      tr.t.addAll(local(j, l.additive, homogeneous, t[0], t[1], t[2]));
      tr.q.addAll(qs(k));
    }
  }

  for (final v in anim.values) {
    final s = v.skeletal, k = v.transformKeys;
    final layer =
        layers[(v.kind == AnimValueKind.root ? 'root' : 'pose', v.additive)]!;
    if (v.kind == AnimValueKind.skeleton && s != null) {
      final nb = s.boneCount;
      for (var bi = 0; bi < nb; bi++) {
        // CSPK pads B to a multiple of 4 with symbol-0 lanes (garbage data); the engine
        // maps them to no bone.
        if (s.bones[bi] == 0) continue;
        final j = skeleton.indexOf(s.bones[bi]);
        if (j == null) {
          unbound.add(jointName(s.bones[bi], names));
          continue;
        }
        keys(
          layer,
          j,
          s.boneFlags[bi] & 0x200 != 0,
          'LINEAR',
          s.sampleCount,
          (i) => s.times[i],
          (i) =>
              s.translations.sublist((i * nb + bi) * 3, (i * nb + bi) * 3 + 3),
          (i) => s.rotations.sublist((i * nb + bi) * 4, (i * nb + bi) * 4 + 4),
        );
      }
    } else if (v.kind == AnimValueKind.skeleton && v.tracks != null) {
      _cspk2Tracks(v.tracks!, anim.length, layer, (bone, homogeneous) {
        final j = skeleton.indexOf(bone);
        if (j == null) {
          unbound.add(jointName(bone, names));
          return null;
        }
        final tr = track(layer, j, 'LINEAR');
        if (tr != null && !homogeneous) {
          layer.nonHomogeneous.add(jointName(joints[j].name, names));
        }
        return tr == null
            ? null
            : (tr, (x, y, z) => local(j, layer.additive, homogeneous, x, y, z));
      });
    } else if ((v.kind == AnimValueKind.root || v.kind == AnimValueKind.bone) &&
        k != null) {
      // Root values drive skeleton node 0; single-bone values the bone they're named after.
      final j = v.kind == AnimValueKind.root
          ? (joints.isEmpty ? null : 0)
          : skeleton.indexOf(v.name);
      if (j == null) {
        unbound.add(jointName(v.name, names));
        continue;
      }
      keys(
        layer,
        j,
        v.homogeneous,
        k.interpolate.every((i) => !i) ? 'STEP' : 'LINEAR',
        k.times.length,
        (i) => k.times[i],
        (i) => k.translations.sublist(i * 3, i * 3 + 3),
        (i) => k.rotations.sublist(i * 4, i * 4 + 4),
        boneValue: v.kind == AnimValueKind.bone,
      );
    } else {
      sidecar.add(_sidecarEntry(v, names));
    }
  }

  for (final l in layers.values) {
    if (l.tracks.isEmpty) continue;
    final channels = <Map<String, Object?>>[],
        samplers = <Map<String, Object?>>[];
    for (final MapEntry(key: j, value: tr) in l.tracks.entries) {
      if (tr.tTimes case final tTimes?) {
        final what = '$name: ${jointName(joints[j].name, names)}';
        for (final (path, times, data, width, type) in [
          ('translation', tTimes, tr.t, 3, 'VEC3'),
          ('rotation', tr.times, tr.q, 4, 'VEC4'),
        ]) {
          if (times.isEmpty) continue;
          final (ts, vs) = _finishChannel(times, data, width, what);
          channels.add({
            'sampler': samplers.length,
            'target': {'node': nodes[j], 'path': path},
          });
          samplers.add({
            'input': b.addFloatAccessor(
              ts,
              'SCALAR',
              minMax: true,
              target: null,
            ),
            'output': b.addFloatAccessor(vs, type, target: null),
            'interpolation': tr.interpolation,
          });
        }
        continue;
      }
      final (times, t, q) = _finish(
        tr,
        '$name: ${jointName(joints[j].name, names)}',
      );
      final input = b.addFloatAccessor(
        times,
        'SCALAR',
        minMax: true,
        target: null,
      );
      for (final (path, data, type) in [
        ('translation', t, 'VEC3'),
        ('rotation', q, 'VEC4'),
      ]) {
        channels.add({
          'sampler': samplers.length,
          'target': {'node': nodes[j], 'path': path},
        });
        samplers.add({
          'input': input,
          'output': b.addFloatAccessor(data, type, target: null),
          'interpolation': tr.interpolation,
        });
      }
    }
    b.addAnimation({
      'name': l.name,
      'channels': channels,
      'samplers': samplers,
      'extras': {
        'layer': l.layer,
        'additive': l.additive,
        'space': l.additive ? 'stored' : 'local',
        if (l.nonHomogeneous.isNotEmpty)
          'nonHomogeneous': l.nonHomogeneous.toList()..sort(),
        if (l.conflicts.isNotEmpty) 'conflicts': l.conflicts.toList()..sort(),
        if (l.boneValues.isNotEmpty)
          'boneValues': l.boneValues.toList()..sort(),
      },
    });
  }
  b.json['extras'] = {
    'source': name,
    'skeleton': ?skeletonName,
    'length': anim.length,
    'additiveMask': anim.additiveMask,
    'flags': anim.flags,
    if (unbound.isNotEmpty) 'unboundBones': unbound.toList()..sort(),
    'boneScale': [for (final a in adj) a.scale],
    'boneRotationAdjust': [for (final a in adj) a.rotation],
    'boneAnimScale': [for (final j in joints) j.animTranslationScale],
  };
  if (nodes.isNotEmpty) b.setScene([nodes.first]);
  return ConvertedAnimation(b.toGlb(), {
    'source': name,
    'length': anim.length,
    'values': sidecar,
  });
}

/// A clip for an agent without a skeleton (a prop: the sword, the armour
/// stand): only the sidecar — the values [convertAnimation] writes there
/// (properties, movers, …); skeletal and bone values need a skeleton (see
/// formats/port/slice.md "Clips").
Map<String, Object?> convertPropAnimation(
  AnimationData anim, {
  required String name,
  SymbolNames? names,
}) => {
  'source': name,
  'length': anim.length,
  'values': [
    for (final v in anim.values)
      if (!_skeletal(v)) _sidecarEntry(v, names),
  ],
};

/// Values the skeleton layers take (everything else goes to the sidecar).
bool _skeletal(AnimValue v) =>
    (v.kind == AnimValueKind.skeleton &&
        (v.skeletal != null || v.tracks != null)) ||
    ((v.kind == AnimValueKind.root || v.kind == AnimValueKind.bone) &&
        v.transformKeys != null);

Map<String, Object?> _sidecarEntry(AnimValue v, SymbolNames? names) => {
  'name': jointName(v.name, names),
  'kind': v.kind.name,
  'type': v.type,
  'flags': v.flags,
  'value': metaToJson(v.raw, names: names),
};

/// glTF-ready keys: strictly increasing times (equal times keep the last key),
/// unit rotations, hemisphere-continuous.
(Float32List, Float32List, Float32List) _finish(_Track tr, String what) {
  final times = <double>[], t = <double>[], q = <double>[];
  for (var k = 0; k < tr.times.length; k++) {
    final x = tr.q[k * 4], y = tr.q[k * 4 + 1], z = tr.q[k * 4 + 2];
    final w = tr.q[k * 4 + 3];
    final l = sqrt(x * x + y * y + z * z + w * w);
    if (!(l > 0)) throw TelltaleFormatError('$what: zero rotation at key $k');
    final key = [x / l, y / l, z / l, w / l];
    if (times.isNotEmpty && tr.times[k] < times.last) {
      throw TelltaleFormatError('$what: sample times decrease at key $k');
    }
    if (times.isNotEmpty && tr.times[k] == times.last) {
      t.removeRange(t.length - 3, t.length);
      q.removeRange(q.length - 4, q.length);
      times.removeLast();
    }
    times.add(tr.times[k]);
    t.addAll(tr.t.sublist(k * 3, k * 3 + 3));
    q.addAll(key);
  }
  for (var k = 1; k < times.length; k++) {
    final dot = Iterable.generate(
      4,
      (c) => q[k * 4 + c] * q[(k - 1) * 4 + c],
    ).fold(0.0, (a, b) => a + b);
    if (dot < 0) {
      for (var c = 0; c < 4; c++) {
        q[k * 4 + c] = -q[k * 4 + c];
      }
    }
  }
  return (
    Float32List.fromList(times),
    Float32List.fromList(t),
    Float32List.fromList(q),
  );
}
