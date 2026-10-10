import 'dart:typed_data';

/// One bone's raw quantised absolute fields: translation (20/22/22 bits) and rotation xyz (same widths).
typedef AbsRaw = ({int tx, int ty, int tz, int qx, int qy, int qz});

/// One bone's raw delta fields: 10/11/11 bits each for translation and rotation.
typedef DeltaRaw = ({int tx, int ty, int tz, int qx, int qy, int qz});

/// Test-only writer for the S1 CompressedSkeletonPoseKeys layout (docs/formats/visual.md).
Uint8List encodeCspkS1({
  required List<int> bones, // length B, multiple of 4
  required List<double> times, // S
  required List<List<AbsRaw>> absolutes, // V × B
  required List<List<DeltaRaw>> deltas, // (S − V) × B
  required List<int>
  runs, // K; sum(runs) + V == S is not enforced, so tests can break it
  List<double> minDV = const [0, 0, 0, 0],
  List<double> rngDV = const [1023, 2047, 2047, 0],
  List<double> minDQ = const [0, 0, 0, 0],
  List<double> rngDQ = const [1023, 2047, 2047, 0],
  List<double> minV = const [0, 0, 0, 0],
  List<double> rngV = const [1048575, 4194303, 4194303, 0],
  int extraBytes = 0, // appended garbage, for the size-mismatch test
}) {
  final b = bones.length, s = times.length, v = absolutes.length;
  final k = runs.length;
  final size =
      0x80 + 8 * b + 16 * b * v + 8 * b * (s - v) + 4 * s + 4 * k + extraBytes;
  final d = ByteData(size);
  var o = 0;
  for (final vec in [minDV, rngDV, minDQ, rngDQ, minV, rngV]) {
    for (final c in vec) {
      d.setFloat32(o, c, Endian.little);
      o += 4;
    }
  }
  for (final x in [b, s, v, k]) {
    d.setInt32(o, x, Endian.little);
    o += 4;
  }
  o = 0x80;
  for (final bone in bones) {
    d.setUint64(o, bone, Endian.little);
    o += 8;
  }
  int lo(int x, int bits) => x & ((1 << bits) - 1);
  int hi(int x, int bits) => (x >> bits) & ((1 << bits) - 1);
  for (final sample in absolutes) {
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        final f = sample[4 * g + lane];
        final w0 = lo(f.tx, 10) | lo(f.ty, 11) << 10 | lo(f.tz, 11) << 21;
        final w1 = hi(f.tx, 10) | hi(f.ty, 11) << 10 | hi(f.tz, 11) << 21;
        final w2 = lo(f.qx, 10) | lo(f.qy, 11) << 10 | lo(f.qz, 11) << 21;
        final w3 = hi(f.qx, 10) | hi(f.qy, 11) << 10 | hi(f.qz, 11) << 21;
        for (final (i, w) in [(0, w0), (1, w1), (2, w2), (3, w3)]) {
          d.setUint32(o + 16 * i + 4 * lane, w, Endian.little);
        }
      }
      o += 64;
    }
  }
  for (final sample in deltas) {
    for (var g = 0; g < b ~/ 4; g++) {
      for (var lane = 0; lane < 4; lane++) {
        final f = sample[4 * g + lane];
        d.setUint32(
          o + 4 * lane,
          f.tx | f.ty << 10 | f.tz << 21,
          Endian.little,
        );
        d.setUint32(
          o + 16 + 4 * lane,
          f.qx | f.qy << 10 | f.qz << 21,
          Endian.little,
        );
      }
      o += 32;
    }
  }
  for (final t in times) {
    d.setFloat32(o, t, Endian.little);
    o += 4;
  }
  for (final r in runs) {
    d.setUint32(o, r, Endian.little);
    o += 4;
  }
  return d.buffer.asUint8List();
}
