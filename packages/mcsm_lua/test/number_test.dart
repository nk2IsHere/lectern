import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

// Expected values: float32 round trips and C "%.14g", as a float build of Lua
// 5.2.3 prints them (computed with Python's struct + '%.14g', which agree with
// the reference oracle; docs/formats/lua-runtime.md).
void main() {
  String s(num v) => numberToString(f32(v.toDouble()), LuaProfile.stock);

  test('%.14g of float32 values', () {
    expect(s(0.1), '0.10000000149012');
    expect(s(1 / 3), '0.33333334326744');
    expect(s(367345665), '367345664');
    expect(s(1e12), '999999995904');
    expect(s(-0.0), '-0');
    expect(s(1e15), '9.999999869911e+14');
    expect(s(1e-5), '9.9999997473788e-06');
    expect(s(123456789012), '123456790528');
    expect(s(3.14159), '3.1415901184082');
    expect(s(16777217), '16777216');
    expect(s(1e38), '9.9999996802857e+37');
    expect(s(2147483648), '2147483648');
    expect(s(0.7), '0.69999998807907');
    expect(s(100), '100');
    expect(s(-7.25), '-7.25');
    expect(s(0), '0');
    expect(s(0.0001), '9.9999997473788e-05');
    expect(s(1e-4 * 10), '0.0010000000474975');
  });

  test('float32 arithmetic', () {
    expect(
      numberToString(f32(f32(0.1) + f32(0.2)), LuaProfile.stock),
      '0.30000001192093',
    );
    expect(f32(16777216 + 1.0), 16777216);
    expect(luaMod(5.5, 2), 1.5);
    expect(luaMod(-5.5, 2), 0.5);
    expect(
      numberToString(luaMod(f32(0.3), f32(0.1)), LuaProfile.stock),
      '7.4505805969238e-09',
    );
    expect(f32(f32(3e38) * 10), double.infinity);
  });

  test('inf and NaN text per profile', () {
    expect(numberToString(double.infinity, LuaProfile.gameApp), '1.#INF');
    expect(
      numberToString(double.negativeInfinity, LuaProfile.gameApp),
      '-1.#INF',
    );
    expect(numberToString(double.infinity, LuaProfile.stock), 'inf');
    expect(numberToString(double.negativeInfinity, LuaProfile.stock), '-inf');
    final neg = ByteData(8)..setUint64(0, 0xFFF8000000000000);
    final pos = ByteData(8)..setUint64(0, 0x7FF8000000000000);
    expect(numberToString(neg.getFloat64(0), LuaProfile.gameApp), '-1.#IND');
    expect(numberToString(pos.getFloat64(0), LuaProfile.gameApp), '1.#QNAN');
    expect(numberToString(neg.getFloat64(0), LuaProfile.stock), '-nan');
    expect(numberToString(pos.getFloat64(0), LuaProfile.stock), 'nan');
    // Invalid operations give the x86 default NaN, as in the exe.
    expect(numberToString(f32(0.0 / 0.0), LuaProfile.gameApp), '-1.#IND');
  });

  test('decimal ties: half-even (macOS libc) vs half-up (old MSVC CRT)', () {
    final v = f32(12345 * math.pow(2, -15).toDouble()); // 0.376739501953125
    expect(numberToString(v, LuaProfile.stock), '0.37673950195312');
    expect(numberToString(v, LuaProfile.gameApp), '0.37673950195313');
    expect(cFormatF(0.125, 2, LuaProfile.stock), '0.12');
    expect(cFormatF(0.125, 2, LuaProfile.gameApp), '0.13');
    expect(cFormatF(0.5, 0, LuaProfile.stock), '0');
    expect(cFormatF(-0.001, 2, LuaProfile.stock), '-0.00');
  });

  test('C %e %f %g forms', () {
    expect(cFormatE(12345, 3, LuaProfile.stock), '1.234e+04');
    expect(cFormatE(5, 0, LuaProfile.stock), '5e+00');
    expect(cFormatE(0, 2, LuaProfile.stock), '0.00e+00');
    expect(cFormatG(100000, 6, LuaProfile.stock), '100000');
    expect(cFormatG(1000000, 6, LuaProfile.stock), '1e+06');
    expect(cFormatG(0.0001, 6, LuaProfile.stock), '0.0001');
    expect(cFormatG(1, 6, LuaProfile.stock, alt: true), '1.00000');
    expect(cFormatF(99.996, 2, LuaProfile.stock), '100.00');
    expect(cFormatF(1e20, 0, LuaProfile.stock), '100000000000000000000');
  });

  test('string to number', () {
    expect(stringToNumber('10'), 10);
    expect(stringToNumber('  10  '), 10);
    expect(stringToNumber('\t10\n'), 10);
    expect(stringToNumber('0x10'), 16);
    expect(stringToNumber('0X1p4'), 16);
    expect(stringToNumber('1e2'), 100);
    expect(stringToNumber('.5'), 0.5);
    expect(stringToNumber('5.'), 5);
    expect(stringToNumber('-0x.8'), -0.5);
    expect(stringToNumber('+3'), 3);
    expect(stringToNumber('1E+2'), 100);
    expect(stringToNumber('0.1'), f32(0.1));
    expect(stringToNumber('1e39'), double.infinity);
    for (final bad in [
      '',
      '  ',
      '1e',
      'inf',
      'nan',
      '0x',
      'abc',
      '1 2',
      '0x1p',
      '.',
      '-',
      'e5',
    ]) {
      expect(stringToNumber(bad), isNull, reason: bad);
    }
  });

  test('integer conversions', () {
    expect(numberToInt(2.9, LuaProfile.gameApp), 2);
    expect(numberToInt(-2.9, LuaProfile.gameApp), -2);
    expect(numberToInt(3e9, LuaProfile.gameApp), -2147483648);
    expect(numberToInt(3e9, LuaProfile.stock), -2147483648);
    expect(numberToInt(2147483648, LuaProfile.stock), -2147483648);
    expect(numberToInt(-2147483648, LuaProfile.stock), -2147483648);
    expect(numberToUnsigned(-1), 4294967295);
    expect(numberToUnsigned(4294967296 + 5), 5);
    expect(numberToUnsigned(3.7), 3);
  });

  test(
    "gameApp's CRT prints 3-digit exponents (exe _cftoe 0xb63042, template e+000)",
    () {
      String g(num v) => numberToString(f32(v.toDouble()), LuaProfile.gameApp);
      expect(g(1e-5), '9.9999997473788e-006');
      expect(g(1e15), '9.999999869911e+014');
      expect(
        cFormatE(12345, 3, LuaProfile.gameApp),
        '1.235e+004',
      ); // tie: MSVC rounds half-up
      expect(
        numberToString(f32(1e-5), LuaProfile.stock),
        '9.9999997473788e-06',
      );
    },
  );

  test(
    "gameApp special values through %f/%e precision (old MSVC CRT; INFERRED)",
    () {
      final neg = ByteData(8)..setUint64(0, 0xFFF8000000000000);
      expect(cFormatF(double.infinity, 6, LuaProfile.gameApp), '1.#INF00');
      expect(
        cFormatF(double.negativeInfinity, 6, LuaProfile.gameApp),
        '-1.#INF00',
      );
      expect(cFormatF(neg.getFloat64(0), 6, LuaProfile.gameApp), '-1.#IND00');
      expect(cFormatE(double.infinity, 6, LuaProfile.gameApp), '1.#INF00e+000');
      expect(cFormatF(double.infinity, 2, LuaProfile.gameApp), '1.#J');
      expect(numberToString(double.infinity, LuaProfile.gameApp), '1.#INF');
    },
  );

  test(
    '% follows the exe x87 sequence at 53-bit precision (a/b in double)',
    () {
      expect(
        numberToString(luaMod(1, f32(0.1)), LuaProfile.stock),
        '0.099999986588955',
      );
      expect(
        numberToString(luaMod(f32(0.7), f32(0.1)), LuaProfile.stock),
        '0.099999979138374',
      );
      expect(luaMod(-5.5, 2), 0.5);
    },
  );
}
