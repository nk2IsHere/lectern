// Writes the glTF materials of a game folder's overlay, through its
// dependencies, into a folder of its own. Run as
// `dart run write_overlay.dart <overlay dir> <out dir>`.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/slice/slice_material_gltf.dart';

void main(List<String> args) {
  final out = args[1];
  final watch = Stopwatch()..start();
  var n = 0, bytes = 0;
  final s = writeGltfMaterials(
    args[0],
    write: (rel, data) {
      final f = File('$out/$rel')..parent.createSync(recursive: true);
      f.writeAsBytesSync(data);
      n++;
      bytes += data.length;
    },
  );
  print(const JsonEncoder.withIndent(' ').convert(s.toJson()));
  print('$n files, $bytes bytes, ${watch.elapsed}');
  exit(0);
}
