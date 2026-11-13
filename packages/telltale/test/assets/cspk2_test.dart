import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

/// A key header: time as u16, bone, rotation/delta bits and the component
/// order of an absolute rotation.
int header(
  int u16,
  int bone, {
  bool rot = false,
  bool delta = false,
  int sel = 0,
}) =>
    u16 | bone << 16 | sel << 28 | (rot ? 1 << 30 : 0) | (delta ? 1 << 31 : 0);

/// A CompressedSkeletonPoseKeys2 blob (formats/telltale/visual/animation.md
/// "CompressedSkeletonPoseKeys2 (S2)").
Uint8List blob({
  required List<double> header18,
  required double timeScale,
  required List<int> bones,
  required List<int> stream,
  required List<int> keys,
}) {
  final sds = stream.length;
  final d = ByteData(0x60 + sds + 8 * bones.length + 4 * keys.length);
  for (var i = 0; i < 18; i++) {
    d.setFloat32(4 * i, header18[i], Endian.little);
  }
  d
    ..setFloat32(0x48, timeScale, Endian.little)
    ..setUint16(0x4c, bones.length, Endian.little)
    ..setUint32(0x50, sds, Endian.little);
  for (var i = 0; i < sds; i++) {
    d.setUint8(0x60 + i, stream[i]);
  }
  for (var i = 0; i < bones.length; i++) {
    d.setUint64(0x60 + sds + 8 * i, bones[i], Endian.little);
  }
  for (var i = 0; i < keys.length; i++) {
    d.setUint32(0x60 + sds + 8 * bones.length + 4 * i, keys[i], Endian.little);
  }
  return d.buffer.asUint8List();
}

/// Lane 0 of an absolute pack (4 low words, then 4 high words) holding the
/// 20/22/22-bit fields a, b, c.
List<int> absPack(int a, int b, int c) {
  final lo = (a & 0x3ff) | (b & 0x7ff) << 10 | (c & 0x7ff) << 21;
  final hi = (a >> 10) | (b >> 11) << 10 | (c >> 11) << 21;
  final d = ByteData(32)
    ..setUint32(0, lo, Endian.little)
    ..setUint32(16, hi, Endian.little);
  return d.buffer.asUint8List();
}

/// Lane 0 of a delta pack holding the 10/11/11-bit fields.
List<int> deltaPack(int a, int b, int c) {
  final d = ByteData(16)..setUint32(0, a | b << 10 | c << 21, Endian.little);
  return d.buffer.asUint8List();
}

double f32(double x) => (Float32List(1)..[0] = x)[0];

void main() {
  // min ΔV, range ΔV, min ΔQ, range ΔQ, min V, range V.
  final h = <double>[
    0.25, 0, 0, 1, 1, 1, //
    0, 0, 0, 0, 0, 0,
    -1, 2, 3, 2, 2, 2,
  ];
  final bone = crc64OfName('arm');
  Uint8List oneBone({int? extraKey, List<int> extraStream = const []}) => blob(
    header18: h,
    timeScale: 2,
    bones: [bone],
    stream: [
      ...absPack(0, 0, 0),
      ...absPack(1 << 19, 1 << 21, 1 << 21),
      ...deltaPack(0, 0, 0),
      ...deltaPack(0, 0, 0),
      ...extraStream,
    ],
    keys: [
      header(0, 0),
      header(0, 0, rot: true),
      header(65535, 0, delta: true),
      header(65535, 0, rot: true, delta: true),
      ?extraKey,
    ],
  );

  test(
    'decodes absolute and delta keys of each channel at their own times',
    () {
      final t = decodeCspk2(oneBone(), flags: 0x08000200);
      expect(t.bones, [bone]);
      expect(t.flags, 0x08000200);
      expect(t.streamOrdered, isTrue);
      final tr = t.translations.single!, rot = t.rotations.single!;
      expect(tr.times, [0, f32(f32(65535 * 1.5259021893143654e-05) * 2)]);
      // Absolute T at raw 0 is MinVector; the delta at raw 0 adds MinDeltaV.
      expect(tr.values, [-1, 2, 3, -0.75, 2, 3]);
      // Absolute R at mid-range fields is the identity, to float32 precision;
      // a delta of (0, 0, 0) keeps it.
      expect(rot.values[3], closeTo(1, 1e-6));
      for (var j = 0; j < 3; j++) {
        expect(rot.values[j].abs(), lessThan(1e-6));
        expect(rot.values[4 + j], rot.values[j]);
      }
    },
  );

  test(
    'a value stream the keys leave unused, or a key past the bone list, fails',
    () {
      expect(
        () => decodeCspk2(oneBone(extraStream: deltaPack(0, 0, 0))),
        throwsA(isA<TelltaleFormatError>()),
      );
      expect(
        () => decodeCspk2(oneBone(extraKey: header(0, 3))),
        throwsA(isA<TelltaleFormatError>()),
      );
    },
  );

  test(
    'playback holds before the first key and extrapolates after the last',
    () {
      final c = ChannelKeys(
        Float32List.fromList([0.5, 1.0]),
        Float32List.fromList([0, 0, 0, 1, 2, 3]),
      );
      expect(evalCspk2Translation(c, 0), [0, 0, 0]);
      expect(evalCspk2Translation(c, 0.75), [0.5, 1, 1.5]);
      expect(evalCspk2Translation(c, 1.5), [2, 4, 6]);
      final r = ChannelKeys(
        Float32List.fromList([0, 1]),
        Float32List.fromList([0, 0, 0, 1, 0, 0, 0, -1]),
      );
      // The hemisphere correction takes the short way: q and −q are one turn.
      final mid = evalCspk2Rotation(r, 0.5);
      expect(mid[3], closeTo(1, 1e-7));
    },
  );
}
