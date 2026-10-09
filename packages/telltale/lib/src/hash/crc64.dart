import 'dart:convert';

/// CRC-64/ECMA-182: poly 0x42F0E1EBA9EA3693, init 0, MSB-first, no xorout.
/// Telltale hashes resource names and type names with it (docs/formats/ttarch2.md).
/// Needs 64-bit ints (Dart VM).
const int _poly = 0x42F0E1EBA9EA3693;

final List<int> _table = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0 ? (crc << 1) ^ _poly : crc << 1;
  }
  return crc;
}, growable: false);

int crc64(List<int> bytes) {
  var crc = 0;
  for (final b in bytes) {
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}

/// Hash of a resource or type name: ASCII-lowercased UTF-8 bytes.
int crc64OfName(String name) {
  final bytes = utf8.encode(name);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b >= 0x41 && b <= 0x5A) bytes[i] = b + 0x20;
  }
  return crc64(bytes);
}

/// 16 hex digits of [v] read as unsigned 64-bit.
String hex64(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') +
    (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');

/// Unsigned 64-bit comparison (Dart ints are signed).
int ucmp(int a, int b) =>
    (a ^ 0x8000000000000000).compareTo(b ^ 0x8000000000000000);
