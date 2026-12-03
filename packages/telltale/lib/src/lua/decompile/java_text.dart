import 'dart:typed_data';

/// The text of numbers and the character classes as unluac's JVM gives them.
/// The views keep unluac's text byte for byte. The decompiler reproduces
/// `Float.toString`, `Double.toString`, `Math.round` and `Character.isLetter`
/// of Java 19 and later. [SRC unluac 1b2bfed]

const _intMin = -2147483648, _intMax = 2147483647;

/// Java's `(int) x` for a double, which saturates and maps NaN to 0.
int javaIntCast(double x) {
  if (x.isNaN) return 0;
  if (x >= 2147483647.0) return _intMax;
  if (x <= -2147483648.0) return _intMin;
  return x.truncate();
}

/// Java's `(long) x` for a double.
int javaLongCast(double x) {
  if (x.isNaN) return 0;
  if (x >= 9223372036854775807.0) return 0x7FFFFFFFFFFFFFFF;
  if (x <= -9223372036854775808.0) return -0x8000000000000000;
  return x.truncate();
}

/// Java's `Math.round(double)`, the nearest long with ties up, saturated.
int javaRoundLong(double x) {
  if (x.isNaN) return 0;
  final f = x.floorToDouble();
  final r = x - f >= 0.5 ? f + 1 : f;
  return javaLongCast(r);
}

/// Java's `Math.round(float)`, the nearest int with ties up, saturated.
int javaRoundInt(double x) {
  if (x.isNaN) return 0;
  final f = x.floorToDouble();
  final r = x - f >= 0.5 ? f + 1 : f;
  return javaIntCast(r);
}

/// The text of a 4-byte Lua number as unluac's `LFloatNumber` prints it.
String luaFloatText(double v) {
  if (v == _toFloat(javaRoundInt(v).toDouble())) {
    return javaIntCast(v).toString();
  }
  return javaFloatToString(v);
}

/// The text of an 8-byte Lua number as unluac's `LDoubleNumber` prints it.
String luaDoubleText(double v) {
  if (v == javaRoundLong(v).toDouble()) return javaLongCast(v).toString();
  return javaDoubleToString(v);
}

double _toFloat(double x) => (Float32List(1)..[0] = x)[0];

/// Java's `Float.toString` of the float [v].
String javaFloatToString(double v) => _javaText(v, single: true);

/// Java's `Double.toString`.
String javaDoubleToString(double v) => _javaText(v, single: false);

String _javaText(double v, {required bool single}) {
  if (v.isNaN) return 'NaN';
  if (v.isInfinite) return v > 0 ? 'Infinity' : '-Infinity';
  if (v == 0) return (1 / v).isNegative ? '-0.0' : '0.0';
  final neg = v < 0;
  final (c, q) = _shortest(v.abs(), single);
  final s = c.toString();
  final e = q + s.length - 1;
  final String body;
  if (e >= -3 && e < 7) {
    if (e >= 0) {
      final whole = s.length > e + 1
          ? s.substring(0, e + 1)
          : s.padRight(e + 1, '0');
      final frac = s.length > e + 1 ? s.substring(e + 1) : '0';
      body = '$whole.$frac';
    } else {
      body = '0.${'0' * (-e - 1)}$s';
    }
  } else {
    body = '${s[0]}.${s.length > 1 ? s.substring(1) : '0'}E$e';
  }
  return neg ? '-$body' : body;
}

/// An exact positive rational num/den.
class _Q {
  _Q(this.num, this.den);
  final BigInt num, den;
  int compareTo(_Q o) => (num * o.den).compareTo(o.num * den);
  _Q operator +(_Q o) => _Q(num * o.den + o.num * den, den * o.den);
  _Q operator -(_Q o) => _Q(num * o.den - o.num * den, den * o.den);
  _Q half() => _Q(num, den * BigInt.two);
  _Q abs() => num.isNegative ? _Q(-num, den) : this;
}

_Q _exact(double x) {
  final b = ByteData(8)..setFloat64(0, x);
  final bits = b.getUint64(0);
  final exp = (bits >> 52) & 0x7FF;
  var mant = bits & 0xFFFFFFFFFFFFF;
  var e = exp - 1075;
  if (exp == 0) {
    e = -1074;
  } else {
    mant |= 1 << 52;
  }
  final m = BigInt.from(mant);
  return e >= 0 ? _Q(m << e, BigInt.one) : _Q(m, BigInt.one << -e);
}

