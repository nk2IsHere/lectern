/// The library of an episode's custom surfaces and vertex functions that
/// mesh_clustered's library forms include behind `MESH_LIBRARY`. Each
/// function file of the description (`surfaces/<hash>.glsl`) reads its block
/// from the material's main rows and its samplers as the library's texture
/// inputs, and dispatchers choose the entry by its index, which the draw
/// word of the standard block holds from bit 16.
library;

import 'package:mcsm_look/mcsm_look.dart' show librarySamplerBase;

/// A function file of a material description read for a library.
class LibraryFile {
  LibraryFile._(this.hash, this.members, this.samplers, this.functions);

  /// The hash of the file, which its block and functions carry.
  final String hash;

  /// The block's members in order, as (GLSL type, name).
  final List<(String, String)> members;

  /// The samplers in order of declaration. A library entry's texture input
  /// k holds the texture of sampler k.
  final List<String> samplers;

  /// The file's functions by name without the hash, and the values that
  /// they share under the name '', with each member read from the entry's
  /// block and each sampler from its texture input.
  final Map<String, String> functions;

  bool has(String function) => functions.containsKey(function);

  /// The functions that a vertex stage takes of the file: the UV functions,
  /// the vertex function and the values that a UV function reads.
  late final Set<String> vertexNames = {
    'uv',
    'uv1',
    'vertex',
    'vertexSkinned',
    if (text(const {'uv', 'uv1'}).contains('values_$hash()')) 'values',
  };

  /// Whether the functions in [names] read the block.
  bool reads(Set<String> names) => text(names).contains('Material_$hash.');

  /// The shared values and the functions in [names] of the file, in the
  /// file's order.
  String text(Set<String> names) => [
    for (final MapEntry(:key, :value) in functions.entries)
      if (key.isEmpty || names.contains(key)) value,
  ].join();

  static final _block = RegExp(
    r'^uniform Material_(\w+) \{\n(.*?)^\};\n',
    multiLine: true,
    dotAll: true,
  );
  static final _member = RegExp(r'^  (float|vec2|vec3|vec4) (\w+);$');
  static final _sampler = RegExp(
    r'^uniform sampler2D (\w+);\n',
    multiLine: true,
  );
  static final _lobeGuard = RegExp(
    r'^#ifdef LOBE_POWER\n(.*)\n#endif$',
    multiLine: true,
  );

  /// Reads the file [text] of [hash]. Throws [FormatException] for a member
  /// type that the block does not lay out or a sampler that a function
  /// reads other than with `texture`.
  static LibraryFile parse(String hash, String text) {
    final members = <(String, String)>[];
    var rest = text;
    final block = _block.firstMatch(text);
    if (block != null) {
      for (final line in block[2]!.trimRight().split('\n')) {
        final m = _member.firstMatch(line);
        if (m == null) throw FormatException('$hash: member "$line"');
        members.add((m[1]!, m[2]!));
      }
      rest = rest.replaceRange(block.start, block.end, '');
    }
    final samplers = [for (final m in _sampler.allMatches(rest)) m[1]!];
    rest = rest.replaceAll(_sampler, '');
    for (final (k, s) in samplers.indexed) {
      rest = rest.replaceAll(
        RegExp('\\btexture\\($s, '),
        'libraryTexture($k, ',
      );
      if (RegExp('\\b$s\\b').hasMatch(rest)) {
        throw FormatException('$hash: sampler $s read other than by texture');
      }
    }
    for (final (_, name) in members) {
      rest = rest.replaceAll(
        RegExp('(?<![.\\w])$name\\b'),
        'Material_$hash.$name',
      );
    }
    // A sheen's colour, which the shipped programs compute only where they
    // read its lobe power, becomes a test of the form's LIBRARY_LOBE.
    rest = rest.replaceAllMapped(
      _lobeGuard,
      (m) => '  if (LIBRARY_LOBE) {\n${m[1]}\n  }',
    );
    if (rest.contains('LOBE_POWER')) {
      throw FormatException('$hash: LOBE_POWER other than as a guard');
    }
    final functions = <String, String>{};
    final start = RegExp('^\\w+ (\\w+)_$hash\\(.*\\) \\{\$');
    String? current;
    final shared = StringBuffer();
    final body = StringBuffer();
    for (final line in rest.split('\n')) {
      if (line.isEmpty) continue;
      final m = current == null ? start.firstMatch(line) : null;
      if (m != null) current = m[1];
      (current == null ? shared : body).writeln(line);
      if (current != null && line == '}') {
        functions[current] = body.toString();
        body.clear();
        current = null;
      }
    }
    return LibraryFile._(hash, members, samplers, {
      '': shared.toString(),
      ...functions,
    });
  }

