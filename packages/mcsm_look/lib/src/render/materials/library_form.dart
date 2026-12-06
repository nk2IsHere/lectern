/// The library forms of mesh_clustered that an episode's cook writes for
/// its materials with a custom surface or a vertex function, and their index
/// `shaders/library.json`. The cook and the builder make a form's key with
/// [libraryForm] and [libraryFormKey] alike.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'look_material.dart';
import 'program_choice.dart';
import 'standard_block.dart';
import 't3_material.dart' show convertedParameter, keyFloats;

/// The static values of a library form in the order of its key, the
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

/// The first sampler of a library form's texture inputs, `s11`, after
/// mesh_clustered's own `s0` to `s10`. The frame's textures that its surfaces
/// sample follow the inputs'. The shader index pairs a texture with a sampler
/// of this form.
const librarySamplerBase = 11;

/// The key bits that a library form stands for, as mesh_clustered's own
/// forms take them.
const libraryStaticBits = skinningOn | skinningCompute | lgtTexture | allowHbao;
const libraryDynamicBits =
    envLighting | cinLighting | envKeyLight | enlTexture | lineDepthAlphaTest;

/// The index key of a library form with the static values [form], such as
/// `SKINNED=0,TANGENT=1,…`.
String libraryFormKey(Map<String, int> form) =>
    // alloc: a form key once per draw made anew
    [for (final s in libraryStatics) '$s=${form[s] ?? 0}'].join(',');

/// What an entry's functions read of the vertex: its colour, a second UV
/// function, UV set 1 and UV set 2.
typedef LibraryNeeds = ({bool color, bool data, bool uv1, bool uv2});

/// Whether [m] has a custom surface, which its library entry draws.
bool libraryCustom(LookMaterial m) =>
    m.surface != 'standard' && m.surface != 'translated';

/// Whether the library forms draw [m]: a material with a custom surface or
/// a vertex function.
bool libraryMaterial(LookMaterial m) => libraryCustom(m) || m.vertex != null;

/// The entry of [m] in a library, `<surface>|<vertex>` with `standard` and
/// `none` for the effect's own.
String libraryEntryKey(LookMaterial m) =>
    // alloc: an entry key once per material read
    '${libraryCustom(m) ? m.surface : 'standard'}|${m.vertex ?? 'none'}';

/// Whether a standard material's form declares the maps past the base.
bool libraryMaps(LookMaterial m) =>
    !libraryCustom(m) &&
    (m.normal != null ||
        m.specular != null ||
        m.gloss == 'specularRed' ||
        m.emissive != null);

/// The static values of the library form that draws [m]'s entry with
/// [needs] at the slice program's key bits [staticBits] and [dynamicBits],
/// on a mesh whose tangents the form reads with [tangent] and whose UV set
/// 1 with [uv1].
Map<String, int> libraryForm({
  required int staticBits,
  required int dynamicBits,
  required LookMaterial m,
  required LibraryNeeds needs,
  required bool tangent,
  required bool uv1,
}) {
  int bit(bool b) => b ? 1 : 0;
  // alloc: a form once per draw made anew
  return {
    'SKINNED': bit(staticBits & skinningCompute != 0),
    'TANGENT': bit(tangent),
    'UV1': bit(uv1),
    'LIGHTMAP': bit(staticBits & lgtTexture != 0),
    'ENLIGHTEN': bit(dynamicBits & enlTexture != 0),
    'CIN_LIGHTING': bit(dynamicBits & cinLighting != 0),
    'GLOW': bit(m.glow != null),
    'ENV_LIGHTING': bit(dynamicBits & envLighting != 0),
    'LINE_DEPTH': bit(dynamicBits & lineDepthAlphaTest != 0),
    'MAPS': bit(libraryMaps(m)),
    'SURFACE': bit(libraryCustom(m)),
    'ANIMATED': bit(m.vertex != null),
    'COLOR': bit(needs.color),
    'DATA': bit(needs.data),
    'UV2': bit(needs.uv2),
  };
}

/// The depth effects whose library forms an episode's cook writes for its
/// materials with a vertex function, by their files without the extension.
/// A pulled pass draws the forms of the first two pulled.
const depthLibraryEffects = ['depth/shadow', 'depth/gbuffer', 'depth/prez'];

/// The folder of an episode's library forms of the depth effects in its
/// cooked programs.
const depthLibraryFolder = 'DepthLibrary';

/// Whether the alpha forms of the G-buffer and pre-Z test [m]'s alpha: a
/// standard material that tests its base texture's alpha at the first UV
/// set against its cutoff. A base input without a texture samples the
/// engine's black.
bool depthLibraryAlpha(LookMaterial m) =>
    m.surface == 'standard' &&
    !m.alphaFromVertexColor &&
    m.alphaCutoff != null &&
    m.alphaFromBase &&
    (m.base?.texCoord == 0 || m.emptyBase);

