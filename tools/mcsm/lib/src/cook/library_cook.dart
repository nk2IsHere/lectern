import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import 'glsl_flatten.dart';
import 'library_mesh.dart';

/// The folder of an episode's library forms of mesh_clustered, an effect of
/// its own to the bundler and the renderer.
const libraryEffect = 'MeshLibrary';

/// A library form of mesh_clustered with its static values and its entries.
/// An entry is a material's surface and vertex function as
/// `<surface>|<vertex>`, with `standard` and `none` for the effect's own.
class LibraryProgram {
  LibraryProgram(this.form, this.entries, this.files, {this.effect});
  final Map<String, int> form;
  final List<String> entries;
  final List<LibraryEntry> files;

  /// The depth effect of a depth library form, such as `depth/shadow`, or
  /// null for a form of mesh_clustered.
  final String? effect;

  /// The form's values as its index's key, such as `SKINNED=0,TANGENT=1,…`
  /// or `depth/shadow:COLOR=1,…`.
  String get key => switch (effect) {
    final e? => depthLibraryFormKey(e, form),
    null => libraryFormKey(form),
  };

  /// The file name of the form's stages.
  String get name => sha1.convert(utf8.encode(key)).toString().substring(0, 16);
}

/// Whether the custom surface of entry [e] discards, the alpha test of its
/// depth passes.
bool _discards(LibraryEntry e) =>
    e.surface?.text(const {'surface'}).contains(RegExp(r'\bdiscard\b')) ??
    false;

/// What a material's entry needs of a form, from its files.
LibraryNeeds _needs(LibraryEntry e) {
  final uvs = [
    for (final f in [e.surface, e.vertex])
      if (f != null) f.text({'uv', 'uv1', 'vertex'}),
  ].join().replaceAll(RegExp(r'^\w+ \w+\(.*\) \{$', multiLine: true), '');
  return (
    color: uvs.contains(RegExp(r'\binColor\b')),
    data: e.surface?.has('uv1') ?? false,
    uv1: uvs.contains(RegExp(r'\binTexcoord1\b')),
    uv2: uvs.contains(RegExp(r'\binTexcoord2\b')),
  );
}