  /// The words of each member in the block's rows, std140 as a uniform
  /// block lays them out.
  List<int> get offsets {
    final out = <int>[];
    var at = 0;
    for (final (type, _) in members) {
      final size = _size[type]!;
      final align = size == 3 ? 4 : size;
      at = (at + align - 1) ~/ align * align;
      if (at ~/ 4 != (at + size - 1) ~/ 4) at = (at + 3) ~/ 4 * 4;
      out.add(at);
      at += size;
    }
    return out;
  }

  /// The block's size in rows of four words.
  int get rows {
    final o = offsets;
    if (o.isEmpty) return 0;
    return (o.last + _size[members.last.$1]! + 3) ~/ 4;
  }

  static const _size = {'float': 1, 'vec2': 2, 'vec3': 3, 'vec4': 4};

  /// The block as a struct and the function that loads it from the rows
  /// from row [base] on.
  String loader() {
    final o = StringBuffer();
    if (members.isEmpty) {
      return 'void load_$hash(uint base) {}\n';
    }
    o.writeln('struct MaterialBlock_$hash {');
    for (final (type, name) in members) {
      o.writeln('  $type $name;');
    }
    o
      ..writeln('};')
      ..writeln('MaterialBlock_$hash Material_$hash;')
      ..writeln('void load_$hash(uint base) {');
    for (final ((type, name), at) in _zip(members, offsets)) {
      final size = _size[type]!;
      final lanes = [
        for (var i = 0; i < size; i++)
          'libraryRow(base + ${(at + i) ~/ 4}u).${'xyzw'[(at + i) % 4]}',
      ];
      final value = lanes.length == 1
          ? lanes.single
          : 'uvec$size(${lanes.join(', ')})';
      o.writeln('  Material_$hash.$name = uintBitsToFloat($value);');
    }
    o.writeln('}');
    return o.toString();
  }
}

Iterable<(A, B)> _zip<A, B>(List<A> a, List<B> b) sync* {
  for (var i = 0; i < a.length; i++) {
    yield (a[i], b[i]);
  }
}

/// One entry of a library, a material's custom surface or none and its
/// vertex function or none. A vertex function's block follows the
/// surface's in the material's main rows.
class LibraryEntry {
  LibraryEntry(this.surface, this.vertex);
  final LibraryFile? surface;
  final LibraryFile? vertex;

  /// The row of the vertex function's block in the main rows.
  int get vertexRow => surface?.rows ?? 0;

  int get rows => vertexRow + (vertex?.rows ?? 0);
}

