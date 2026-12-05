import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import 'library_mesh.dart';

/// The folder of an episode's library forms of mesh_clustered, an effect of
/// its own to the bundler and the renderer.
const libraryEffect = 'MeshLibrary';

/// The key bits that a library form stands for, as mesh_clustered's own
/// forms take them (clustered_effect.dart).
const _statics = skinningOn | skinningCompute | lgtTexture | allowHbao;
const _dynamic =
    envLighting | cinLighting | envKeyLight | enlTexture | lineDepthAlphaTest;

/// The static values of a library form in the order of its name, the
/// effect's statics but PULLED and the library's own.
const libraryStatics = [
  'SKINNED',
  'TANGENT',
  'UV1',
  'LIGHTMAP',
  'ENLIGHTEN',
  'CIN_LIGHTING',
  'GLOW',
  'ENV_LIGHTING',
  'LINE_DEPTH',
  'MAPS',
  'SURFACE',
  'ANIMATED',
  'COLOR',
  'DATA',
  'UV2',
];

/// A library form of mesh_clustered with its static values and its entries.
/// An entry is a material's surface and vertex function as
/// `<surface>|<vertex>`, with `standard` and `none` for the effect's own.
class LibraryProgram {
  LibraryProgram(this.form, this.entries, this.files);
  final Map<String, int> form;
  final List<String> entries;
  final List<LibraryEntry> files;

  /// The form's values as its index's key, such as `SKINNED=0,TANGENT=1,…`.
  String get key => libraryFormKey(form);

  /// The file name of the form's stages.
  String get name => sha1.convert(utf8.encode(key)).toString().substring(0, 16);
}

/// The index key of a library form with the static values [form].
String libraryFormKey(Map<String, int> form) =>
    [for (final s in libraryStatics) '$s=${form[s] ?? 0}'].join(',');

