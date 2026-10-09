import 'dart:typed_data';

import 'blowfish_tables.dart';

/// Blowfish in ECB mode over little-endian 32-bit words, as Telltale uses it.
///
/// [telltale] selects the modified variant used by MCSM S1 and S2 (ttarchext
/// "version 7"): S0[118] is byte-swapped before keying, and encryption rounds
/// 1-4 use P3, P4, P1, P2. Key expansion always uses the standard round order.
/// See docs/formats/ttarch2.md.
class Blowfish {
  Blowfish(List<int> key, {this.telltale = false})
    : _order = telltale ? _telltaleOrder : _standardOrder {
    if (key.isEmpty || key.length > 72) {
      throw ArgumentError('Blowfish key length ${key.length}');
    }
    _p.setAll(0, blowfishInitP);
    _s.setAll(0, blowfishInitS);
    if (telltale) _s[118] = 0xC29E5C5E;
    var k = 0;
    for (var i = 0; i < 18; i++) {
      var d = 0;
      for (var j = 0; j < 4; j++) {
        d = (d << 8) | key[k];
        k = (k + 1) % key.length;
      }
      _p[i] ^= d;
    }
    var l = 0, r = 0;
    for (var i = 0; i < 18; i += 2) {
      (l, r) = _encrypt(l, r, _standardOrder);
      _p[i] = l;
      _p[i + 1] = r;
    }
    for (var i = 0; i < 1024; i += 2) {
      (l, r) = _encrypt(l, r, _standardOrder);
      _s[i] = l;
      _s[i + 1] = r;
    }
    _decOrder = [17, 16, for (var i = 15; i >= 2; i--) _order[i]];
  }

  static const _standardOrder = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
  ];
  static const _telltaleOrder = [
    0, 3, 4, 1, 2, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
  ];

  final bool telltale;
  final List<int> _order;
  late final List<int> _decOrder;
  final _p = Uint32List(18);
  final _s = Uint32List(1024);

  int _f(int x) =>
      (((_s[x >>> 24] + _s[256 + ((x >>> 16) & 0xFF)]) ^
              _s[512 + ((x >>> 8) & 0xFF)]) +
          _s[768 + (x & 0xFF)]) &
      0xFFFFFFFF;

  (int, int) _encrypt(int l, int r, List<int> order) {
    for (var i = 0; i < 16; i += 2) {
      l ^= _p[order[i]];
      r ^= _f(l);
      r ^= _p[order[i + 1]];
      l ^= _f(r);
    }
    return (r ^ _p[17], l ^ _p[16]);
  }

  (int, int) encryptWords(int l, int r) => _encrypt(l, r, _order);

  (int, int) decryptWords(int l, int r) {
    final d = _decOrder;
    for (var i = 0; i < 16; i += 2) {
      l ^= _p[d[i]];
      r ^= _f(l);
      r ^= _p[d[i + 1]];
      l ^= _f(r);
    }
    return (r ^ _p[_order[0]], l ^ _p[_order[1]]);
  }

  Uint8List encrypt(Uint8List data) => _ecb(data, encryptWords);
  Uint8List decrypt(Uint8List data) => _ecb(data, decryptWords);

  Uint8List _ecb(Uint8List data, (int, int) Function(int, int) op) {
    final out = Uint8List.fromList(data);
    final bd = ByteData.sublistView(out);
    for (var o = 0; o + 8 <= out.length; o += 8) {
      final (a, b) = op(
        bd.getUint32(o, Endian.little),
        bd.getUint32(o + 4, Endian.little),
      );
      bd.setUint32(o, a, Endian.little);
      bd.setUint32(o + 4, b, Endian.little);
    }
    return out;
  }
}
