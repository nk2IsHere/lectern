import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:vector_math/vector_math.dart';

import '../emitter.dart' show mergeSort;
import 'keys_s2.dart';
import 'particle_s2.dart';

/// The vertex layout of a bucket's draw: POSITION, TANGENT, COLOR1 (float4
/// each), COLOR0 (RGBA8), then NORMAL0 (streaks and Face Direction),
/// NORMAL1 (the 3D rotation path), TEXCOORD2 (lighting) and TEXCOORD0
/// (the corner), four vertices a particle (formats/s2/particles.md "The
/// vertex fill").
class S2ParticleLayout {
  const S2ParticleLayout({
    this.facing = false,
    this.rotation3d = false,
    this.lighting = false,
  });
  final bool facing, rotation3d, lighting;

  int get stride =>
      52 + (facing ? 16 : 0) + (rotation3d ? 16 : 0) + (lighting ? 4 : 0) + 8;

  /// Each attribute's (semantic, index) → (DXGI format, byte offset).
  Map<(String, int), (String, int)> get attributes {
    var o = 52;
    final out = <(String, int), (String, int)>{
      ('POSITION', 0): ('R32G32B32A32_FLOAT', 0),
      ('TANGENT', 0): ('R32G32B32A32_FLOAT', 16),
      ('COLOR', 1): ('R32G32B32A32_FLOAT', 32),
      ('COLOR', 0): ('R8G8B8A8_UNORM', 48),
    };
    if (facing) {
      out[('NORMAL', 0)] = ('R32G32B32A32_FLOAT', o);
      o += 16;
    }
    if (rotation3d) {
      out[('NORMAL', 1)] = ('R32G32B32A32_FLOAT', o);
      o += 16;
    }
    if (lighting) {
      out[('TEXCOORD', 2)] = ('R32_FLOAT', o);
      o += 4;
    }
    out[('TEXCOORD', 0)] = ('R32G32_FLOAT', o);
    return out;
  }
}

/// The view a fill is for: the camera's place and its forward axis (the
/// direction it looks along), in the bucket's space.
class S2FillView {
  const S2FillView(this.position, this.forward);
  final Vector3 position, forward;
}

/// The fill of one bucket for one view: the particles sorted by the
/// emitter's Sort Mode, those inside the near and far fade ends written as
/// four vertices each, the colour faded and packed as the exe's fill does.
/// [frame] gives a particle's sprite run (start, count) for an animation
/// index. Returns the vertex bytes and the particle count.
(Uint8List, int) s2FillBucket(
  S2Bucket bucket,
  S2ParticleLayout layout,
  S2FillView view, {
  required (int, int) Function(S2Particle q) run,
}) {
  final ps = bucket.particles;
  final order = <int>[], keys = <double>[], depths = <double>[];
  for (var i = 0; i < ps.length; i++) {
    final q = ps[i], k = q.emitter.keys;
    final rel = q.position - view.position;
    final d = q.radius + rel.dot(view.forward);
    depths.add(d);
    if (!q.emitter.visible) continue;
    if (!(k.fadeNearEnd < d && d < k.fadeFarEnd)) continue;
    final (wa, wd) = switch (k.sort) {
      2 => (0.0, 1.0),
      3 => (-1.0, 0.0),
      4 => (1.0, 0.0),
      _ => (0.0, 0.0),
    };
    keys.add(wa * q.age + wd * d);
    order.add(i);
  }
  final sortMode = ps.isEmpty ? 1 : ps.first.emitter.keys.sort;
  final idx = List.generate(order.length, (i) => i);
  if (sortMode != 1) {
    // Descending by the key: by distance draws far first.
    mergeSort(idx, compare: (a, b) => keys[b].compareTo(keys[a]));
  }
  final stride = layout.stride;
  final out = ByteData(idx.length * 4 * stride);
  var at = 0;
  for (final j in idx) {
    final q = ps[order[j]];
    _vertex(out, at, stride, layout, q, depths[order[j]], view, run(q));
    at += 4 * stride;
  }
  return (out.buffer.asUint8List(), idx.length);
}

const _corners = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)];

