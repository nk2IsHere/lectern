import 'dart:math' as math;
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// The two direction bases Minecraft2.exe's Enlighten solvers read from its
/// constant data (formats/s2/enlighten.md "The irradiance solve", "The probe
/// solve"), 256 float4 each (4096 bytes): the irradiance solve's (d, 1) and
/// the probe solve's (1, d), the same 255 unit directions d after a special
/// entry 0 ((0, 0, 0, 1) and (1, 0, 0, 0)). The slicer copies them into the
/// slice so the runtime needs no exe.
typedef EnlightenBasis = ({Uint8List solve, Uint8List probe});

/// Finds both tables in the exe's bytes by their shape (no address: public
/// code names none): a 16-byte-aligned run of 256 entries with entry 0 =
/// (0, 0, 0, 1), entry 1 = (0, 0, −1, 1), every w = 1 and every later xyz of
/// unit length; then a run (1, d) of the same directions. The exe holds
/// identical copies of each (one per compilation unit that uses it);
/// throws [TelltaleFormatError] unless at least one is found and all are
/// equal.
EnlightenBasis findEnlightenBasis(Uint8List exe) {
  final bd = ByteData.sublistView(exe);
  double f(int o) => bd.getFloat32(o, Endian.little);
  bool row(int o, double x, double y, double z, double w) =>
      f(o) == x && f(o + 4) == y && f(o + 8) == z && f(o + 12) == w;

  final solve = <int>[];
  final probe = <int>[];
  for (var o = 0; o + 4096 <= exe.length; o += 16) {
    if (row(o, 0, 0, 0, 1) && row(o + 16, 0, 0, -1, 1)) solve.add(o);
    if (row(o, 1, 0, 0, 0) && row(o + 16, 1, 0, 0, -1)) probe.add(o);
  }
  bool unitRows(int o, int lane, double fixed) {
    for (var i = 1; i < 256; i++) {
      final e = o + 16 * i;
      final v = [for (var c = 0; c < 4; c++) f(e + 4 * c)];
      if (v[lane] != fixed) return false;
      final d = [
        for (var c = 0; c < 4; c++)
          if (c != lane) v[c],
      ];
      final len = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
      if ((len - 1).abs() > 1e-5) return false;
    }
    return true;
  }

  final s = _equalCopies(
    exe,
    solve.where((o) => unitRows(o, 3, 1)).toList(),
    'solve',
  );
  // The probe basis holds the same directions, moved one lane over.
  final p = probe.where((o) {
    for (var i = 1; i < 256; i++) {
      for (var c = 0; c < 3; c++) {
        if (bd.getUint32(o + 16 * i + 4 + 4 * c, Endian.little) !=
            bd.getUint32(s + 16 * i + 4 * c, Endian.little)) {
          return false;
        }
      }
      if (f(o + 16 * i) != 1) return false;
    }
    return true;
  }).toList();
  final pr = _equalCopies(exe, p, 'probe');
  return (
    solve: Uint8List.fromList(exe.sublist(s, s + 4096)),
    probe: Uint8List.fromList(exe.sublist(pr, pr + 4096)),
  );
}

/// The first of [at] once every copy there holds the same 4096 bytes.
int _equalCopies(Uint8List exe, List<int> at, String what) {
  if (at.isEmpty) throw TelltaleFormatError('Enlighten $what basis not found');
  for (final o in at.skip(1)) {
    for (var i = 0; i < 4096; i++) {
      if (exe[o + i] != exe[at.first + i]) {
        throw TelltaleFormatError('Enlighten $what basis: copies differ');
      }
    }
  }
  return at.first;
}