/// The library forms that the Mesh programs of [slice] need for its
/// materials with a custom surface or a vertex function, grouped by form.
/// [refused] lists the materials' entries that no form takes, with why.
({List<LibraryProgram> programs, List<String> refused}) libraryPrograms(
  String slice,
) {
  final files = <String, LibraryFile?>{};
  LibraryFile? file(String? uri) {
    if (uri == null) return null;
    final path = uri.split('#').first;
    return files.putIfAbsent(path, () {
      // A surface that the episodes share is in the season's overlay.
      final f = sliceGameFile(slice, path);
      if (f == null) return null;
      final hash = path.split('/').last.split('.').first;
      return LibraryFile.parse(hash, f.readAsString());
    });
  }

  // The keys of each Mesh CRC at quality 0, from the slice's keys.
  final keys = <String, Set<(int, int)>>{};
  for (final k in ShaderIndex.load(slice)?.programs.keys ?? <ProgramKey>[]) {
    if (k.effect != 0 || k.quality != 0) continue;
    (keys[k.crc] ??= {}).add((k.staticBits, k.dynamicBits));
  }
  final groups =
      SplayTreeMap<String, (Map<String, int>, Map<String, LibraryEntry>)>();
  final depth =
      SplayTreeMap<
        String,
        (String, Map<String, int>, Map<String, LibraryEntry>)
      >();
  final refused = SplayTreeSet<String>();
  final sm = SliceMaterials(slice);
  for (final f in sm.files()) {
    for (final (:record, :look) in sm.withLooks(f)) {
      if (look == null) continue;
      if (!libraryMaterial(look)) continue;
      final custom = libraryCustom(look);
      final entryKey = libraryEntryKey(look);
      final entry = LibraryEntry(
        custom ? file(look.surface) : null,
        file(look.vertex),
      );
      if (custom && entry.surface == null ||
          look.vertex != null && entry.vertex == null) {
        refused.add('$entryKey: a file is missing');
        continue;
      }
      final needs = _needs(entry);
      // The depth passes' forms of a vertex function and of a custom
      // surface that tests the alpha, every combination that a draw of the
      // material asks for.
      final discards = _discards(entry);
      // The skinned keys' forms take a vertex function's skinned form.
      final skinnedForms = [
        0,
        if (entry.vertex?.has('vertexSkinned') ?? true) 1,
      ];
      if (look.vertex != null || discards) {
        for (final effect in depthLibraryEffects) {
          if (look.vertex == null && effect == 'depth/shadow') continue;
          final shadow = effect == 'depth/shadow';
          final alphas = [0, if (!shadow && depthLibraryAlpha(look)) 1];
          final surface = !shadow && discards;
          for (final alpha in surface ? const [0] : alphas) {
            for (final out in effect == 'depth/gbuffer' ? const [0, 1] : [0]) {
              for (final (tangent, skinned) in [
                for (final t in surface ? const [0, 1] : [0])
                  for (final k in skinnedForms) (t, k),
              ]) {
                final form = {
                  'SKINNED': skinned,
                  'COLOR': needs.color ? 1 : 0,
                  'ALPHA': alpha,
                  'OUTPUT_DEPTH': out,
                  if (surface) ...{
                    'SURFACE': 1,
                    'UV1': needs.uv1 ? 1 : 0,
                    'UV2': needs.uv2 ? 1 : 0,
                    'DATA': needs.data ? 1 : 0,
                    'TANGENT': tangent,
                  },
                };
                final key = depthLibraryFormKey(effect, form);
                (depth[key] ??= (effect, form, {})).$3[entryKey] = entry;
              }
            }
          }
        }
      }
      // The main pass's CRC of the material's own blend class, whose
      // programs gave the writer the description's functions. A draw in
      // another class keeps the merged programs.
      final slot = ((record['slots'] as Map)['0'] as Map?);
      final passes = [
        for (final p in (slot?['passes'] as List? ?? const []).cast<Map>())
          if (p['pass'] == 0) p,
      ];
      final cls = blendClass(look.blendMode);
      final main =
          passes.where((p) => p['blend'] == cls).firstOrNull ??
          passes.firstOrNull;
      final crcs = {if (main != null) main['crc'] as String};
      for (final crc in crcs) {
        for (final (s, d) in keys[crc] ?? const <(int, int)>{}) {
          if (s & ~libraryStaticBits != 0 || d & ~libraryDynamicBits != 0) {
            continue;
          }
          final skinned = s & skinningCompute != 0;
          if (skinned && !(entry.vertex?.has('vertexSkinned') ?? true)) {
            refused.add(
              '$entryKey: a skinned key with a vertex function of no skinned '
              'form',
            );
            continue;
          }
          // The mesh's tangents and second UV set follow the mesh, which
          // the draw knows. The cook writes the forms of both where the
          // entry may read them.
          final tangents = [0, if (libraryTangent(look)) 1];
          final uv1s = custom ? [needs.uv1 ? 1 : 0] : [0, 1];
          for (final tangent in tangents) {
            for (final uv1 in uv1s) {
              final form = libraryForm(
                staticBits: s,
                dynamicBits: d,
                m: look,
                needs: needs,
                tangent: tangent == 1,
                uv1: uv1 == 1,
              );
              final g = groups[libraryFormKey(form)] ??= (form, {});
              g.$2[entryKey] = entry;
            }
          }
        }
      }
    }
  }
  return (
    programs: [
      for (final (form, entries) in groups.values)
        LibraryProgram(form, [...entries.keys]..sort(), [
          for (final k in [...entries.keys]..sort()) entries[k]!,
        ]),
      for (final (effect, form, entries) in depth.values)
        LibraryProgram(form, [...entries.keys]..sort(), [
          for (final k in [...entries.keys]..sort()) entries[k]!,
        ], effect: effect),
    ],
    refused: [...refused],
  );
}

