// Compares Jesse's bones as Minecraft2.exe posed them (cspk2_oracle.sh's
// samples) with the pose our CSPK2 decoder and converter give at the same
// controller times: world position and rotation per bone, from the decoder
// with the exe's playback (evalCspk2Translation / evalCspk2Rotation) and from the
// converted glTF clip's keys; writes a side-by-side PNG per sample.
// DEBUGBONES=1 also prints each bone's local rotation as the exe's world
// rotations give it, against ours.
//
//   cd tools/mcsm && dart run ../../research/2026-11-03/s2a2/cspk2_pose.dart \
//       <s2 install> <poses.jsonl> <png dir> [body clip]
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

var body = 'skM1_action_jesseSpinAttackKillsZombieWithSword.anm';
const face = 'jesse_face_moodAngryA.anm';

typedef Tq = (List<double>, List<double>);

void main(List<String> args) {
  if (args.length > 3) body = args[3];
  final vfs = GameVfs.mount(GameInstall.open(args[0]), tolerant: true);
  MetaFile meta(String n) =>
      MetaFile.parse(vfs.resolve(n)!.open(), MetaTypeRegistry.s2);
  final sk = SkeletonInfo.fromMeta(meta('skM1_jesse201.skl'));
  final clips = [
    for (final n in [body, face]) AnimationData.fromMeta(meta(n)),
  ];
  final glbs = [
    for (var i = 0; i < 2; i++)
      _GlbClip(convertAnimation(clips[i], skeleton: sk, name: 'c').glb),
  ];
  vfs.close();
  final adj = [for (final j in sk.joints) BoneAdjust.of(j)];
  var worstDecoder = 0.0, worstGlb = 0.0, worstRot = 0.0, n = 0;
  for (final line in File(args[1]).readAsLinesSync()) {
    final rec = jsonDecode(line) as Map;
    final mirrored = rec['mirrored'] as bool;
    final s = jsonDecode((rec['sample'] as List).first as String) as Map;
    final times = [(s['tb'] as num).toDouble(), (s['tf'] as num).toDouble()];
    final agentT = _nums(s['agent']), agentQ = _nums(s['quat']);
    final exe = <int, List<double>>{
      for (final e in (s['nodes'] as Map).entries)
        sk.indexOf(crc64OfName(e.key as String))!: _nums(e.value),
    };
    // Local transforms: rest, then each clip's bones (stored → local).
    List<Tq> pose(bool fromGlb) {
      final local = <Tq>[for (final j in sk.joints) (j.localPos, j.localQuat)];
      for (var c = 0; c < 2; c++) {
        final tracks = clips[c].values.firstWhere((v) => v.tracks != null);
        final tr = tracks.tracks!;
        for (var b = 0; b < tr.bones.length; b++) {
          var j = sk.indexOf(tr.bones[b])!;
          if (mirrored && c == 0) j = sk.joints[j].mirrorBoneIndex;
          if (j < 0) continue;
          List<double> t, q;
          if (fromGlb) {
            (t, q) = glbs[c].at(sk.indexOf(tr.bones[b])!, times[c]);
          } else {
            final st = evalCspk2Translation(tr.translations[b]!, times[c]);
            t = adj[j].apply(st[0], st[1], st[2]);
            q = evalCspk2Rotation(tr.rotations[b]!, times[c]);
          }
          if (mirrored && c == 0) {
            // Mirroring negates T.x, Q.y and Q.z in stored space before the
            // written bone's own S and R (animation.md "Mirroring").
            final src = sk.indexOf(tr.bones[b])!;
            final st = fromGlb
                ? _unadjust(adj[src], t)
                : evalCspk2Translation(tr.translations[b]!, times[c]);
            t = adj[j].apply(-st[0], st[1], st[2]);
            q = [q[0], -q[1], -q[2], q[3]];
          }
          local[j] = (t, q);
        }
      }
      return local;
    }

    final world = [
      for (final fromGlb in [false, true])
        _fk(sk, pose(fromGlb), agentT, agentQ),
    ];
    var maxD = 0.0, maxG = 0.0, maxR = 0.0;
    final rows = <String>[];
    for (final MapEntry(key: j, value: e) in exe.entries) {
      final (wt, wq) = world[0][j];
      final d = _dist(wt, e), g = _dist(world[1][j].$1, e);
      final dot = (wq[0] * e[3] + wq[1] * e[4] + wq[2] * e[5] + wq[3] * e[6])
          .abs();
      final r = 2 * acos(min(1.0, dot)) * 180 / pi;
      maxD = max(maxD, d);
      maxG = max(maxG, g);
      maxR = max(maxR, r);
      rows.add('$j:${d.toStringAsExponential(1)}');
      if (r > 0.01 || d > 1e-4) {
        print(
          '  bone $j: |Δpos| ${d.toStringAsExponential(2)} Δrot ${r.toStringAsFixed(4)}°',
        );
      }
    }
    if (Platform.environment['DEBUGBONES'] != null && maxD > 1e-3) {
      // Each bone's local rotation as the exe's world rotations give it,
      // against ours: names how the two differ.
      final local = pose(false);
      for (final j in exe.keys.toList()..sort()) {
        final p = sk.joints[j].parentIndex;
        if (p < 0 || !exe.containsKey(p)) continue;
        final pq = exe[p]!.sublist(3), q = exe[j]!.sublist(3);
        final l = _qmul([-pq[0], -pq[1], -pq[2], pq[3]], q);
        String f(List<double> v) =>
            v.map((x) => x.toStringAsFixed(4)).join(',');
        print('  $j exe ${f(l)} ours ${f(local[j].$2)}');
      }
    }
    worstDecoder = max(worstDecoder, maxD);
    worstGlb = max(worstGlb, maxG);
    worstRot = max(worstRot, maxR);
    print(
      'mirrored $mirrored body ${times[0]} face ${times[1]}: '
      'max |Δpos| decoder ${maxD.toStringAsExponential(2)} m, '
      'glTF ${maxG.toStringAsExponential(2)} m, max Δrot '
      '${maxR.toStringAsFixed(4)}°',
    );
    if (maxD > 1e-3) print('  ${rows.join(' ')}');
    _png(
      '${args[2]}/pose_${mirrored ? 'mirrored_' : ''}${times[0].toStringAsFixed(2)}.png',
      sk,
      exe,
      world[0],
      agentT,
    );
    n++;
  }
  print(
    '$n samples: worst |Δpos| decoder $worstDecoder m, glTF $worstGlb m, '
    'worst Δrot $worstRot°',
  );
}

