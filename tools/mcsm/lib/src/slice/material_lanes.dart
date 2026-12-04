import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';

/// The constants of one material that its surface's lanes read. These are the
/// scalars of its Base and Main buffers as `materialBuffers` fills them and
/// the scalar behind each pre-shader value.
class MaterialScalars {
  MaterialScalars(this.base, this.main, this.pre);

  /// BufferMaterialBase and BufferMaterialMain.
  final List<double> base, main;

  /// The buffer (0 Base, 1 Main) and scalar that each pre-shader value
  /// `preN.c` stands for, as [preShaderScalars] gives them.
  final Map<String, (int, int)> pre;

  /// Evaluates [n] in float32. [inputs] gives the scalar inputs it may read
  /// beyond the material, such as `s.uv0.0`. Throws [LaneError] for a texture
  /// read, an unknown input or an operator it lacks.
  double value(Lane n, [Map<String, double> inputs = const {}]) =>
      _f32(_value(n, inputs));

  double _value(Lane n, Map<String, double> inputs) {
    switch (n) {
      case LaneNum(:final value):
        return value;
      case LaneLeaf(:final name, :final component):
        if (name == 'B' || name == 'M') {
          final rows = name == 'B' ? base : main;
          if (component >= rows.length) {
            throw LaneError('$name.$component outside the buffer');
          }
          return rows[component];
        }
        if (pre[n.key] case (final b, final s)) {
          final rows = b == 0 ? base : main;
          if (s >= rows.length) throw LaneError('${n.key} outside the buffer');
          return rows[s];
        }
        return inputs[n.key] ?? (throw LaneError('input ${n.key}'));
      case LaneTex():
        throw LaneError('a texture read is not a constant');
      case LaneOp(:final op, :final args):
        final a = [for (final x in args) _f32(_value(x, inputs))];
        return switch ((op, a.length)) {
          ('+', 2) => a[0] + a[1],
          ('-', 2) => a[0] - a[1],
          ('*', 2) => a[0] * a[1],
          ('/', 2) => a[0] / a[1],
          ('neg', 1) => -a[0],
          ('?:', 3) => a[0] != 0 ? a[1] : a[2],
          ('>=', 2) => a[0] >= a[1] ? 1 : 0,
          ('>', 2) => a[0] > a[1] ? 1 : 0,
          ('<=', 2) => a[0] <= a[1] ? 1 : 0,
          ('<', 2) => a[0] < a[1] ? 1 : 0,
          ('==', 2) => a[0] == a[1] ? 1 : 0,
          ('clamp', 3) => math.min(math.max(a[0], a[1]), a[2]),
          ('min', 2) => math.min(a[0], a[1]),
          ('max', 2) => math.max(a[0], a[1]),
          ('abs', 1) => a[0].abs(),
          ('floor', 1) => a[0].floorToDouble(),
          ('ceil', 1) => a[0].ceilToDouble(),
          ('fract', 1) => a[0] - a[0].floorToDouble(),
          ('sqrt', 1) => math.sqrt(a[0]),
          ('inversesqrt', 1) => 1 / math.sqrt(a[0]),
          ('exp2', 1) => math.pow(2, a[0]).toDouble(),
          ('log2', 1) => math.log(a[0]) / math.ln2,
          ('pow', 2) => math.pow(a[0], a[1]).toDouble(),
          ('mix', 3) => a[0] + (a[1] - a[0]) * a[2],
          ('sin', 1) => math.sin(a[0]),
          ('cos', 1) => math.cos(a[0]),
          _ => throw LaneError('operator $op'),
        };
    }
  }
}

final _scratch = Float32List(1);

double _f32(double v) => (_scratch..[0] = v)[0];

