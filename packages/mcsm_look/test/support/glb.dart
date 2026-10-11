import 'dart:convert';
import 'dart:typed_data';

/// A GLB holding only [json] (no BIN chunk): enough for readers of the JSON.
Uint8List glbOf(Map<String, Object?> json) {
  var j = utf8.encode(jsonEncode(json));
  final pad = (4 - j.length % 4) % 4;
  j = Uint8List.fromList([...j, ...List.filled(pad, 0x20)]);
  final b = ByteData(12 + 8 + j.length);
  b.setUint32(0, 0x46546C67, Endian.little); // glTF
  b.setUint32(4, 2, Endian.little);
  b.setUint32(8, b.lengthInBytes, Endian.little);
  b.setUint32(12, j.length, Endian.little);
  b.setUint32(16, 0x4E4F534A, Endian.little); // JSON
  final out = b.buffer.asUint8List();
  out.setRange(20, 20 + j.length, j);
  return out;
}