/// What a material's entry needs of a form, from its files.
({bool color, bool data, bool uv1, bool uv2}) _needs(LibraryEntry e) {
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
      final f = overlayGameFile(slice, path);
      if (f == null) return null;
      final hash = path.split('/').last.split('.').first;
      return LibraryFile.parse(hash, f.readAsString());
    });
  }

  // The keys of each Mesh CRC, from the slice's programs.
  final keys = <String, Set<(int, int)>>{};
  final stem = RegExp(
    r'/([0-9a-f]{16})\.q0\.s([0-9a-f]+)\.d([0-9a-f]+)\.p0\.frag$',
  );
  for (final e in overlayEntries(
    slice,
    'shaders/programs/Mesh',
    recursive: true,
  )) {
    final m = stem.firstMatch(e.rel);
    if (m == null) continue;
    (keys[m[1]!] ??= {}).add((
      int.parse(m[2]!, radix: 16),
      int.parse(m[3]!, radix: 16),
    ));
  }
  final groups =
      SplayTreeMap<String, (Map<String, int>, Map<String, LibraryEntry>)>();
  final refused = SplayTreeSet<String>();
  final sm = SliceMaterials(slice);
  for (final f in sm.files()) {
    for (final (:record, :look) in sm.withLooks(f)) {
      if (look == null) continue;
      final custom = look.surface != 'standard' && look.surface != 'translated';
      if (!custom && look.vertex == null) continue;
      final entryKey =
          '${custom ? look.surface : 'standard'}|${look.vertex ?? 'none'}';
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
          if (s & ~_statics != 0 || d & ~_dynamic != 0) continue;
          final skinned = s & skinningCompute != 0;
          if (skinned && entry.vertex != null) {
            refused.add('$entryKey: a skinned key with a vertex function');
            continue;
          }
          final maps =
              !custom &&
              (look.normal != null ||
                  look.specular != null ||
                  look.gloss == 'specularRed' ||
                  look.emissive != null);
          // The mesh's tangents and second UV set follow the mesh, which
          // the draw knows. The cook writes the forms of both where the
          // entry may read them.
          final tangents = custom
              ? [0, if (look.flags.contains('normal')) 1]
              : [0, if (look.normal != null) 1];
          final uv1s = custom ? [needs.uv1 ? 1 : 0] : [0, 1];
          for (final tangent in tangents) {
            for (final uv1 in uv1s) {
              final form = {
                'SKINNED': skinned ? 1 : 0,
                'TANGENT': tangent,
                'UV1': uv1,
                'LIGHTMAP': s & lgtTexture != 0 ? 1 : 0,
                'ENLIGHTEN': d & enlTexture != 0 ? 1 : 0,
                'CIN_LIGHTING': d & cinLighting != 0 ? 1 : 0,
                'GLOW': look.glow != null ? 1 : 0,
                'ENV_LIGHTING': d & envLighting != 0 ? 1 : 0,
                'LINE_DEPTH': d & lineDepthAlphaTest != 0 ? 1 : 0,
                'MAPS': maps ? 1 : 0,
                'SURFACE': custom ? 1 : 0,
                'ANIMATED': entry.vertex != null ? 1 : 0,
                'COLOR': needs.color ? 1 : 0,
                'DATA': needs.data ? 1 : 0,
                'UV2': needs.uv2 ? 1 : 0,
              };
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
    ],
    refused: [...refused],
  );
}

/// Writes the stages of [programs] into [dst] (`<programs>/MeshLibrary/`),
/// each as `<name>.frag`, `<name>.vert` and their pulled forms
/// `<name>.pulled.frag` and `.vert`, from mesh_clustered in [effects] (the
/// effects folder), with their libraries and the effects' bodies under
/// `bodies/`, which the stages include.
void writeLibraryPrograms(
  List<LibraryProgram> programs,
  String effects,
  Directory dst,
) {
  final bodies = Directory('$effects/bodies');
  for (final f in bodies.listSync().whereType<File>()) {
    File('${dst.path}/bodies/${f.uri.pathSegments.last}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(f.readAsBytesSync());
  }
  final sources = {
    for (final stage in const ['frag', 'vert'])
      stage: File('$effects/mesh/mesh_clustered.$stage').readAsStringSync(),
  };
  for (final p in programs) {
    final rows = {
      'frag': p.files.fold(0, (n, e) => _pixelRows(e) > n ? _pixelRows(e) : n),
      'vert': p.files.fold(
        0,
        (n, e) => _vertexRows(e) > n ? _vertexRows(e) : n,
      ),
    };
    for (final MapEntry(key: stage, value: source) in sources.entries) {
      final library = libraryText(p.files, pixel: stage == 'frag');
      File(
        '${dst.path}/bodies/library_${p.name}.$stage.glsl',
      ).writeAsStringSync(library);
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
        final text = form.text
            .replaceFirstMapped(
              RegExp(r'^#version[^\n]*\n', multiLine: true),
              (m) => '${m[0]}$defines\n',
            )
            .replaceFirst(
              '#include "bodies/library.glsl"',
              '#include "bodies/library_${p.name}.$stage.glsl"',
            );
        final suffix = pulled == 1 ? '.pulled' : '';
        File('${dst.path}/${p.name}$suffix.$stage').writeAsStringSync(text);
      }
    }
  }
}

/// The rows of an entry's surface block where its pixel stage reads it.
int _pixelRows(LibraryEntry e) =>
    e.surface?.reads(libraryPixelNames) ?? false ? e.surface!.rows : 0;

/// The rows of an entry's blocks that the vertex stage reads, the
/// surface's and then the vertex function's, where either reads its block
/// there.
int _vertexRows(LibraryEntry e) {
  if (e.vertex?.reads(const {'vertex'}) ?? false) return e.rows;
  return e.surface?.reads(const {'uv', 'uv1'}) ?? false ? e.vertexRow : 0;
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

/// The index of [programs] (`shaders/library.json`) with each form's file
/// name and its entries in the order of their index, by form key.
String libraryIndex(List<LibraryProgram> programs) =>
    const JsonEncoder.withIndent(' ').convert({
      for (final p in programs)
        p.key: {'program': p.name, 'entries': p.entries},
    });