/// Writes the stages of [programs] into [dst] (`<programs>/MeshLibrary/`),
/// each as `<name>.frag`, `<name>.vert` and their pulled forms
/// `<name>.pulled.frag` and `.vert`, from mesh_clustered in [effects] (the
/// effects folder), each with its library and the effects' bodies in place
/// and its conditionals resolved, as the shader index reads a program's
/// interface from its declarations.
void writeLibraryPrograms(
  List<LibraryProgram> programs,
  String effects,
  Directory dst,
) {
  final bodies = <String, String>{};
  final sources = {
    for (final stage in const ['frag', 'vert'])
      stage: File('$effects/mesh/mesh_clustered.$stage').readAsStringSync(),
  };
  final index = _entryIndex(programs);
  for (final p in programs) {
    if (p.effect != null) continue;
    final rows = {'frag': _formPixelRows(p), 'vert': _formVertexRows(p)};
    final indices = [for (final e in p.entries) index[e]!];
    for (final MapEntry(key: stage, value: source) in sources.entries) {
      final library = libraryText(
        p.files,
        pixel: stage == 'frag',
        indices: indices,
        skinned: p.form['SKINNED'] == 1,
      );
      final forms = programForms('mesh/mesh_clustered.$stage', source);
      for (final pulled in const [0, 1]) {
        final want = {...p.form, 'PULLED': pulled};
        final form = forms.values.firstWhere((f) {
          final s = (f.record['statics'] as Map).cast<String, int>();
          return s.entries.every((e) => want[e.key] == e.value);
        });
        final colour = _colourLocation(p.form);
        final uv2 = colour + p.form['COLOR']!;
        final defines = [
          '#define MESH_LIBRARY',
          if (p.form['SURFACE'] == 1) '#define LIBRARY_SURFACE',
          '#define LIBRARY_DATA ${p.form['DATA']}',
          '#define LIBRARY_ANIMATED ${p.form['ANIMATED']}',
          '#define LIBRARY_COLOR ${p.form['COLOR']}',
          '#define LIBRARY_COLOR_LOCATION $colour',
          '#define LIBRARY_COLOR_NAME vsi${colour}_COLOR0',
          '#define LIBRARY_UV2 ${p.form['UV2']}',
          '#define LIBRARY_UV2_LOCATION $uv2',
          '#define LIBRARY_UV2_NAME vsi${uv2}_TEXCOORD2',
          '#define LIBRARY_ROWS ${rows[stage]}',
          '#define LIBRARY_SCENE ${library.contains('Scene.') ? 1 : 0}',
        ].join('\n');
        final text = flattenGlsl(
          form.text.replaceFirstMapped(
            RegExp(r'^#version[^\n]*\n', multiLine: true),
            (m) => '${m[0]}$defines\n',
          ),
          (path) => path == 'bodies/library.glsl'
              ? library
              : bodies[path] ??= File('$effects/$path').readAsStringSync(),
        );
        // The index reads an input's location and semantic and a block's
        // rows from its declaration as it stands.
        final inputs = text
            .replaceAll(
              'uvec4 data[LIBRARY_ROWS];',
              'uvec4 data[${rows[stage]}];',
            )
            .replaceAll(
              'layout(location = LIBRARY_COLOR_LOCATION) in vec4 '
                  'LIBRARY_COLOR_NAME;',
              'layout(location = $colour) in vec4 vsi${colour}_COLOR0;',
            )
            .replaceAll(
              'layout(location = LIBRARY_UV2_LOCATION) in vec2 '
                  'LIBRARY_UV2_NAME;',
              'layout(location = $uv2) in vec2 vsi${uv2}_TEXCOORD2;',
            );
        final suffix = pulled == 1 ? '.pulled' : '';
        _checkInterface(
          '${p.name}$suffix.$stage',
          inputs,
          stage,
          p.form,
          rows[stage]!,
          pulled: pulled == 1,
        );
        File('${dst.path}/${p.name}$suffix.$stage')
          ..createSync(recursive: true)
          ..writeAsStringSync(inputs);
      }
    }
  }
}

