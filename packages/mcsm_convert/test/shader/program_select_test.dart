import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

/// An inflated pack of [programs] (effect, static bits, crc, quality), each
/// with one pass naming no shaders.
Uint8List _pack(List<(int, int, int, int)> programs) {
  final b = BytesBuilder();
  void u32(int v) => b.add(
    Uint8List(4)
      ..buffer.asByteData().setUint32(0, v.toUnsigned(32), Endian.little),
  );
  final size = 20 + programs.length * (36 + 36);
  u32(fxPackMagic);
  u32(fxPackVersion);
  u32(programs.length);
  u32(0);
  u32(size);
  for (final (effect, st, crc, q) in programs) {
    u32(effect);
    u32(st);
    u32(0);
    u32(0);
    b.add(Uint8List(8)..buffer.asByteData().setUint64(0, crc, Endian.little));
    u32(q);
    u32(1);
    u32(0);
    for (final w in [0, 0, 0, 0, 0, 0, -1, -1, -1]) {
      u32(w);
    }
  }
  return b.takeBytes();
}

void main() {
  test(
    'a material program comes from the first pack that holds its key; every engine program comes from the shared pack',
    () {
      final mem = FxPack.parse(
        _pack([
          (0, 0x110, 7, 0),
          (0, 0x110, 7, 1),
          (26, 0x10, 0, 0),
          (26, 0x20, 0, 0),
        ]),
        {},
      );
      final ep2 = FxPack.parse(
        _pack([
          (0, 0x110, 7, 0),
          (0, 0x100, 9, 0),
          (26, 0x10, 0, 0),
          (0, 0x118, 7, 0),
        ]),
        {},
      );
      final sel = selectEffectPrograms([mem, ep2], {7, 9});
      expect(
        [for (final s in sel) (s.pack, s.index)],
        [(0, 0), (0, 2), (0, 3), (1, 1), (1, 3)],
      );
    },
  );
}
