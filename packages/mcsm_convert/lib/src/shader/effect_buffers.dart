/// The effects' constant buffers (`lib/effects/buffers.glsl`): what each block
/// declares, and generated code's row reads spelled as its members.
class EffectBuffers {
  EffectBuffers.parse(String text) {
    for (final m in RegExp(
      r'uniform (\w+) \{([^}]*)\} (\w+);',
    ).allMatches(text)) {
      declarations[m[1]!] = m[0]!;
      _instances[m[3]!] = m[1]!;
      _scalars[m[1]!] = _layout(m[3]!, m[2]!);
    }
  }

  /// Block name → its whole declaration.
  final declarations = <String, String>{};
  final _instances = <String, String>{};
  final _scalars = <String, Map<int, _Scalar>>{};

  /// The row macros generated code prints, by block.
  static const macros = {
    'CAMERA': 'BufferCamera',
    'SCENE': 'BufferScene',
    'POST': 'BufferPost',
    'OBJECT': 'BufferObject',
    'LIGHT_ENV': 'BufferLightEnv',
    'INSTANCE': 'BufferInstance',
    'CIN': 'BufferLightCin',
    'AMBIENT': 'BufferLightAmbient',
    'GAUSSIAN': 'BufferGaussian',
    'SIMPLE': 'BufferSimple',
    'HBAO': 'BufferHBAO',
    'SHADOW': 'BufferShadow',
  };

  static final _read = RegExp(
    '\\b(${macros.keys.join('|')})\\((\\d+)\\)(?:\\.([xyzw]+))?',
  );

  /// [glsl] with every `MACRO(row).xyz` read as the members that hold it.
  String named(String glsl) => glsl.replaceAllMapped(_read, (m) {
    final block = macros[m[1]]!;
    final row = int.parse(m[2]!);
    final lanes = m[3] ?? 'xyzw';
    return _expression(block, [
      for (final c in lanes.split('')) row * 4 + 'xyzw'.indexOf(c),
    ]);
  });

  String _expression(String block, List<int> at) {
    final scalars = _scalars[block]!;
    final parts = [
      for (final a in at)
        scalars[a] ?? (throw ArgumentError('$block scalar $a has no member')),
    ];
    final first = parts.first;
    final same = parts.every(
      (p) => p.base == first.base && p.kind == first.kind,
    );
    if (same && (first.width > 1 || parts.length == 1)) {
      final lanes = parts.map((p) => 'xyzw'[p.lane]).join();
      final whole = lanes == 'xyzw'.substring(0, first.width);
      final read = first.width == 1 || whole
          ? first.base
          : '${first.base}.$lanes';
      return _asFloat(read, first.kind, parts.length);
    }
    final each = [
      for (final p in parts)
        _asFloat(p.width == 1 ? p.base : p.lanedBase, p.kind, 1),
    ];
    return 'vec${parts.length}(${each.join(', ')})';
  }

  static String _asFloat(String read, String kind, int n) => switch (kind) {
    'u' => 'uintBitsToFloat($read)',
    'i' => 'intBitsToFloat($read)',
    _ => read,
  };

  /// Every scalar of a block under std140, the layout the renderer fills.
  static Map<int, _Scalar> _layout(String instance, String fields) {
    final out = <int, _Scalar>{};
    var at = 0;
    for (final m in RegExp(r'(\w+) (\w+)(?:\[(\d+)\])?;').allMatches(fields)) {
      final count = m[3] == null ? null : int.parse(m[3]!);
      if (m[1] == 'mat4') {
        // Four rows, each read by its index.
        at = (at + 3) ~/ 4 * 4;
        for (var e = 0; e < (count ?? 1); e++) {
          for (var r = 0; r < 4; r++) {
            final base = '$instance.${m[2]}${count == null ? '' : '[$e]'}[$r]';
            for (var l = 0; l < 4; l++) {
              out[at + e * 16 + r * 4 + l] = _Scalar(base, l, 4, 'f');
            }
          }
        }
        at += (count ?? 1) * 16;
        continue;
      }
      final (kind, width) = _types[m[1]]!;
      final align = count != null || width >= 3 ? 4 : width;
      at = (at + align - 1) ~/ align * align;
      for (var e = 0; e < (count ?? 1); e++) {
        final base = '$instance.${m[2]}${count == null ? '' : '[$e]'}';
        for (var l = 0; l < width; l++) {
          out[at + e * 4 + l] = _Scalar(base, l, width, kind);
        }
      }
      at += count != null ? count * 4 : width;
    }
    return out;
  }

  static const _types = {
    'float': ('f', 1),
    'vec2': ('f', 2),
    'vec3': ('f', 3),
    'vec4': ('f', 4),
    'int': ('i', 1),
    'ivec4': ('i', 4),
    'uint': ('u', 1),
    'uvec2': ('u', 2),
    'uvec4': ('u', 4),
  };
}

class _Scalar {
  const _Scalar(this.base, this.lane, this.width, this.kind);
  final String base, kind;
  final int lane, width;
  String get lanedBase => '$base.${'xyzw'[lane]}';
}
