// Telltale Symbols: CRC-64/ECMA-182 (poly 0x42F0E1EBA9EA3693, init 0,
// MSB-first, no final xor) of the ASCII-lowercased bytes (see
// formats/telltale/archives.md, "TTA4 table"). The same as mcsm_chore's
// symbolOf, kept here so this package depends on nothing of ours.
import 'dart:convert';

const int _poly = 0x42F0E1EBA9EA3693;

final List<int> _table = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0 ? (crc << 1) ^ _poly : crc << 1;
  }
  return crc;
}, growable: false);

/// The Symbol of [name] (case-insensitive).
int symbolOf(String name) {
  var crc = 0;
  for (var b in utf8.encode(name)) {
    if (b >= 0x41 && b <= 0x5A) b += 0x20;
    crc = _table[((crc >>> 56) ^ b) & 0xFF] ^ (crc << 8);
  }
  return crc;
}