void _vertex(
  ByteData out,
  int at,
  int stride,
  S2ParticleLayout layout,
  S2Particle q,
  double d,
  S2FillView view,
  (int, int) run,
) {
  final k = q.emitter.keys;
  final pos = q.position.clone();
  if (k.cameraBias != 0) {
    final v = view.position - pos;
    final l2 = v.length2;
    final len = l2 - 1e-20 >= 0 ? math.sqrt(l2) : 1.0;
    pos.add(v..scale(1 / len * k.cameraBias));
  }
  final s = k.geometryScale;
  final sx = s * q.sizeX, sy = s * q.sizeY;
  var r = (k.geometryRotationPP ? q.rotation : 0) + k.geometryRotation;
  if (!layout.facing) r += q.rotation;
  final c = ucrt.cosf(r), sn = ucrt.sinf(r);
  // The sprite frame: Type Random's fixed frame, else the run's.
  final (start, count) = q.frameIndex < 0 ? (~q.frameIndex, 1) : run;
  final t = ucrt.fmodf(q.age * q.frameRate, count.toDouble());
  final f = t - (count - 0.01) >= 0 ? count - 0.01 : t;
  final z = f + start;
  final w = ucrt.fmodf(f.floorToDouble() + 1, count.toDouble()) + start;
  final fade = _fade(k, d);
  final tint = k.tint, gi = k.globalIntensity;
  int byte(double v) => (ucrt.r32(v).clamp(0.0, 1.0) * 255).truncate();
  final rgba = [
    byte(q.r * (gi * tint.x)),
    byte(q.g * (gi * tint.y)),
    byte(q.b * (gi * tint.z)),
    byte((fade * q.a) * tint.w),
  ];
  for (var v = 0; v < 4; v++) {
    final o = at + v * stride;
    void f4(int off, double x, double y, double z2, double w2) {
      out
        ..setFloat32(off, x, Endian.little)
        ..setFloat32(off + 4, y, Endian.little)
        ..setFloat32(off + 8, z2, Endian.little)
        ..setFloat32(off + 12, w2, Endian.little);
    }

    f4(o, pos.x, pos.y, pos.z, k.colorCorrection);
    f4(o + 16, sx * c, -(sy * sn), sx * sn, sy * c);
    f4(o + 32, q.age / q.life, q.animRow, z, w);
    for (var i = 0; i < 4; i++) {
      out.setUint8(o + 48 + i, rgba[i]);
    }
    var p = o + 52;
    if (layout.facing) {
      final vel = q.velocity;
      f4(p, vel.x, vel.y, vel.z, 0);
      p += 16;
    }
    if (layout.rotation3d) {
      final qq = q.quaternion;
      f4(p, qq.x, qq.y, qq.z, qq.w);
      p += 16;
    }
    if (layout.lighting) {
      out.setFloat32(p, k.lightingContribution, Endian.little);
      p += 4;
    }
    out
      ..setFloat32(p, _corners[v].$1, Endian.little)
      ..setFloat32(p + 4, _corners[v].$2, Endian.little);
  }
}

/// The fill's fade at depth [d]: near and far ramps, Global Alpha and the
/// camera-angle alpha (only when Global Camera Angle Alpha is set; the
/// port leaves it at 1, as no Ep201 emitter sets it).
double _fade(S2EmitterKeys k, double d) {
  final near =
      ((d - k.fadeNearEnd) *
              (1 / math.max(k.fadeNearStart - k.fadeNearEnd, 0.001)))
          .clamp(0.0, 1.0);
  final far =
      ((k.fadeFarStart - d) *
              (1 / math.max(k.fadeFarEnd - k.fadeFarStart, 0.001)))
          .clamp(0.0, 1.0);
  return far * near * k.globalAlpha;
}

/// Six u16 indices a quad for [count] particles (q: 4q, 4q+1, 4q+2, 4q+2,
/// 4q+3, 4q), as the exe's shared quad index buffer.
Uint8List s2QuadIndices(int count) {
  final b = ByteData(count * 12);
  for (var q = 0; q < count; q++) {
    for (final (i, v) in const [0, 1, 2, 2, 3, 0].indexed) {
      b.setUint16((q * 6 + i) * 2, q * 4 + v, Endian.little);
    }
  }
  return b.buffer.asUint8List();
}