_Q _decimal(BigInt c, int q) => q >= 0
    ? _Q(c * BigInt.from(10).pow(q), BigInt.one)
    : _Q(c, BigInt.from(10).pow(-q));

/// The neighbours of the positive [v] in its own format.
(double, double) _neighbours(double v, bool single) {
  if (single) {
    final f = Float32List(1)..[0] = v;
    final i = Uint32List.view(f.buffer);
    final bits = i[0];
    i[0] = bits - 1;
    final lo = f[0];
    i[0] = bits + 1;
    return (lo, f[0]);
  }
  final f = Float64List(1)..[0] = v;
  final i = Uint64List.view(f.buffer);
  final bits = i[0];
  i[0] = bits - 1;
  final lo = f[0];
  i[0] = bits + 1;
  return (lo, f[0]);
}

/// The decimal c·10^q that Java prints for the positive [v]. It is the
/// shortest that rounds to [v], with one or two digits when one suffices,
/// the closest to [v] among those and the one with an even last digit on a
/// tie.
(BigInt, int) _shortest(double v, bool single) {
  final x = _exact(v);
  final (lo, hi) = _neighbours(v, single);
  final low = (x + _exact(lo)).half();
  // Above the largest finite value the gap is the one below it.
  final high = hi.isFinite
      ? (x + _exact(hi)).half()
      : x + (x - _exact(lo)).half();
  final evenSignificand = single
      ? (Uint32List.view((Float32List(1)..[0] = v).buffer)[0] & 1) == 0
      : (Uint64List.view((Float64List(1)..[0] = v).buffer)[0] & 1) == 0;
  bool inRange(_Q d) {
    final a = d.compareTo(low), b = d.compareTo(high);
    if (a > 0 && b < 0) return true;
    return (a == 0 || b == 0) && evenSignificand;
  }

  final top = v.toStringAsExponential(0);
  final e10 = int.parse(top.substring(top.indexOf('e') + 1));
  final found = <(BigInt, int, int)>[];
  for (var p = 1; p <= 18; p++) {
    for (final q in [e10 - p + 1, e10 - p]) {
      final scale = _decimal(BigInt.one, q);
      final c = (x.num * scale.den) ~/ (x.den * scale.num);
      for (final k in [c, c + BigInt.one]) {
        if (k == BigInt.zero) continue;
        if (!inRange(_decimal(k, q))) continue;
        var cc = k, qq = q;
        while (cc % BigInt.from(10) == BigInt.zero) {
          cc ~/= BigInt.from(10);
          qq++;
        }
        found.add((cc, qq, cc.toString().length));
      }
    }
    if (found.isNotEmpty) break;
  }
  var m = found.map((f) => f.$3).reduce((a, b) => a < b ? a : b);
  final Iterable<(BigInt, int, int)> pool;
  if (m >= 2) {
    pool = found.where((f) => f.$3 == m);
  } else {
    // One digit suffices, and the two-digit decimals around v compete too.
    m = 1;
    final more = <(BigInt, int, int)>[...found.where((f) => f.$3 == 1)];
    final q = e10 - 1;
    final scale = _decimal(BigInt.one, q);
    final c = (x.num * scale.den) ~/ (x.den * scale.num);
    for (final k in [c, c + BigInt.one]) {
      if (k == BigInt.zero || !inRange(_decimal(k, q))) continue;
      var cc = k, qq = q;
      while (cc % BigInt.from(10) == BigInt.zero) {
        cc ~/= BigInt.from(10);
        qq++;
      }
      more.add((cc, qq, cc.toString().length));
    }
    pool = more;
  }
  (BigInt, int)? best;
  _Q? bestDist;
  for (final (c, q, _) in pool) {
    final d = (_decimal(c, q) - x).abs();
    final cmp = bestDist == null ? -1 : d.compareTo(bestDist);
    if (cmp < 0 || (cmp == 0 && c.isEven && !best!.$1.isEven)) {
      best = (c, q);
      bestDist = d;
    }
  }
  return best!;
}

/// Java's `Character.isLetter` for a character code below 256.
bool javaIsLetter(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0xAA ||
    c == 0xB5 ||
    c == 0xBA ||
    (c >= 0xC0 && c <= 0xFF && c != 0xD7 && c != 0xF7);

/// Java's `Character.isDigit` for a character code below 256.
bool javaIsDigit(int c) => c >= 0x30 && c <= 0x39;