/// The static values of a depth library form in the order of its key:
/// SKINNED for a skinned key, COLOR for entries that read the vertex colour, ALPHA for the G-buffer's
/// and pre-Z's standard alpha test, OUTPUT_DEPTH for the G-buffer's linear
/// depth, SURFACE for entries whose custom surface tests the alpha, with
/// UV1, UV2, DATA and TANGENT for what the surface reads of the mesh and of
/// its second UV function. Every form reads the mesh's normal.
const depthLibraryStatics = [
  'SKINNED',
  'COLOR',
  'ALPHA',
  'OUTPUT_DEPTH',
  'SURFACE',
  'UV1',
  'UV2',
  'DATA',
  'TANGENT',
];

/// The key of the library form of the depth effect [effect] with the
/// static values [form] ([depthLibraryStatics]), such as
/// `depth/shadow:COLOR=1,ALPHA=0,…`.
String depthLibraryFormKey(String effect, Map<String, int> form) =>
    // alloc: a form key once per draw made anew
    '$effect:${[for (final s in depthLibraryStatics) '$s=${form[s] ?? 0}'].join(',')}';

/// Whether a form reads the mesh's tangents for [m] where the mesh has
/// them: a custom surface with a normal map or a standard normal map.
bool libraryTangent(LookMaterial m) =>
    libraryCustom(m) ? m.flags.contains('normal') : m.normal != null;

/// The value of SHADING for [m]: a custom surface's by its flags, as the
/// slice's programs define SURFACE_UNLIT, SURFACE_SPECULAR, SURFACE_SHEEN
/// and SURFACE_DIELECTRIC, a standard material's by its `shading`. Null for
/// a model that the effect does not draw.
int? libraryShading(LookMaterial m) {
  if (!libraryCustom(m)) {
    return switch (m.shading) {
      'unlit' => 0,
      'diffuse' => 1,
      'specular' => 2,
      'cloth' => 3,
      'water' => 4,
      _ => null,
    };
  }
  final f = m.flags;
  if (f.contains('unlit')) return 0;
  if (!f.contains('specular')) return 1;
  if (f.contains('sheen')) return 3;
  if (f.contains('dielectric')) return 4;
  return 2;
}

/// A member of an entry's block: its name, its first word in the entry's
/// rows and its scalars.
typedef LibraryMember = ({String name, int at, int size});

/// An entry of a library: its members in the entry's rows, its custom
/// surface's samplers, which are the form's texture inputs in order, and
/// what it reads of the vertex.
class LibraryLayout {
  LibraryLayout(
    this.members,
    this.samplers,
    this.rows,
    this.needs, {
    this.discards = false,
    this.skinnedVertex = false,
  });
  final List<LibraryMember> members;
  final List<String> samplers;
  final int rows;
  final LibraryNeeds needs;

  /// Whether the entry's custom surface discards, the alpha test of its
  /// depth passes.
  final bool discards;

  /// Whether the entry's vertex function has a skinned form, which a skinned
  /// key's draw takes.
  final bool skinnedVertex;

  Map<String, Object?> toJson() => {
    'members': [
      for (final m in members) [m.name, m.at, m.size],
    ],
    'samplers': samplers,
    'rows': rows,
    'needs': [
      if (needs.color) 'color',
      if (needs.data) 'data',
      if (needs.uv1) 'uv1',
      if (needs.uv2) 'uv2',
    ],
    if (discards) 'discards': true,
    if (skinnedVertex) 'skinnedVertex': true,
  };

  static LibraryLayout fromJson(Map j) {
    final needs = (j['needs'] as List).cast<String>();
    return LibraryLayout(
      [
        for (final m in (j['members'] as List).cast<List>())
          (name: m[0] as String, at: m[1] as int, size: m[2] as int),
      ],
      (j['samplers'] as List).cast<String>(),
      j['rows'] as int,
      (
        color: needs.contains('color'),
        data: needs.contains('data'),
        uv1: needs.contains('uv1'),
        uv2: needs.contains('uv2'),
      ),
      discards: j['discards'] == true,
      skinnedVertex: j['skinnedVertex'] == true,
    );
  }
}

/// A library form as the index holds it: the file name of its stages, its
/// entries' keys, the rows of the entries' blocks that each stage declares,
/// its texture inputs and the frame's textures that its surfaces sample,
/// and whether its vertex stage reads the scene's block.
typedef LibraryFormInfo = ({
  String program,
  List<String> entries,
  int pixelRows,
  int vertexRows,
  int inputs,
  List<String> frameTextures,
  bool scene,
});

