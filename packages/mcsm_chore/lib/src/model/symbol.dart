import 'dart:convert';

/// Telltale Symbols: CRC-64/ECMA-182 (poly 0x42F0E1EBA9EA3693, init 0,
/// MSB-first) of the ASCII-lowercased UTF-8 name (see
/// formats/telltale/archives.md).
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
String symbolOf(String name) => _hexCache[name] ??= _symbolHex(name);

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
String _symbolHex(String name) {
  final crc = symbolKey(name);
  return (crc >>> 32).toRadixString(16).padLeft(8, '0') +
      (crc & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}

final _hex16 = RegExp(r'^[0-9a-f]{16}$');

/// The Symbol of [prefix] + [suffix] (16 hex), where [prefix] may be a
/// name or a 16-hex Symbol whose name the slice doesn't know (e.g. a prop
/// skeleton's joint stored as `632fd7a5765ba466` for "root"): the CRC has
/// init 0 and no final xor, so crc(a + b) continues from crc(a) over b.
String symbolOfConcat(String prefix, String suffix) {
  if (!_hex16.hasMatch(prefix)) return symbolOf('$prefix$suffix');
  var crc =
      (int.parse(prefix.substring(0, 8), radix: 16) << 32) |
      int.parse(prefix.substring(8), radix: 16);
  for (var b in utf8.encode(suffix)) {
    if (b >= 0x41 && b <= 0x5A) b += 0x20;
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return (crc >>> 32).toRadixString(16).padLeft(8, '0') +
      (crc & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}

final _lowerCache = <String, String>{};

/// [s] lowercased, memoised: agent and file names are lowercased for every
/// lookup, thousands of times a frame, and each `toLowerCase` allocates
/// (perf). Names come from the data, so the cache stays bounded.
String lowerName(String s) => _lowerCache[s] ??= s.toLowerCase();
