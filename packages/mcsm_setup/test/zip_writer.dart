import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// An entry of a test's zip. [size] is a false size for its lists.
typedef TestEntry = ({
  String name,
  List<int> bytes,
  int mode,
  int? size,
  int flags,
});

TestEntry entry(
  String name,
  Object content, {
  int mode = 0x81a4,
  int? size,
  int flags = 0,
}) => (
  name: name,
  bytes: content is String ? utf8.encode(content) : content as List<int>,
  mode: mode,
  size: size,
  flags: flags,
);

int _crc(List<int> bytes) {
  var c = 0xffffffff;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? (c >> 1) ^ 0xedb88320 : c >> 1;
    }
  }
  return c ^ 0xffffffff;
}

/// Writes a zip of [entries] at [path] as given, also with paths and sizes
/// that an ordinary zip program refuses to write.
void writeZip(String path, List<TestEntry> entries) {
  final out = BytesBuilder(), list = BytesBuilder();
  void put(BytesBuilder b, List<(int, int)> fields) {
    for (final (value, bytes) in fields) {
      for (var i = 0; i < bytes; i++) {
        b.addByte((value >> (8 * i)) & 0xff);
      }
    }
  }

  for (final e in entries) {
    final name = utf8.encode(e.name);
    final packed = ZLibCodec(raw: true).encode(e.bytes);
    final at = out.length;
    final size = e.size ?? e.bytes.length;
    final common = [
      (20, 2), (e.flags | 0x800, 2), (8, 2), (0, 2), (0x5921, 2), //
      (_crc(e.bytes), 4), (packed.length, 4), (size, 4), //
      (name.length, 2), (0, 2),
    ];
    put(out, [(0x04034b50, 4), ...common]);
    out
      ..add(name)
      ..add(packed);
    put(list, [
      (0x02014b50, 4), (0x0314, 2), ...common, //
      (0, 2), (0, 2), (0, 2), (e.mode << 16, 4), (at, 4),
    ]);
    list.add(name);
  }
  final start = out.length;
  final n = entries.length;
  out.add(list.toBytes());
  put(out, [
    (0x06054b50, 4), (0, 2), (0, 2), (n, 2), (n, 2), //
    (list.length, 4), (start, 4), (0, 2),
  ]);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(out.toBytes());
}
