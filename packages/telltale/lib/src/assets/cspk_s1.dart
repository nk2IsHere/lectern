import 'dart:math';
import 'dart:typed_data';

import '../errors.dart';

/// Bones × samples of stored (not yet bone-adjusted) local transforms.
class SkeletalSamples {
  SkeletalSamples(
    this.bones,
    this.boneFlags,
    this.times,
    this.translations,
    this.rotations,
  );

  /// Bone symbols (CRC-64 of the name).
  final List<int> bones;

  /// SPV `BoneEntry.mFlags`; for compressed keys, the value's flags per bone.
  final List<int> boneFlags;

  /// S sample times in seconds, non-decreasing.
  final Float32List times;

  /// S × B × 3.
  final Float32List translations;

  /// S × B × 4 (x, y, z, w).
  final Float32List rotations;

  int get boneCount => bones.length;
  int get sampleCount => times.length;
}

/// S1 `CompressedSkeletonPoseKeys` (see formats/telltale/visual/animation.md,
/// "CompressedSkeletonPoseKeys (S1)").
SkeletalSamples decodeCspkS1(Uint8List blob, {int flags = 0}) {
  Never bad(String m) =>
      throw TelltaleFormatError('CompressedSkeletonPoseKeys: $m');
  if (blob.length < 0x80) bad('${blob.length} bytes, header needs 128');
  final d = ByteData.sublistView(blob);
  List<double> vec(int o) => [
    for (var k = 0; k < 3; k++) d.getFloat32(o + 4 * k, Endian.little),
  ];
  final minDV = vec(0x00), rngDV = vec(0x10), minDQ = vec(0x20);
  final rngDQ = vec(0x30), minV = vec(0x40), rngV = vec(0x50);
  final b = d.getInt32(0x60, Endian.little),
      s = d.getInt32(0x64, Endian.little);
  final v = d.getInt32(0x68, Endian.little),
      k = d.getInt32(0x6c, Endian.little);
  if (b < 0 || s < 0 || v < 0 || k < 0 || v > s || v > k || b % 4 != 0) {
    bad('bad counts B=$b S=$s V=$v K=$k');
  }
  final abs0 = 0x80 + 8 * b;
  final delta0 = abs0 + 16 * b * v;
  final times0 = delta0 + 8 * b * (s - v);
  final runs0 = times0 + 4 * s;
  final end = runs0 + 4 * k;
  if (end != blob.length) bad('layout ends at $end, blob is ${blob.length}');
  final runs = [
    for (var j = 0; j < k; j++) d.getUint32(runs0 + 4 * j, Endian.little),
  ];
  if (runs.fold(0, (a, r) => a + r) + v != s) {
    bad('runs ${runs.fold(0, (a, r) => a + r)} + V $v != S $s');
  }

  final bones = [
    for (var i = 0; i < b; i++) d.getUint64(0x80 + 8 * i, Endian.little),
  ];
  final times = Float32List(s);
  for (var i = 0; i < s; i++) {
    times[i] = d.getFloat32(times0 + 4 * i, Endian.little);
  }
  final outT = Float32List(s * b * 3), outQ = Float32List(s * b * 4);
  // Running state per bone in double precision; starts at T = 0, Q = identity.
  final t = Float64List(b * 3), q = Float64List(b * 4);
  for (var i = 0; i < b; i++) {
    q[i * 4 + 3] = 1;
  }

  void absolute(int j) {
    final base = abs0 + 16 * b * j;
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        int w(int i) =>
            d.getUint32(base + 64 * g + 16 * i + 4 * lane, Endian.little);
        final w0 = w(0), w1 = w(1), w2 = w(2), w3 = w(3);
        final bone = 4 * g + lane;
        final tx = (w0 & 0x3ff) | (w1 & 0x3ff) << 10;
        final ty = (w0 >> 10 & 0x7ff) | (w1 >> 10 & 0x7ff) << 11;
        final tz = (w0 >> 21 & 0x7ff) | (w1 >> 21 & 0x7ff) << 11;
        final qx = (w2 & 0x3ff) | (w3 & 0x3ff) << 10;
        final qy = (w2 >> 10 & 0x7ff) | (w3 >> 10 & 0x7ff) << 11;
        final qz = (w2 >> 21 & 0x7ff) | (w3 >> 21 & 0x7ff) << 11;
        t[bone * 3] = tx * rngV[0] / 1048575 + minV[0];
        t[bone * 3 + 1] = ty * rngV[1] / 4194303 + minV[1];
        t[bone * 3 + 2] = tz * rngV[2] / 4194303 + minV[2];
        final x = qx * 2 / 1048575 - 1, y = qy * 2 / 4194303 - 1;
        final z = qz * 2 / 4194303 - 1;
        q[bone * 4] = x;
        q[bone * 4 + 1] = y;
        q[bone * 4 + 2] = z;
        q[bone * 4 + 3] = sqrt(max(0.0, 1 - x * x - y * y - z * z));
      }
    }
  }

  void deltaSample(int j) {
    final base = delta0 + 8 * b * j;
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        final a = d.getUint32(base + 32 * g + 4 * lane, Endian.little);
        final c = d.getUint32(base + 32 * g + 16 + 4 * lane, Endian.little);
        final bone = 4 * g + lane;
        t[bone * 3] += (a & 0x3ff) * rngDV[0] / 1023 + minDV[0];
        t[bone * 3 + 1] += (a >> 10 & 0x7ff) * rngDV[1] / 2047 + minDV[1];
        t[bone * 3 + 2] += (a >> 21 & 0x7ff) * rngDV[2] / 2047 + minDV[2];
        final dx = (c & 0x3ff) * rngDQ[0] / 1023 + minDQ[0];
        final dy = (c >> 10 & 0x7ff) * rngDQ[1] / 2047 + minDQ[1];
        final dz = (c >> 21 & 0x7ff) * rngDQ[2] / 2047 + minDQ[2];
        final dw = sqrt(max(0.0, 1 - dx * dx - dy * dy - dz * dz));
        final px = q[bone * 4], py = q[bone * 4 + 1];
        final pz = q[bone * 4 + 2], pw = q[bone * 4 + 3];
        // Q = prev ⊗ delta (Hamilton).
        q[bone * 4] = pw * dx + px * dw + py * dz - pz * dy;
        q[bone * 4 + 1] = pw * dy + py * dw + pz * dx - px * dz;
        q[bone * 4 + 2] = pw * dz + pz * dw + px * dy - py * dx;
        q[bone * 4 + 3] = pw * dw - px * dx - py * dy - pz * dz;
      }
    }
  }

  var sample = 0, di = 0;
  void emit() {
    outT.setRange(sample * b * 3, (sample + 1) * b * 3, t);
    outQ.setRange(sample * b * 4, (sample + 1) * b * 4, q);
    sample++;
  }

  // Sample order: runs[j] delta samples, then absolute sample j (if j < V).
  for (var j = 0; j < k; j++) {
    for (var r = 0; r < runs[j]; r++) {
      deltaSample(di++);
      emit();
    }
    if (j < v) {
      absolute(j);
      emit();
    }
  }
  return SkeletalSamples(bones, List.filled(b, flags), times, outT, outQ);
}