/// Writes the stages of the depth library forms of [programs] into [dst]
/// (`<programs>/DepthLibrary/`), each as `<name>.vert` and `<name>.frag`
/// and, for a pulled pass's effect, their pulled forms, from the depth
/// effect of each in [effects] with its library of vertex functions and the
/// effects' bodies in place and its conditionals resolved. The entries'
/// indices are those of every entry of [programs]. The vertex stage reads
/// the position, the normal, the G-buffer's and pre-Z's base coordinates
/// with ALPHA and the vertex colour of a form with COLOR, in that order.
void writeDepthLibraryPrograms(
  List<LibraryProgram> programs,
  String effects,
  Directory dst,
) {
  final bodies = <String, String>{};
  final index = _entryIndex(programs);
  for (final p in programs) {
    final effect = p.effect;
    if (effect == null) continue;
    final indices = [for (final e in p.entries) index[e]!];
    final surface = p.form['SURFACE'] == 1;
    final libraries = {
      'vert': libraryText(
        p.files,
        pixel: false,
        indices: indices,
        skinned: p.form['SKINNED'] == 1,
        uv: surface,
      ),
      'frag': surface
          ? libraryText(p.files, pixel: true, indices: indices)
          : '',
    };
    final rows = {
      'vert': _formVertexRows(p),
      'frag': surface ? _formPixelRows(p) : 0,
    };
    // The vertex inputs in order after the position: the normal (the
    // G-buffer's own), the standard alpha's base coordinates, a custom
    // surface's first UV set, the colour, the other UV sets and the
    // tangents, each that the form reads, at consecutive locations as
    // impellerc's reflection needs them.
    final inputs = <String, int>{};
    var next = 1;
    if (effect == 'depth/gbuffer') inputs['NORMAL0'] = next++;
    if (p.form['ALPHA'] == 1) next++;
    if (effect != 'depth/gbuffer') inputs['NORMAL0'] = next++;
    for (final (input, on) in [
      ('TEXCOORD0', surface),
      ('COLOR0', p.form['COLOR'] == 1),
      ('TEXCOORD1', p.form['UV1'] == 1),
      ('TEXCOORD2', p.form['UV2'] == 1),
      ('TANGENT0', p.form['TANGENT'] == 1),
    ]) {
      if (on) inputs[input] = next++;
    }
    String named(String input) => 'vsi${inputs[input]}_$input';
    final types = {
      'NORMAL0': 'vec3',
      'TEXCOORD0': 'vec2',
      'COLOR0': 'vec4',
      'TEXCOORD1': 'vec2',
      'TEXCOORD2': 'vec2',
      'TANGENT0': 'vec4',
    };
    final macros = {
      'NORMAL0': 'NORMAL',
      'TEXCOORD0': 'UV0',
      'COLOR0': 'COLOR',
      'TEXCOORD1': 'UV1',
      'TEXCOORD2': 'UV2',
      'TANGENT0': 'TANGENT',
    };
    final pulls = effect == 'depth/prez' ? const [0] : const [0, 1];
    for (final stage in const ['vert', 'frag']) {
      final source = File('$effects/$effect.$stage').readAsStringSync();
      final forms = programForms('$effect.$stage', source);
      final library = libraries[stage]!;
      for (final pulled in pulls) {
        final want = {'SKINNED': 0, ...p.form, 'PULLED': pulled};
        final form = forms.values.firstWhere((f) {
          final s = (f.record['statics'] as Map? ?? const {})
              .cast<String, int>();
          return s.entries.every((e) => want[e.key] == e.value);
        });
        final defines = [
          '#define MESH_LIBRARY',
          if (surface) '#define LIBRARY_SURFACE',
          '#define LIBRARY_COLOR ${p.form['COLOR']}',
          '#define LIBRARY_NORMAL ${effect == 'depth/gbuffer' ? 0 : 1}',
          '#define LIBRARY_UV1 ${p.form['UV1'] ?? 0}',
          '#define LIBRARY_UV2 ${p.form['UV2'] ?? 0}',
          '#define LIBRARY_TANGENT ${p.form['TANGENT'] ?? 0}',
          '#define LIBRARY_DATA ${p.form['DATA'] ?? 0}',
          for (final MapEntry(key: input, value: at) in inputs.entries) ...[
            '#define LIBRARY_${macros[input]}_LOCATION $at',
            '#define LIBRARY_${macros[input]}_NAME ${named(input)}',
          ],
          '#define LIBRARY_ROWS ${rows[stage]}',
          '#define LIBRARY_SCENE ${library.contains('Scene.') ? 1 : 0}',
        ].join('\n');
        final text = flattenGlsl(
          form.text.replaceFirstMapped(
            RegExp(r'^#version[^\n]*\n', multiLine: true),
            (m) => '${m[0]}$defines\n',
          ),
          (path) => path == 'bodies/library.glsl'
              ? library
              : bodies[path] ??= File('$effects/$path').readAsStringSync(),
        );
        // The index reads an input's location and semantic and a block's
        // rows from its declaration as it stands.
        var literal = text.replaceAll(
          'uvec4 data[LIBRARY_ROWS];',
          'uvec4 data[${rows[stage]}];',
        );
        for (final input in inputs.keys) {
          final macro = macros[input]!;
          literal = literal.replaceAll(
            'layout(location = LIBRARY_${macro}_LOCATION) in '
                '${types[input]} LIBRARY_${macro}_NAME;',
            'layout(location = ${inputs[input]}) in ${types[input]} '
                '${named(input)};',
          );
        }
        final name = '${p.name}${pulled == 1 ? '.pulled' : ''}.$stage';
        _checkInterface(
          name,
          literal,
          stage,
          p.form,
          rows[stage]!,
          pulled: pulled == 1,
          normal: stage == 'vert',
        );
        File('${dst.path}/$name')
          ..createSync(recursive: true)
          ..writeAsStringSync(literal);
      }
    }
  }
}