/// The buffer (0 Base, 1 Main) and scalar of each pre-shader value that a
/// generated surface reads for the compiled [slot] (materialRecord), as
/// `preN.c`. The surface reads `preN.c` where the slot's pre-shader N writes
/// its result, and the renderer's pre-shader run writes the same scalars. The
/// last writer of a scalar wins in both.
Map<String, (int, int)> preShaderScalars(Map<String, Object?> slot) {
  final programs = (slot['preShaders'] as List? ?? const []).cast<Map>();
  final g = _preShaderGlsl(slot, (i) => 'in$i');
  if (g == null) return const {};
  final written = <(int, int), String>{};
  for (var k = 0; k < programs.length; k++) {
    final p = programs[k];
    final at = p['row'] as int;
    if (at < 0) continue;
    final type = p['value'] as int;
    final buffer = (p['flags'] as int) & 2 != 0 ? 0 : 1;
    for (var l = 0; l < (type < 4 ? type + 1 : 4); l++) {
      written[(buffer, at + l)] = '${g.results[k]}.$l';
    }
  }
  return {for (final MapEntry(:key, :value) in written.entries) value: key};
}

PreShaderGlsl? _preShaderGlsl(
  Map<String, Object?> slot,
  String Function(int) input,
) {
  final programs = (slot['preShaders'] as List? ?? const []).cast<Map>();
  if (programs.isEmpty) return null;
  final inputs = slot['inputs'] as int;
  return preShaderGlsl(
    base64Decode(slot['preShaderCode'] as String? ?? ''),
    [for (final p in programs) p['at'] as int],
    (i) => input(i < inputs ? i : -1),
    time: input(inputs),
  );
}

/// The pre-shader inputs that each pre-shader value of [slot] reads, through
/// the values it reads, as `preShaderInputs` gives them for a body.
Map<String, Set<int>> preShaderInputsOf(Map<String, Object?> slot) {
  final g = _preShaderGlsl(slot, (i) => 'IN($i)');
  final out = <String, Set<int>>{};
  for (final line in g?.lines ?? const <String>[]) {
    final m = RegExp(r'^vec4 (pre\d+) = (.*);$').firstMatch(line)!;
    out[m[1]!] = {
      for (final r in RegExp(r'IN\((\d+)\)').allMatches(m[2]!))
        int.parse(r[1]!),
      for (final p in RegExp(r'\b(pre\d+)\b').allMatches(m[2]!)) ...?out[p[1]!],
    };
  }
  return out;
}

/// Tests that the pre-shader values of a Mesh body ([values], the text
/// before its effect) are the ones that [slot]'s byte code gives. A body is
/// written once per material CRC from the first slot that has it, and
/// another material of that CRC may carry other constants in its byte code.
bool sameValues(String values, Map<String, Object?> slot) {
  final body = [
    for (final m in RegExp(
      r'^  (pre\d+) = (.*);$',
      multiLine: true,
    ).allMatches(values))
      '${m[1]} = ${m[2]}',
  ];
  final g = _preShaderGlsl(slot, (i) => 'IN($i)');
  if (g == null) return body.isEmpty;
  if (g.lines.length != body.length) return false;
  final rows = (slot['rows'] as List).cast<int>();
  final read = RegExp(r'uintBitsToFloat\(cb\d+\.data\[(\d+)\]\.([xyzw])\)');
  for (final size in rows.toSet()) {
    final first = (size + 3) ~/ 4 * 4;
    String named(String line) => line.replaceAllMapped(
      read,
      (m) => 'IN(${int.parse(m[1]!) * 4 + 'xyzw'.indexOf(m[2]!) - first})',
    );
    var same = true;
    for (var i = 0; i < body.length && same; i++) {
      final mine = g.lines[i]
          .substring('vec4 '.length, g.lines[i].length - 1)
          .replaceAll('IN(-1)', '0.0');
      same = named(body[i]) == mine;
    }
    if (same) return true;
  }
  return false;
}

/// Texture coordinates as an affine map of UV set [set], 0 or 1, with
/// `u' = a·u + b·v + c` and `v' = d·u + e·v + f`.
typedef UvAffine = ({int set, List<double> m});

