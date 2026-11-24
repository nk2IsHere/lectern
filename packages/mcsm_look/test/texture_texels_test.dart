import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

/// [level] as a one-level 1×1 KTX2 of [format], read back.
Ktx2Image _one(Ktx2Format format, List<int> level) => readKtx2(
  encodeKtx2(
    format: format,
    width: 1,
    height: 1,
    levels: [Uint8List.fromList(level)],
  ),
);

void main() {
  // As the slicer decodes into PNGs (mcsm_convert's decodeTextureLevel) and
  // as Direct3D 9 samples them.
  test('the uncompressed formats as RGBA8', () {
    expect(ktx2LevelRgba8(_one(Ktx2Format.bgra8, [1, 2, 3, 4]), 0), [
      3,
      2,
      1,
      4,
    ]);
    expect(ktx2LevelRgba8(_one(Ktx2Format.rgba8, [1, 2, 3, 4]), 0), [
      1,
      2,
      3,
      4,
    ]);
    expect(ktx2LevelRgba8(_one(Ktx2Format.a8, [200]), 0), [0, 0, 0, 200]);
    expect(ktx2LevelRgba8(_one(Ktx2Format.r8, [9]), 0), [9, 9, 9, 255]);
  });
}