/// Throws a [StateError] for the stage [text] of the form [name] whose
/// interface the shader index reads otherwise than its draw binds it. An
/// unpulled draw binds [rows] rows of BufferMaterialMain and the vertex
/// colour and the third UV set of [form] as COLOR0 and TEXCOORD2. A
/// [pulled] form reads them from the material rows and the pools.
void _checkInterface(
  String name,
  String text,
  String stage,
  Map<String, int> form,
  int rows, {
  required bool pulled,
  bool normal = false,
}) {
  if (pulled) return;
  final record = shaderRecordFromSource(text, stage);
  final blocks = (record['blocks'] as List).cast<Map<String, Object?>>();
  final main = blocks.where((b) => b['name'] == 'BufferMaterialMain');
  final read = main.isEmpty ? 0 : main.first['rows'] as int;
  if (read != rows) {
    throw StateError(
      '$name: the shader index reads $read rows of BufferMaterialMain '
      'where the form declares $rows',
    );
  }
  if (stage != 'vert') return;
  final inputs = {
    for (final a in (record['attributes'] as List? ?? const []).cast<Map>())
      '${a['semantic']}${a['index']}',
  };
  for (final (flag, input) in const [
    ('COLOR', 'COLOR0'),
    ('UV2', 'TEXCOORD2'),
  ]) {
    if (form[flag] == 1 && !inputs.contains(input)) {
      throw StateError('$name: the shader index reads no $input input');
    }
  }
  if (normal && !inputs.contains('NORMAL0')) {
    throw StateError('$name: the shader index reads no NORMAL0 input');
  }
}

/// Every entry of [programs] by its key, in the order of its index.
Map<String, int> _entryIndex(List<LibraryProgram> programs) {
  final keys = {for (final p in programs) ...p.entries}.toList()..sort();
  return {for (final (i, k) in keys.indexed) k: i};
}