List<double> _nums(Object? v) => [
  for (final x in v as List) (x as num).toDouble(),
];

double _dist(List<double> a, List<double> b) =>
    sqrt(pow(a[0] - b[0], 2) + pow(a[1] - b[1], 2) + pow(a[2] - b[2], 2));

/// Stored translation back from a local one: R⁻¹·v / S.
List<double> _unadjust(BoneAdjust a, List<double> v) {
  final r = a.rotation;
  final u = quatRotate([-r[0], -r[1], -r[2], r[3]], v[0], v[1], v[2]);
  return [for (final x in u) x / a.scale];
}

List<double> _qmul(List<double> a, List<double> b) => [
  a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
  a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
  a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
  a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
];

/// World transforms: the agent's, then parent · local down the skeleton.
List<Tq> _fk(SkeletonInfo sk, List<Tq> local, List<double> t, List<double> q) {
  final out = <Tq>[];
  for (var j = 0; j < sk.joints.length; j++) {
    final p = sk.joints[j].parentIndex;
    final (pt, pq) = p < 0 ? (t, q) : out[p];
    final (lt, lq) = local[j];
    final r = quatRotate(pq, lt[0], lt[1], lt[2]);
    out.add(([pt[0] + r[0], pt[1] + r[1], pt[2] + r[2]], _qmul(pq, lq)));
  }
  return out;
}

/// A converted clip's joint keys, sampled as glTF LINEAR (lerp, nlerp).
class _GlbClip {
  _GlbClip(Uint8List glb) {
    final d = ByteData.sublistView(glb);
    final jl = d.getUint32(12, Endian.little);
    json = jsonDecode(utf8.decode(glb.sublist(20, 20 + jl))) as Map;
    bin = Uint8List.sublistView(glb, 20 + jl + 8);
  }
  late final Map json;
  late final Uint8List bin;