/// Returns the library of [entries] for a pixel stage ([pixel]) or a vertex
/// stage, with the files' loaders and functions once each and the
/// dispatchers on the entry's index `libraryEntry`. The pixel stage's
/// dispatchers are `librarySurface` and `librarySurfaceNormal`, the vertex
/// stage's `libraryUv`, `libraryUv1`, `libraryWorld` and
/// `libraryWorldSkinned`. A [skinned] form reads the vertex functions'
/// skinned forms, and a vertex stage without [uv] reads no UV function. An
/// entry's index is its place in [entries], or its value in [indices] where
/// given.
String libraryText(
  List<LibraryEntry> entries, {
  required bool pixel,
  List<int>? indices,
  bool skinned = false,
  bool uv = true,
}) {
  // A skinned form reads the vertex functions' skinned forms alone, a plain
  // form the plain ones.
  final leftOut = skinned ? 'vertex' : 'vertexSkinned';
  final o = StringBuffer();
  final files = <String, LibraryFile>{};
  for (final e in entries) {
    final f = pixel ? e.surface : e.vertex;
    if (f != null) files[f.hash] = f;
    final s = e.surface;
    if (!pixel && uv && s != null && (s.has('uv') || s.has('uv1'))) {
      files[s.hash] = s;
    }
  }
  if (pixel) o.write(_pixelHead(entries));
  for (final f in files.values) {
    final names = pixel
        ? libraryPixelNames
        : f.vertexNames.difference({leftOut});
    if (f.reads(names)) o.write(f.loader());
    o.write(f.text(names));
  }

  void dispatch(
    String signature,
    String Function(int, LibraryEntry) call, {
    required String fallback,
  }) {
    o
      ..writeln('$signature {')
      ..writeln('  switch (libraryEntry) {');
    for (final (i, e) in entries.indexed) {
      final c = call(i, e);
      if (c.isNotEmpty) o.writeln('  case ${indices?[i] ?? i}u: $c');
    }
    o
      ..writeln('  }')
      ..writeln('  $fallback')
      ..writeln('}');
  }

  if (pixel) {
    dispatch(
      'void librarySurface(SurfaceIn s, inout SurfaceOut o)',
      (i, e) => switch (e.surface) {
        final f? =>
          '${_load(f, libraryPixelNames)}surface_${f.hash}(s, o); return;',
        null => '',
      },
      fallback: 'return;',
    );
    dispatch(
      'vec3 librarySurfaceNormal(SurfaceIn s)',
      (i, e) => switch (e.surface) {
        final f? when f.has('surfaceNormal') =>
          '${_load(f, libraryPixelNames)}return surfaceNormal_${f.hash}(s);',
        _ => '',
      },
      fallback: 'return vec3(0.0, 0.0, 1.0);',
    );
    o.write(_pixelTail);
    return o.toString();
  }
  for (final name in const ['uv', 'uv1']) {
    dispatch(
      'vec4 library${name == 'uv' ? 'Uv' : 'Uv1'}(vec2 inTexcoord0, '
      'vec2 inTexcoord1, vec2 inTexcoord2, vec4 inColor)',
      (i, e) => switch (e.surface) {
        final f? when uv && f.has(name) =>
          '${_load(f, f.vertexNames.difference(_vertexFunctions))}'
              'return ${name}_${f.hash}(inTexcoord0, inTexcoord1, inTexcoord2, '
              'inColor);',
        _ => '',
      },
      fallback: 'return vec4(inTexcoord0, inTexcoord1);',
    );
  }
  dispatch(
    'vec3 libraryWorld(vec4 inPosition, vec3 inNormal, vec4 inColor, '
    'vec3 world)',
    (i, e) => switch (e.vertex) {
      final f? when !skinned =>
        '${_load(f, const {'vertex'}, row: e.vertexRow)}'
            'return vertex_${f.hash}(inPosition, inNormal, inColor);',
      _ => '',
    },
    fallback: 'return world;',
  );
  dispatch(
    'vec3 libraryWorldSkinned(vec3 inWorld, vec3 inNormal, vec4 inColor, '
    'vec3 world)',
    (i, e) => switch (e.vertex) {
      final f? when skinned && f.has('vertexSkinned') =>
        '${_load(f, const {'vertexSkinned'}, row: e.vertexRow)}'
            'return vertexSkinned_${f.hash}(inWorld, inNormal, inColor);',
      _ => '',
    },
    fallback: 'return world;',
  );
  return o.toString();
}

/// The vertex functions of a file, plain and skinned.
const _vertexFunctions = {'vertex', 'vertexSkinned'};

/// The texture inputs of a library's custom surfaces, the most that one
/// entry's surface samples.
int libraryInputs(List<LibraryEntry> entries) => entries.fold(
  0,
  (n, e) =>
      (e.surface?.samplers.length ?? 0) > n ? e.surface!.samplers.length : n,
);

