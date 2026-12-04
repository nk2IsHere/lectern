// Prints the JSON chunk of a glb of an overlay: glbjson.dart <overlay> <rel>
import 'dart:convert';
import 'dart:typed_data';
import 'package:mcsm_paths/mcsm_paths.dart';

void main(List<String> a) {
  final f = sliceGameFile(a[0], a[1]);
  if (f == null) {
    print('none');
    return;
  }
  if (!a[1].endsWith('.glb')) {
    print(f.readAsString());
    return;
  }
  final b = f.bytes();
  final n = ByteData.sublistView(b).getUint32(12, Endian.little);
  print(utf8.decode(Uint8List.sublistView(b, 20, 20 + n)));
}