/// [uv] as an affine map of `s.uv0` or `s.uv1` with the material's constants
/// [m]. Throws [LaneError] when it reads both sets or other inputs, or is not
/// affine.
UvAffine uvAffine(List<Lane> uv, MaterialScalars m) {
  int? set;
  void visit(Lane n) {
    if (n is LaneLeaf && (n.name == 's.uv0' || n.name == 's.uv1')) {
      final s = n.name == 's.uv0' ? 0 : 1;
      if (set != null && set != s) throw LaneError('two UV sets');
      set = s;
    } else if (n is LaneOp) {
      n.args.forEach(visit);
    }
  }

  {
    uv.forEach(visit);
    final name = 's.uv${set ?? 0}';
    List<double> at(double u, double v) => [
      for (final l in uv) m.value(l, {'$name.0': u, '$name.1': v}),
    ];
    final o = at(0, 0), x = at(1, 0), y = at(0, 1);
    final out = [
      x[0] - o[0],
      y[0] - o[0],
      o[0],
      x[1] - o[1],
      y[1] - o[1],
      o[1],
    ];
    // An affine map gives these points too.
    for (final (u, v) in const [(1.0, 1.0), (3.0, -2.0), (0.25, 0.5)]) {
      final p = at(u, v);
      final eu = out[0] * u + out[1] * v + out[2];
      final ev = out[3] * u + out[4] * v + out[5];
      if (!_near(p[0], eu) || !_near(p[1], ev)) throw LaneError('not affine');
    }
    return (set: set ?? 0, m: out);
  }
}

bool _near(double a, double b) =>
    (a - b).abs() <= 1e-5 * math.max(1, math.max(a.abs(), b.abs()));

/// [a] as `KHR_texture_transform` (offset, rotation, scale), or null when it
/// shears. The identity gives an empty map. The extension's matrix is
/// translation · rotation · scale with `u' = cos·sx·u − sin·sy·v + ox` and
/// `v' = sin·sx·u + cos·sy·v + oy`.
Map<String, Object?>? textureTransform(List<double> a) {
  final [m00, m01, ox, m10, m11, oy] = a;
  double sx, sy, r;
  if (m01 == 0 && m10 == 0) {
    (sx, sy, r) = (m00, m11, 0);
  } else {
    r = math.atan2(m10, m00);
    sx = math.sqrt(m00 * m00 + m10 * m10);
    final c = math.cos(r), s = math.sin(r);
    sy = c.abs() > s.abs() ? m11 / c : -m01 / s;
    if (!_near(-s * sy, m01) || !_near(c * sy, m11)) return null;
  }
  return {
    if (ox != 0 || oy != 0) 'offset': [ox, oy],
    if (r != 0) 'rotation': r,
    if (sx != 1 || sy != 1) 'scale': [sx, sy],
  };
}

/// Tests that the coordinates [uv], the affine map [a], read the six scalars
/// of a UV transform as the exe writes them, at the scalar offsets [rows] of
/// the material buffer [leaf] (`B` or `M`) whose values [buffer] holds. The
/// map is `u' = m00 u + m10 v + m30` and `v' = m01 u + m11 v + m31` with
/// `m00, m01, m10, m11` from the first offset and `m30, m31` from the second.
/// [formats/s2/materials.md "UV transforms"]
bool readsTransformRows(
  List<Lane> uv,
  UvAffine a,
  String leaf,
  List<int> rows,
  List<double> buffer,
) {
  final [r0, r1] = rows;
  if (r0 < 0 || r1 < 0 || r0 + 4 > buffer.length || r1 + 2 > buffer.length) {
    return false;
  }
  bool only(Lane n, Set<int> at) => switch (n) {
    LaneNum() => true,
    LaneLeaf(:final name) when name == 's.uv0' || name == 's.uv1' => true,
    LaneLeaf(:final name, :final component) =>
      name == leaf && at.contains(component),
    LaneOp(:final args) => args.every((x) => only(x, at)),
    LaneTex() => false,
  };
  if (!only(uv[0], {r0, r0 + 2, r1}) ||
      !only(uv[1], {r0 + 1, r0 + 3, r1 + 1})) {
    return false;
  }
  final words = [
    buffer[r0],
    buffer[r0 + 2],
    buffer[r1],
    buffer[r0 + 1],
    buffer[r0 + 3],
    buffer[r1 + 1],
  ];
  for (var i = 0; i < 6; i++) {
    if (!_near(a.m[i], words[i])) return false;
  }
  return true;
}
