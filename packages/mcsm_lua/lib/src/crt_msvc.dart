// The old static MSVC CRT under GameApp.exe's Lua (docs/formats/telltale/
// lua-runtime.md, "The C runtime's text").

import 'dart:typed_data';

import 'package:prismarine_lua/prismarine_lua.dart';

final _bits = ByteData(8);

bool _signBit(double v) {
  _bits.setFloat64(0, v);
  return _bits.getUint8(0) & 0x80 != 0;
}

/// The old MSVC CRT formats inf/NaN as the digit string "1#INF" (or "1#IND",
/// "1#QNAN") with the usual precision and half-up rounding on characters:
/// `%f` of inf is `1.#INF00`, `%.2f` is `1.#J`. INFERRED from that CRT's
/// documented behaviour; the 3-digit exponent template is traced.
String _msvcSpecial(double v, int prec, bool alt) {
  final neg = _signBit(v);
  final body = v.isInfinite ? '#INF' : (neg ? '#IND' : '#QNAN');
  var lead = 0x31; // '1'
  final digits = body.padRight(prec + 1, '0').codeUnits.toList();
  final frac = digits.sublist(0, prec);
  if (digits[prec] >= 0x35) {
    if (prec == 0) {
      lead++;
    } else {
      frac[prec - 1]++;
    }
  }
  final sign = neg ? '-' : '';
  final f = prec > 0 || alt ? '.${String.fromCharCodes(frac)}' : '';
  return '$sign${String.fromCharCode(lead)}$f';
}

/// GameApp.exe's static MSVC CRT: 17 significant digits rounded half up,
/// three-digit exponents, `1.#INF` and friends, a 32-bit `long` and
/// `size_t`, `%08X` pointers and the ANSI strftime conversions.
class MsvcRuntime extends LuaCRuntime {
  const MsvcRuntime();

  @override
  bool get halfEven => false;

  // The exe's old MSVC CRT writes at least 3 exponent digits (see
  // formats/telltale/lua-runtime.md, "The C runtime's text").
  @override
  int get exponentDigits => 3;

  /// 17 significant digits rounded half up, then zeros. INFERRED from that
  /// CRT's documented behaviour (pre-VS2015 printf), not traced in
  /// GameApp.exe.
  @override
  (String, int) digits(double v) {
    var (d, point) = exactDigits(v);
    if (d.length > 17) {
      final (r, carry) = roundDigits(d, 17, false);
      d = r;
      point += carry;
      var end = d.length;
      while (end > 1 && d.codeUnitAt(end - 1) == 0x30) {
        end--;
      }
      d = d.substring(0, end);
    }
    return (d, point);
  }

  @override
  String nonFiniteText(double v, {bool upper = false}) {
    final neg = _signBit(v);
    return v.isNaN
        ? (neg ? '-1.#IND' : '1.#QNAN')
        : (neg ? '-1.#INF' : '1.#INF');
  }

  @override
  String? specialText(
    double v,
    int prec,
    int conv, {
    bool upper = false,
    bool alt = false,
  }) => switch (conv) {
    0x65 => '${_msvcSpecial(v, prec, alt)}${upper ? 'E' : 'e'}+000',
    0x66 => _msvcSpecial(v, prec, alt),
    // %g of a special value takes the %f form (exponent 0), then drops
    // trailing zeros as usual.
    _ =>
      alt
          ? _msvcSpecial(v, prec - 1, alt)
          : stripZeros(_msvcSpecial(v, prec - 1, alt)),
  };

  /// `(long)n`: `_ftol`, 0x80000000 out of range.
  @override
  int toLong(double n) => msvcLong(n);

  @override
  double toULong(double n) => msvcULong(n);

  // MAXSIZE is (~(size_t)0) >> 1: 32-bit in GameApp.exe.
  @override
  int get sizeMax => 0x7FFFFFFF;

  @override
  String pointerText(int id) => msvcPointer(id, 8);

  @override
  bool get posixDate => false;
}

/// C `(long)n` of the exes' 32-bit `long` (`_ftol`, `cvttss2si`):
/// 0x80000000 out of range.
int msvcLong(double n) {
  if (n.isNaN || n >= 2147483648.0 || n <= -2147483649.0) return -2147483648;
  return n.truncate();
}

/// C `(unsigned long)n` of the exes' 32-bit `long`, as a double.
double msvcULong(double n) {
  if (n.isNaN || n.abs() >= 9223372036854775808.0) return 0;
  return (n.truncate() & 0xFFFFFFFF).toDouble();
}

/// `%p` of the MSVC C runtimes: [digits] upper-case hex digits.
String msvcPointer(int id, int digits) =>
    id.toRadixString(16).toUpperCase().padLeft(digits, '0');
