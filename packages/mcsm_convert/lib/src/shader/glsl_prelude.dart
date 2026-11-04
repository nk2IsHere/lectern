/// The helper functions a translated shader calls, written only when used.
///
/// Each helper states one D3D rule GLSL leaves undefined or defines
/// differently [SRC D3D11 functional specification]; the forms follow what
/// DXVK emits for the same instruction, since the oracle runs DXVK's SPIR-V
/// [LOCAL DXVK shader dumps]. NaN tests look at the bits so that a compiler's
/// fast-math assumptions cannot remove them.
class GlslPrelude {
  /// [exact]: D3D's NaN rules for min, max and saturate, as DXVK keeps them.
  /// Without it they are the plain GLSL forms, which Metal compiles to a
  /// single instruction (formats/s2/shaders.md "Backend settings"); a
  /// saturate still maps NaN to 0, as a compare that keeps it from
  /// spreading.
  GlslPrelude({this.exact = true});
  final bool exact;
  final _used = <String>{};

  /// A call of helper [name] at [n] lanes.
  String call(String name, int n, List<String> args) {
    _used.add('$name/$n');
    return '$name(${args.join(', ')})';
  }

  bool get isEmpty => _used.isEmpty;

  String text() {
    final out = StringBuffer();
    final names = _used.toList()..sort();
    final done = <String>{};
    void add(String key) {
      if (!done.add(key)) return;
      final [name, ns] = key.split('/');
      final n = int.parse(ns);
      final fast = exact ? null : _fastTemplate(name, n);
      if (fast != null) {
        out.writeln(fast);
        return;
      }
      for (final dep in _deps[name] ?? const <String>[]) {
        add('$dep/$n');
      }
      out.writeln(_template(name, n));
    }

    for (final k in names) {
      add(k);
    }
    return out.toString();
  }

  static const _deps = {
    'dxMin': ['dxIsNan'],
    'dxMax': ['dxIsNan'],
    'dxSat': ['dxMin', 'dxMax'],
    'dxFtoi': ['dxIsNan'],
    'dxFtou': ['dxMax'],
  };

  /// The fast forms of the NaN-ruled helpers; null for the others.
  static String? _fastTemplate(String name, int n) {
    final f = n == 1 ? 'float' : 'vec$n';
    return switch (name) {
      'dxMin' => '$f dxMin($f a, $f b) { return min(a, b); }',
      'dxMax' => '$f dxMax($f a, $f b) { return max(a, b); }',
      'dxSat' =>
        n == 1
            ? 'float dxSat(float x) { return x > 0.0 ? min(x, 1.0) : 0.0; }'
            : '$f dxSat($f x) { return mix($f(0.0), min(x, $f(1.0)), greaterThan(x, $f(0.0))); }',
      _ => null,
    };
  }

  static String _template(String name, int n) {
    final f = n == 1 ? 'float' : 'vec$n';
    final u = n == 1 ? 'uint' : 'uvec$n';
    final i = n == 1 ? 'int' : 'ivec$n';
    final b = n == 1 ? 'bool' : 'bvec$n';
    String sel(String no, String yes, String c) =>
        n == 1 ? '($c ? $yes : $no)' : 'mix($no, $yes, $c)';
    String gt(String a, String c) =>
        n == 1 ? '($a > $c)' : 'greaterThan($a, $c)';
    String lt(String a, String c) => n == 1 ? '($a < $c)' : 'lessThan($a, $c)';
    return switch (name) {
      // Exponent all ones and a non-zero mantissa.
      'dxIsNan' =>
        '$b dxIsNan($f x) { return ${gt('(floatBitsToUint(x) & $u(0x7fffffffu))', '$u(0x7f800000u)')}; }',
      // D3D min/max return the other operand when one is NaN (DXVK: NMin/NMax).
      'dxMin' =>
        '$f dxMin($f a, $f b) { return ${sel(sel('min(a, b)', 'a', 'dxIsNan(b)'), 'b', 'dxIsNan(a)')}; }',
      'dxMax' =>
        '$f dxMax($f a, $f b) { return ${sel(sel('max(a, b)', 'a', 'dxIsNan(b)'), 'b', 'dxIsNan(a)')}; }',
      // _sat: NaN becomes 0 (DXVK: NClamp(x, 0, 1)).
      'dxSat' => '$f dxSat($f x) { return dxMin(dxMax(x, $f(0.0)), $f(1.0)); }',
      // ftoi: NaN → 0, out of range → INT_MIN/INT_MAX (D3D11 3.2.3.1).
      'dxFtoi' =>
        '$i dxFtoi($f x) { $i r = $i(x); r = ${sel('r', '$i(0x7fffffff)', gt('x', '$f(2147483520.0)'))}; '
            'r = ${sel('r', '$i(int(0x80000000u))', lt('x', '$f(-2147483648.0)'))}; '
            'return ${sel('r', '$i(0)', 'dxIsNan(x)')}; }',
      // ftou: NaN and negatives → 0, above range → UINT_MAX.
      'dxFtou' =>
        '$u dxFtou($f x) { $u r = $u(dxMax(x, $f(0.0))); return ${sel('r', '$u(0xffffffffu)', gt('x', '$f(4294967040.0)'))}; }',
      // Bit-field ops take width and offset modulo 32; a field past bit 31 is
      // a plain shift (D3D11 22.13).
      'dxUbfe' =>
        'uint dxUbfe(uint w, uint o, uint x) { w &= 31u; o &= 31u; '
            'if (w == 0u) return 0u; if (w + o < 32u) return bitfieldExtract(x, int(o), int(w)); return x >> o; }',
      'dxIbfe' =>
        'int dxIbfe(uint w, uint o, int x) { w &= 31u; o &= 31u; '
            'if (w == 0u) return 0; if (w + o < 32u) return bitfieldExtract(x, int(o), int(w)); return x >> int(o); }',
      'dxBfi' =>
        'uint dxBfi(uint w, uint o, uint x, uint y) { w &= 31u; o &= 31u; '
            'uint m = ((1u << w) - 1u) << o; return ((x << o) & m) | (y & ~m); }',
      // firstbit_hi/shi count from the most significant bit; none → ~0.
      'dxFirstbitHi' =>
        'uint dxFirstbitHi(uint x) { return x == 0u ? 0xffffffffu : uint(31 - findMSB(x)); }',
      'dxFirstbitShi' =>
        'uint dxFirstbitShi(int x) { int m = findMSB(x); return m < 0 ? 0xffffffffu : uint(31 - m); }',
      // udiv by zero gives ~0 for quotient and remainder.
      'dxUdiv' =>
        'uint dxUdiv(uint a, uint b) { return b == 0u ? 0xffffffffu : a / b; }',
      'dxUrem' =>
        'uint dxUrem(uint a, uint b) { return b == 0u ? 0xffffffffu : a % b; }',
      'dxF32to16' =>
        'uint dxF32to16(float x) { return packHalf2x16(vec2(x, 0.0)) & 0xffffu; }',
      'dxF16to32' =>
        'float dxF16to32(uint x) { return unpackHalf2x16(x & 0xffffu).x; }',
      _ => throw StateError('no helper $name'),
    };
  }
}