  Float32List _acc(int i) {
    final a = (json['accessors'] as List)[i] as Map;
    final v = (json['bufferViews'] as List)[a['bufferView'] as int] as Map;
    final w = const {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[a['type']]!;
    final off = (v['byteOffset'] as int? ?? 0) + (a['byteOffset'] as int? ?? 0);
    return Float32List.sublistView(bin, off, off + 4 * w * (a['count'] as int));
  }

  List<double> _sample(int node, String path, double t) {
    final anim = (json['animations'] as List).first as Map;
    final ch = (anim['channels'] as List).cast<Map>().firstWhere(
      (c) =>
          (c['target'] as Map)['node'] == node &&
          (c['target'] as Map)['path'] == path,
    );
    final s = (anim['samplers'] as List)[ch['sampler'] as int] as Map;
    final ts = _acc(s['input'] as int), vs = _acc(s['output'] as int);
    final w = path == 'rotation' ? 4 : 3;
    var k = 0;
    while (k < ts.length - 1 && ts[k + 1] <= t) {
      k++;
    }
    if (k == ts.length - 1 || t <= ts[0]) {
      final i = t <= ts[0] ? 0 : k;
      return vs.sublist(i * w, i * w + w);
    }
    final f = (t - ts[k]) / (ts[k + 1] - ts[k]);
    final a = vs.sublist(k * w, k * w + w),
        b = vs.sublist((k + 1) * w, (k + 2) * w);
    final out = [for (var i = 0; i < w; i++) a[i] + f * (b[i] - a[i])];
    if (w == 4) {
      final l = sqrt(out.fold(0.0, (x, y) => x + y * y));
      return [for (final x in out) x / l];
    }
    return out;
  }

  /// Node j is joint j (addSkeletonNodes adds the joints in order).
  Tq at(int joint, double t) =>
      (_sample(joint, 'translation', t), _sample(joint, 'rotation', t));
}

/// Side by side, seen from the side (world z → x, y → y): the exe's bones
/// (left, red), ours (blue), both overlaid (red drawn wider under blue), and
/// the overlay zoomed 6× on the face.
void _png(
  String path,
  SkeletonInfo sk,
  Map<int, List<double>> exe,
  List<Tq> ours,
  List<double> agent,
) {
  const w = 400, h = 400, panels = 4;
  final rgba = Uint8List(panels * w * h * 4)
    ..fillRange(0, panels * w * h * 4, 255);
  final pts = exe.values.toList();
  double mid(int c) =>
      (pts.map((p) => p[c]).reduce(max) + pts.map((p) => p[c]).reduce(min)) / 2;
  final span = [
    for (final c in [1, 2])
      pts.map((p) => p[c]).reduce(max) - pts.map((p) => p[c]).reduce(min),
  ].reduce(max);
  final head = exe[sk.indexOf(crc64OfName('head'))!]!;
  void line(int panel, List<double> a, List<double> b, List<int> c, int r) {
    final zoom = panel == 3;
    final scale = zoom ? 6 * 300 / span : 300 / span;
    final cy = zoom ? head[1] + 0.08 : mid(1), cz = zoom ? head[2] : mid(2);
    (double, double) px(List<double> p) =>
        (w / 2 + (p[2] - cz) * scale + panel * w, h / 2 - (p[1] - cy) * scale);
    final (x0, y0) = px(a);
    final (x1, y1) = px(b);
    final steps = max(1, max((x1 - x0).abs(), (y1 - y0).abs()).ceil());
    for (var i = 0; i <= steps; i++) {
      final x = (x0 + (x1 - x0) * i / steps).round();
      final y = (y0 + (y1 - y0) * i / steps).round();
      for (var dx = -r; dx <= r; dx++) {
        for (var dy = -r; dy <= r; dy++) {
          final xx = x + dx, yy = y + dy;
          if (xx < panel * w || xx >= (panel + 1) * w || yy < 0 || yy >= h) {
            continue;
          }
          final o = (yy * panels * w + xx) * 4;
          rgba.setRange(o, o + 3, c);
        }
      }
    }
  }

  const red = [220, 40, 40], blue = [40, 90, 220];
  for (final pass in [0, 1]) {
    for (final j in exe.keys) {
      final p = sk.joints[j].parentIndex;
      if (p < 0 || !exe.containsKey(p)) continue;
      if (pass == 0) {
        line(0, exe[j]!, exe[p]!, red, 0);
        line(2, exe[j]!, exe[p]!, red, 2);
        line(3, exe[j]!, exe[p]!, red, 2);
      } else {
        line(1, ours[j].$1, ours[p].$1, blue, 0);
        line(2, ours[j].$1, ours[p].$1, blue, 0);
        line(3, ours[j].$1, ours[p].$1, blue, 0);
      }
    }
  }
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(encodePng(panels * w, h, rgba));
}