/// The rows of the entries' blocks that a form's pixel stage declares.
int _formPixelRows(LibraryProgram p) =>
    p.files.fold(0, (n, e) => _pixelRows(e) > n ? _pixelRows(e) : n);

/// The rows of the entries' blocks that a form's vertex stage declares.
int _formVertexRows(LibraryProgram p) =>
    p.files.fold(0, (n, e) => _vertexRows(e) > n ? _vertexRows(e) : n);

/// The rows of an entry's surface block where its pixel stage reads it.
int _pixelRows(LibraryEntry e) =>
    e.surface?.reads(libraryPixelNames) ?? false ? e.surface!.rows : 0;

/// The rows of an entry's blocks that the vertex stage reads, the
/// surface's and then the vertex function's, where either reads its block
/// there.
int _vertexRows(LibraryEntry e) {
  if (e.vertex?.reads(const {'vertex', 'vertexSkinned'}) ?? false) {
    return e.rows;
  }
  final s = e.surface;
  return s != null && s.reads(s.vertexNames.difference(const {'vertex'}))
      ? e.vertexRow
      : 0;
}

/// The location of the vertex colour after the form's other inputs, as
/// mesh_clustered.vert numbers them. The third UV set follows the colour.
int _colourLocation(Map<String, int> form) =>
    3 +
    form['TANGENT']! +
    form['UV1']! +
    form['ENLIGHTEN']! +
    form['LIGHTMAP']!;

/// The checkout's effects folder, `packages/mcsm_look_scene/shaders/effects`
/// under [mcsmRoot].
String sceneEffectsDir() {
  final dir = '${mcsmRoot()}/packages/mcsm_look_scene/shaders/effects';
  if (!File('$dir/mesh/mesh_clustered.frag').existsSync()) {
    throw StateError(
      'no effects folder at $dir: run the cook from the mcsm repository',
    );
  }
  return dir;
}

/// The index of [programs] (`shaders/library.json`): every entry with its
/// layout in the order of its index, and each form with its file name, its
/// entries and what its stages declare.
String libraryIndex(List<LibraryProgram> programs) {
  final index = _entryIndex(programs);
  final files = <String, LibraryEntry>{
    for (final p in programs)
      for (final (i, k) in p.entries.indexed) k: p.files[i],
  };
  return LibraryIndex(
    {for (final k in index.keys) k: _layout(files[k]!)},
    {
      for (final p in programs)
        p.key: (
          program: p.name,
          entries: p.entries,
          pixelRows: p.effect == null || p.form['SURFACE'] == 1
              ? _formPixelRows(p)
              : 0,
          vertexRows: _formVertexRows(p),
          inputs: p.effect == null || p.form['SURFACE'] == 1
              ? libraryInputs(p.files)
              : 0,
          frameTextures: p.effect == null || p.form['SURFACE'] == 1
              ? libraryFrameTextures(p.files)
              : const [],
          scene: libraryText(p.files, pixel: false).contains('Scene.'),
        ),
    },
  ).encode();
}

/// The layout of entry [e]'s rows: the surface's members, then the vertex
/// function's from its row.
LibraryLayout _layout(LibraryEntry e) {
  List<LibraryMember> of(LibraryFile? f, int row) => [
    if (f != null)
      for (final ((type, name), at) in _zip(f.members, f.offsets))
        (name: name, at: row * 4 + at, size: _sizes[type]!),
  ];
  return LibraryLayout(
    [...of(e.surface, 0), ...of(e.vertex, e.vertexRow)],
    e.surface?.samplers ?? const [],
    e.rows,
    _needs(e),
    discards: _discards(e),
    skinnedVertex: e.vertex?.has('vertexSkinned') ?? false,
  );
}

const _sizes = {'float': 1, 'vec2': 2, 'vec3': 3, 'vec4': 4};

Iterable<(A, B)> _zip<A, B>(List<A> a, List<B> b) sync* {
  for (var i = 0; i < a.length; i++) {
    yield (a[i], b[i]);
  }
}
