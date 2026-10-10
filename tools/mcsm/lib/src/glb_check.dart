import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

/// Never write a GLB our own validator rejects.
void checkGlb(Uint8List glb) {
  final g = readGlb(glb);
  final problems = validateGltf(g.json, g.bin);
  if (problems.isNotEmpty) {
    throw TelltaleFormatError('invalid glTF: ${problems.take(3).join('; ')}');
  }
}