/// The frame's textures that the custom surfaces of [entries] sample, such
/// as the linear depth of a soft edge, in the order of their samplers after
/// the texture inputs'.
List<String> libraryFrameTextures(List<LibraryEntry> entries) => [
  ...{
    for (final e in entries)
      if (e.surface case final f?)
        for (final m in RegExp(
          r'\bSAMPLE\((Sampler_s\w+),',
        ).allMatches(f.text({'surface', 'surfaceNormal'})))
          m[1]!,
  },
];

/// The pixel stage's surface types and texture inputs. A pulled form reads
/// an input's layer from the material's layer rows, as the standard
/// surface does.
String _pixelHead(List<LibraryEntry> entries) {
  final n = libraryInputs(entries);
  final o = StringBuffer(_surfaceTypes);
  for (final (i, t) in libraryFrameTextures(entries).indexed) {
    o
      ..writeln('uniform texture2D $t;')
      ..writeln('uniform sampler s${librarySamplerBase + n + i};')
      ..writeln('#define ${t}_S s${librarySamplerBase + n + i}');
  }
  for (var k = 0; k < n; k++) {
    o
      ..writeln('#if PULLED')
      ..writeln('uniform texture2DArray Sampler_sMaterialInput$k;')
      ..writeln('#else')
      ..writeln('uniform texture2D Sampler_sMaterialInput$k;')
      ..writeln('#endif')
      ..writeln('uniform sampler s${librarySamplerBase + k};')
      ..writeln(
        '#define Sampler_sMaterialInput${k}_S s${librarySamplerBase + k}',
      );
  }
  o
    ..writeln('vec4 libraryTexture(int k, vec2 uv) {')
    ..writeln('#if PULLED')
    ..writeln(
      '  float layer = float(pulledMaterials.data[pulledMaterial.y + '
      'uint(k >> 2)][k & 3]);',
    )
    ..writeln(
      '#define LIBRARY_SAMPLE(n) texture(sampler2DArray('
      'Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S), '
      'vec3(uv, layer))',
    )
    ..writeln('#else')
    ..writeln(
      '#define LIBRARY_SAMPLE(n) texture(sampler2D(Sampler_sMaterialInput##n, '
      'Sampler_sMaterialInput##n##_S), uv)',
    )
    ..writeln('#endif')
    ..writeln('  switch (k) {');
  for (var k = 0; k < n; k++) {
    o.writeln('  case $k: return LIBRARY_SAMPLE($k);');
  }
  o
    ..writeln('  }')
    ..writeln('  return vec4(0.0);')
    ..writeln('}');
  return o.toString();
}

const _surfaceTypes = '''
#define IN_FRAGCOORD vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w)
#define IN_FRONT vec4(gl_FrontFacing ? 1.0 : 0.0)
#define IN_TEXCOORD4 depth
#define SAMPLE(name, uv) texture(sampler2D(name, name##_S), uv)
struct SurfaceIn {
  vec2 uv0;
  vec2 uv1;
  vec2 sphere;
  vec4 color;
  vec4 vertexData;
  vec3 position;
  vec3 vertexNormal;
  vec4 tangent;
  vec3 normal;
};

struct SurfaceOut {
  vec3 albedo;
  vec3 emissive;
  float alpha;
  float glow;
  vec3 specular;
  float gloss;
  float glowAlpha;
};
''';

/// The surface's functions that the effect calls, over the entry's.
const _pixelTail = '''
bool surfaceReflects() {
  return standardHas(STANDARD_NORMALIZED);
}

vec3 surfaceNormal(SurfaceIn s) {
  return librarySurfaceNormal(s);
}

void surface(SurfaceIn s, inout SurfaceOut o) {
  librarySurface(s, o);
}
''';

/// The functions of a surface file that a pixel stage takes.
const libraryPixelNames = {'values', 'surface', 'surfaceNormal'};

/// The load of [f]'s block from row [row] of the entry's main rows where
/// its functions in [names] read it. A stage that reads no block declares
/// none.
String _load(LibraryFile f, Set<String> names, {int row = 0}) => f.reads(names)
    ? 'load_${f.hash}(libraryBase${row == 0 ? '' : ' + ${row}u'}); '
    : '';
