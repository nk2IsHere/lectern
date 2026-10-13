import 'dart:convert';

/// Telltale Symbols: CRC-64/ECMA-182 (poly 0x42F0E1EBA9EA3693, init 0,
/// MSB-first) of the ASCII-lowercased UTF-8 name (docs/formats/ttarch2.md).
const int _poly = 0x42F0E1EBA9EA3693;

final List<int> _table = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0 ? (crc << 1) ^ _poly : crc << 1;
  }
  return crc;
}, growable: false);

final _hexCache = <String, String>{};
final _keyCache = <String, int>{};

int _crc(String name) {
  var crc = 0;
  for (var b in utf8.encode(name)) {
    if (b >= 0x41 && b <= 0x5A) b += 0x20;
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}

/// [name]'s Symbol as a 64-bit int (the CRC64 [symbolOf] prints), memoised:
/// property keys are hashed from the same few hundred names every frame.
int symbolKey(String name) => _keyCache[name] ??= _crc(name);

/// [name]'s Symbol as 16 hex digits, the form the slice JSON uses
/// (memoised).
String symbolOf(String name) => _hexCache[name] ??= () {
  final crc = symbolKey(name);
  return (crc >>> 32).toRadixString(16).padLeft(8, '0') +
      (crc & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}();

final _lowerCache = <String, String>{};

/// [s] lowercased, memoised: agent and file names are lowercased for every
/// lookup, thousands of times a frame, and each `toLowerCase` allocates
/// (perf C1). Names come from the data, so the cache stays bounded.
String lowerName(String s) => _lowerCache[s] ??= s.toLowerCase();