/// An episode's library index, `shaders/library.json`: every entry by its
/// key in the order of its index, which the standard block's draw word holds
/// from bit 16, and the forms by their keys.
class LibraryIndex {
  LibraryIndex(this.entries, this.forms)
    : _index = {for (final (i, k) in entries.keys.indexed) k: i};
  final Map<String, LibraryLayout> entries;
  final Map<String, LibraryFormInfo> forms;
  final Map<String, int> _index;

  /// The index of entry [key], or null for an entry the cook refused.
  int? indexOf(String key) => _index[key];

  /// The rows that a draw of entry [key] binds: the most that a stage of a
  /// form of the entry declares, and at least the entry's own.
  int rowsOf(String key) => _rows[key] ??= _rowsOf(key);
  final _rows = <String, int>{};

  // alloc-cold: once per entry.
  int _rowsOf(String key) {
    var n = entries[key]?.rows ?? 0;
    for (final f in forms.values) {
      if (!f.entries.contains(key)) continue;
      if (f.pixelRows > n) n = f.pixelRows;
      if (f.vertexRows > n) n = f.vertexRows;
    }
    return n;
  }

  String encode() => const JsonEncoder.withIndent(' ').convert({
    'entries': {
      for (final MapEntry(:key, :value) in entries.entries) key: value.toJson(),
    },
    'forms': {
      for (final MapEntry(:key, :value) in forms.entries)
        key: {
          'program': value.program,
          'entries': value.entries,
          'pixelRows': value.pixelRows,
          'vertexRows': value.vertexRows,
          'inputs': value.inputs,
          'frameTextures': value.frameTextures,
          'scene': value.scene,
        },
    },
  });

  static LibraryIndex parse(String text) {
    final j = jsonDecode(text) as Map;
    return LibraryIndex(
      {
        for (final MapEntry(:key, :value) in (j['entries'] as Map).entries)
          key as String: LibraryLayout.fromJson(value as Map),
      },
      {
        for (final MapEntry(:key, :value) in (j['forms'] as Map).entries)
          key as String: (
            program: value['program'] as String,
            entries: (value['entries'] as List).cast<String>(),
            pixelRows: value['pixelRows'] as int,
            vertexRows: value['vertexRows'] as int,
            inputs: value['inputs'] as int,
            frameTextures: (value['frameTextures'] as List).cast<String>(),
            scene: value['scene'] as bool,
          ),
      },
    );
  }
}

/// The rows of [m]'s entry with the layout [layout], [rows] rows of four
/// words: each member the agent's value from [agent] by member name,
/// converted by its entry of `conversions`, or else the material's own from
/// `parameters`. A member of a UV transform that agents move holds its half
/// of the transform made from the parts, each the agent's property from
/// [property] by its runtime name or the material's own.
// alloc-cold: once per material's values made.
Uint8List libraryBlock(
  LookMaterial m,
  LibraryLayout layout,
  int rows, {
  List<double>? Function(String member, int size)? agent,
  double? Function(String property)? property,
}) {
  final out = Float32List(rows * 4);
  for (final member in layout.members) {
    final moved = switch (m.transforms[member.name]) {
      (final t, final half) => switch (movedTransform(
        t,
        property ?? (_) => null,
      )) {
        final six? => half == 0 ? six.sublist(0, 4) : six.sublist(4, 6),
        null => null,
      },
      null => null,
    };
    final v =
        moved ??
        switch (agent?.call(member.name, member.size)) {
          final a? => convertedParameter(m.conversions[member.name], a),
          null => keyFloats(m.parameters[member.name], member.size),
        };
    if (v == null) continue;
    for (var i = 0; i < member.size && i < v.length; i++) {
      if (member.at + i < out.length) out[member.at + i] = v[i];
    }
  }
  return out.buffer.asUint8List();
}

/// The standard block of a custom surface's entry: the bits that a library
/// form reads of it, a reflecting and an untinted surface, the draw's bits
/// [draw] with the entry's index from bit 16, and the lobe power of a cloth.
// alloc-cold: once per material's values made.
Uint8List libraryStandardBlock(LookMaterial m, int draw) {
  final out = Float32List(standardBlockRows * 4);
  final bits = out.buffer.asUint32List();
  out
    ..[13] = 1
    ..[14] = 1
    ..[15] = m.lobePower ?? 0;
  bits[16] =
      (m.flags.contains('reflects') ? StandardBits.normalized : 0) |
      (m.flags.contains('untinted') ? StandardBits.untinted : 0);
  bits[18] = draw;
  return out.buffer.asUint8List();
}
