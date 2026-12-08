import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart'
    show textureImage, textureImageUri;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../util.dart';
import 'd3dmesh_material_gltf.dart';
import 'material_gltf.dart';
import 'material_vertex.dart';

/// The counts of a [writeGltfMaterials] run.
class GltfMaterialsSummary {
  int standard = 0, custom = 0, translated = 0, files = 0;

  /// Materials of a custom surface or a translated program, by reason.
  final refusals = <String, int>{};

  /// Materials with an empty texture input, with a value that glTF holds
  /// only with the exact one in the extension, with runtime overrides and
  /// with a body whose pre-shader code is another material's.
  int empty = 0, exact = 0, runtime = 0, foreignValues = 0;

  /// Standard materials with a values function, those whose runtime fields
  /// have none by reason, and texture fields whose coordinates a runtime
  /// parameter feeds.
  int values = 0, runtimeTransforms = 0;
  final valuesRefusals = <String, int>{};

  /// Materials with a vertex function, the reasons of those whose depth
  /// programs give none, materials whose alpha test takes the vertex
  /// colour's alpha, cloth materials with a lobe power and materials with a
  /// member's conversion of an agent's value.
  int vertex = 0, vertexColorAlpha = 0, lobePower = 0, conversions = 0;
  final vertexRefusals = <String, int>{};

  /// The custom surfaces, the values functions and the vertex functions
  /// written.
  final surfaces = <String>{};
  final valueFiles = <String>{};
  final vertexFiles = <String>{};

  /// Materials that no record or chain was found for, by file.
  final missing = <String>[];

  Map<String, Object?> toJson() => {
    'files': files,
    'standard': standard,
    'custom': custom,
    'translated': translated,
    'surfaces': surfaces.length,
    'empty': empty,
    'exact': exact,
    'runtime': runtime,
    'foreignValues': foreignValues,
    'values': values,
    'valueFiles': valueFiles.length,
    'valuesRefusals': valuesRefusals,
    'runtimeTransforms': runtimeTransforms,
    'vertex': vertex,
    'vertexFiles': vertexFiles.length,
    'vertexRefusals': vertexRefusals,
    'vertexColorAlpha': vertexColorAlpha,
    'lobePower': lobePower,
    'conversions': conversions,
    'missing': missing,
    'refusals': Map.fromEntries(
      refusals.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
    ),
  };
}

/// Writes the glTF form of every S2 material of the slice [dir]
/// (formats/port/material-extension.md). Each mesh `.glb` gets its JSON chunk
/// again with its binary chunk as it was, each `materials/<file>.gltf` is
/// written again and the custom surfaces go under `surfaces/`. The records
/// `MCSM_telltale_material` and `extras` stay.
///
/// [write] writes a file of the slice. [propRoot] gives a prop's record
/// root where the slice cannot read its records yet. [samplerState] gives
/// a texture's sampler state by its file name, such as `obj_x.d3dtx`, and null
/// when the slice lacks the texture.
/// [name] gives a key's name.
GltfMaterialsSummary writeGltfMaterials(
  String dir, {
  required void Function(String rel, List<int> bytes) write,
  Map<String, Object?>? Function(String prop)? propRoot,
  int? Function(String file)? samplerState,
  String? Function(String key)? name,
}) {
  final summary = GltfMaterialsSummary();
  final assets = SliceAssets(dir, propRoot: propRoot);
  final sm = SliceMaterials(dir);
  final bodies = _MeshBodies(dir);
  final names = _KeyNames(dir, name);
  int? sampler(String file) => samplerState != null
      ? samplerState(file)
      : switch (sliceTextureInfo(dir, _textureStem(file))) {
          null => null,
          final j => (j['samplerState'] as int?) ?? 0x11,
        };

  for (final file in sm.files().toList()..sort()) {
    final own = sliceGameFile(dir, 'materials/$file.gltf');
    final isMesh = file.endsWith('.d3dmesh');
    final stem = isMesh ? file.substring(0, file.length - 8) : file;
    final glbFile = own == null ? sliceGameFile(dir, 'meshes/$stem.glb') : null;
    if (own == null && glbFile == null) continue;
    final Uint8List? glb = glbFile?.bytes();
    final json = glb != null
        ? readGlbJson(glb)
        : (jsonDecode(own!.readAsString()) as Map).cast<String, Object?>();
    final doc = _Doc(json, sampler);
    final uvSets = _uvSets(json);
    var changed = false;
    for (final (i, mat)
        in (json['materials'] as List? ?? const []).cast<Map>().indexed) {
      final record = ((mat['extensions'] as Map?)?[materialExtension] as Map?)
          ?.cast<String, Object?>();
      if (record == null) continue;
      final found = isMesh
          ? assets.materialOfHandle(stem, record['resource'] as String)
          : record['key'] == '__T3MaterialData__'
          ? assets.propMaterial(file)
          : null;
      if (found == null) {
        summary.missing.add('$file#$i');
        continue;
      }
      final g = gltfMaterial(
        MaterialSource(
          record: record,
          material: found.compiled,
          chain: found.chain,
          body: bodies.of,
          vertexBody: bodies.vertexOf,
          lobe: bodies.lobe,
          depth: bodies.depth,
          depthSkinned: bodies.depthSkinned,
          backFaces: bodies.backFaces,
          texture: doc.texture,
          name: names.of,
          uvSets: uvSets[i] ?? (isMesh ? const {} : const {'uv0': 0, 'uv1': 1}),
        ),
      );
      if (g == null) continue;
      _apply(mat.cast<String, Object?>(), g);
      changed = true;
      doc.used.addAll(g.used);
      final own = (g.fields['extensions'] as Map)[ownMaterialExtension] as Map;
      if (g.refusal == null) {
        summary.standard++;
      } else {
        own['surface'] == 'translated'
            ? summary.translated++
            : summary.custom++;
        final why = g.refusal!.split(' at ').first;
        summary.refusals[why] = (summary.refusals[why] ?? 0) + 1;
      }
      if (own.containsKey('emptyTextures')) summary.empty++;
      if (own.containsKey('exact')) summary.exact++;
      if (own.containsKey('runtime')) summary.runtime++;
      if (!g.ownValues) summary.foreignValues++;
      if (g.surface case final s? when summary.surfaces.add(s.path)) {
        write(s.path, utf8.encode(s.text));
      }
      summary.runtimeTransforms += g.runtimeTransforms;
      if (g.valuesRefusal case final why?) {
        summary.valuesRefusals[why] = (summary.valuesRefusals[why] ?? 0) + 1;
      }
      if (g.values case final v?) {
        summary.values++;
        if (summary.valueFiles.add(v.path)) write(v.path, utf8.encode(v.text));
      }
      if (g.vertex case final v?) {
        summary.vertex++;
        if (summary.vertexFiles.add(v.path)) write(v.path, utf8.encode(v.text));
      }
      if (g.vertexRefusal case final why?) {
        summary.vertexRefusals[why] = (summary.vertexRefusals[why] ?? 0) + 1;
      }
      if (own.containsKey('alphaFromVertexColor')) summary.vertexColorAlpha++;
      if (own.containsKey('lobePower')) summary.lobePower++;
      if (own.containsKey('conversions')) summary.conversions++;
    }
    if (!changed) continue;
    doc.finish();
    summary.files++;
    if (glb != null) {
      write('meshes/$stem.glb', replaceGlbJson(glb, json));
    } else {
      write(
        'materials/$file.gltf',
        utf8.encode(const JsonEncoder.withIndent(' ').convert(json)),
      );
    }
  }
  return summary;
}

/// Writes the glTF form of every D3DMesh material of the slice [dir], in its
/// meshes and rigs, from S1's material classification
/// (formats/port/material-extension.md "D3DMesh materials"). Each `.glb` gets
/// its JSON chunk again with its binary chunk as it was. [write] and
/// [samplerState] are those of [writeGltfMaterials].
GltfMaterialsSummary writeD3dMeshGltfMaterials(
  String dir, {
  required void Function(String rel, List<int> bytes) write,
  int? Function(String file)? samplerState,
}) {
  final summary = GltfMaterialsSummary();
  int? sampler(String file) => samplerState != null
      ? samplerState(file)
      : switch (sliceTextureInfo(dir, _textureStem(file))) {
          null => null,
          final j => (j['samplerState'] as int?) ?? 0x11,
        };
  for (final sub in const ['meshes', 'rigs']) {
    final entries = [
      for (final e in sliceEntries(dir, sub))
        if (e.file case final f? when e.rel.endsWith('.glb')) (e.rel, f),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (rel, f) in entries) {
      final classified = TtMaterial.fromGlb(GlbSource.of(f));
      final glb = f.bytes();
      final json = readGlbJson(glb);
      final doc = _Doc(json, sampler);
      var changed = false;
      for (final mat in (json['materials'] as List? ?? const []).cast<Map>()) {
        final t = classified[mat['name']];
        if (t == null) continue;
        final g = d3dMeshGltfMaterial(
          mat.cast<String, Object?>(),
          t,
          (path) => doc.texture('${_imageStem(path)}.d3dtx'),
        );
        _apply(mat.cast<String, Object?>(), g);
        doc.used.addAll(g.used);
        changed = true;
        summary.standard++;
      }
      if (!changed) continue;
      doc.finish();
      summary.files++;
      write(rel, replaceGlbJson(glb, json));
    }
  }
  return summary;
}

/// The stem of a texture image's path, as `textures/<stem>.ktx2` has it.
String _imageStem(String path) {
  final f = path.substring(path.lastIndexOf('/') + 1);
  return f.endsWith('.ktx2') ? f.substring(0, f.length - 5) : f;
}

/// Sets [g]'s members on glTF material [mat], with the ones an earlier write
/// set removed first.
void _apply(Map<String, Object?> mat, GltfMaterial g) {
  for (final k in gltfMaterialMembers) {
    mat.remove(k);
  }
  final ext = ((mat['extensions'] as Map?) ?? {}).cast<String, Object?>();
  for (final k in gltfMaterialExtensions) {
    ext.remove(k);
  }
  for (final MapEntry(:key, :value) in g.fields.entries) {
    if (key != 'extensions') mat[key] = value;
  }
  ext.addAll((g.fields['extensions'] as Map).cast<String, Object?>());
  mat['extensions'] = ext;
}

/// The glTF UV sets of each material of a mesh document, from the
/// `extras.uvSets` of the meshes whose primitives draw it.
Map<int, Map<String, int>> _uvSets(Map<String, Object?> json) {
  final out = <int, Map<String, int>>{};
  for (final m in (json['meshes'] as List? ?? const []).cast<Map>()) {
    final sets = ((m['extras'] as Map?)?['uvSets'] as Map?)
        ?.cast<String, int>();
    for (final p in (m['primitives'] as List? ?? const []).cast<Map>()) {
      if (p['material'] case final int i) out[i] ??= sets ?? const {};
    }
  }
  return out;
}

/// The textures, images and samplers of one glTF document, added to as the
/// writer asks for textures.
class _Doc {
  _Doc(this.json, this.sampler);
  final Map<String, Object?> json;
  final int? Function(String file) sampler;
  final used = <String>{};
  final _byFile = <String, int?>{};

  int? texture(String file) => _byFile.putIfAbsent(file, () {
    final state = sampler(file);
    final stem = _textureStem(file);
    if (state == null) return null;
    final uri = textureImageUri(stem);
    final images = _cast('images'), textures = _cast('textures');
    var image = images.indexWhere((i) => i['uri'] == uri);
    if (image < 0) {
      images.add(textureImage(uri));
      image = images.length - 1;
    }
    final at = textures.indexWhere((t) => t['source'] == image);
    if (at >= 0) return at;
    final samplers = _cast('samplers');
    final s = _gltfSampler(state);
    var si = samplers.indexWhere((x) => _same(x, s));
    if (si < 0) {
      samplers.add(s);
      si = samplers.length - 1;
    }
    textures.add({'sampler': si, 'source': image});
    return textures.length - 1;
  });

  List<Map<String, Object?>> _cast(String k) {
    final l = (json[k] as List?) ?? [];
    final out = [for (final x in l) (x as Map).cast<String, Object?>()];
    json[k] = out;
    return out;
  }

  /// Sets `extensionsUsed` to the document's own extensions and the ones
  /// that the writer used.
  void finish() {
    final had = [
      for (final e in (json['extensionsUsed'] as List? ?? const []))
        if (!gltfMaterialExtensions.contains(e)) e as String,
    ];
    json['extensionsUsed'] = [
      ...had,
      for (final e in gltfMaterialExtensions)
        if (used.contains(e)) e,
    ];
  }
}

bool _same(Map a, Map b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// Returns a glTF sampler for a texture's sampler state. Bits 0–3 and 4–7 are
/// the wrap of U and V with 0 to clamp, 2 for a border and others to repeat,
/// and bit 8 filters, as `textureSampler` reads them. glTF has no border, and
/// a border clamps.
Map<String, Object?> _gltfSampler(int state) {
  int wrap(int v) => v == 0 || v == 2 ? 33071 : 10497;
  final filtered = state & 0x100 != 0;
  return {
    'magFilter': filtered ? 9729 : 9728,
    'minFilter': filtered ? 9987 : 9984,
    'wrapS': wrap(state & 0xf),
    'wrapT': wrap(state >> 4 & 0xf),
  };
}

/// The Mesh body of each material CRC that the slice's programs include.
/// The translated programs of the slice's Mesh and depth effects by CRC,
/// each with the body that it includes.
class _MeshBodies {
  _MeshBodies(this.dir);
  final String dir;
  final _bodies = <String, String?>{};
  final _vertexBodies = <String, String?>{};
  final _lobes = <String, (int, int)?>{};
  final _backFaces = <String, bool>{};
  final _depth = <String, DepthStages?>{};

  /// The program files of each effect and CRC. A slice keeps each effect's
  /// programs in one folder. The bundle step of a game folder shards them
  /// into numbered folders.
  late final Map<(String, String), List<String>> _stages = () {
    final out = <(String, String), List<String>>{};
    final pattern = RegExp(
      r'^shaders/programs/((\w+)/(?:\d+/)?([0-9a-f]{16})\.q0\.s\w+\.d\w+\.p0\.(?:frag|vert))$',
    );
    for (final effect in const [
      'Mesh',
      'ScenePreZ',
      'SceneGBuffer',
      'SceneShadowMap',
    ]) {
      for (final e in sliceEntries(
        dir,
        'shaders/programs/$effect',
        recursive: true,
      )) {
        final m = pattern.firstMatch(e.rel);
        if (m != null) (out[(m[2]!, m[3]!)] ??= []).add(m[1]!);
      }
    }
    for (final l in out.values) {
      l.sort();
    }
    return out;
  }();

  String? _text(String stage) =>
      sliceGameFile(dir, 'shaders/programs/$stage')?.readAsString();

  String? _body(String program) {
    final include = RegExp(
      r'#include "(\w+/bodies/\w+\.glsl)"',
    ).firstMatch(program);
    return include == null ? null : _text(include[1]!);
  }

  String? of(String crc) => _bodies.putIfAbsent(crc, () {
    final stage = _stages[('Mesh', crc)]?.where((s) => s.endsWith('.frag'));
    final text = stage == null || stage.isEmpty ? null : _text(stage.first);
    return text == null ? null : _body(text);
  });

  /// The body of a Mesh vertex stage of [crc].
  String? vertexOf(String crc) => _vertexBodies.putIfAbsent(crc, () {
    final stage = _stages[('Mesh', crc)]?.where((s) => s.endsWith('.vert'));
    final text = stage == null || stage.isEmpty ? null : _text(stage.first);
    return text == null ? null : _body(text);
  });

  /// The scalar of the sheen's lobe power that a Mesh program of [crc] reads
  /// (`LOBE_POWER`, which the slicer defines in the forms that light the
  /// sheen), as (buffer, scalar).
  (int, int)? lobe(String crc) => _lobes.putIfAbsent(crc, () {
    for (final s in _stages[('Mesh', crc)] ?? const <String>[]) {
      if (!s.endsWith('.frag')) continue;
      final text = _text(s);
      if (text == null) continue;
      final m = RegExp(
        r'^#define LOBE_POWER uintBitsToFloat\((cb\d+)\.data\[(\d+)\]\.([xyzw])\)$',
        multiLine: true,
      ).firstMatch(text);
      if (m == null) continue;
      final base = RegExp(
        '^#define BufferMaterialBase_B ${m[1]}\$',
        multiLine: true,
      ).hasMatch(text);
      return (base ? 0 : 1, int.parse(m[2]!) * 4 + 'xyzw'.indexOf(m[3]!));
    }
    return null;
  });

  /// Whether a Mesh program of [crc] reads the side of the face, which the
  /// slicer marks `TWO_SIDED` (the shipped stage reads SV_IsFrontFace).
  bool backFaces(String crc) => _backFaces.putIfAbsent(crc, () {
    for (final s in _stages[('Mesh', crc)] ?? const <String>[]) {
      if (!s.endsWith('.frag')) continue;
      if (_text(s)?.contains('\n#define TWO_SIDED\n') ?? false) return true;
    }
    return false;
  });

  /// The vertex stage's body of the first of pre-Z, the G-buffer and the
  /// shadow that has a program of [crc] at the skinned key, the world
  /// position from the frame's skinning.
  String? depthSkinned(String crc) {
    for (final effect in const [
      'ScenePreZ',
      'SceneGBuffer',
      'SceneShadowMap',
    ]) {
      for (final s in _stages[(effect, crc)] ?? const <String>[]) {
        if (!s.contains('.s0000000000008.d00000000.') || !s.endsWith('.vert')) {
          continue;
        }
        final vertex = _text(s);
        final body = vertex == null ? null : _body(vertex);
        if (body != null) return body;
      }
    }
    return null;
  }

  /// The vertex and pixel stages of the first of pre-Z, the G-buffer and
  /// the shadow that has a program of [crc] at the plain key.
  DepthStages? depth(String crc) => _depth.putIfAbsent(crc, () {
    for (final effect in const [
      'ScenePreZ',
      'SceneGBuffer',
      'SceneShadowMap',
    ]) {
      final plain = [
        for (final s in _stages[(effect, crc)] ?? const <String>[])
          if (s.contains('.s0000000000000.d00000000.')) s,
      ];
      final vert = plain.where((s) => s.endsWith('.vert')).firstOrNull;
      if (vert == null) continue;
      final vertex = _text(vert);
      final vertexBody = vertex == null ? null : _body(vertex);
      if (vertex == null || vertexBody == null) continue;
      final frag = plain.where((s) => s.endsWith('.frag')).firstOrNull;
      final pixel = frag == null ? null : _text(frag);
      // The G-buffer's pixel stage tests the alpha where pre-Z has none.
      final gbuffer = effect == 'ScenePreZ' && pixel == null
          ? [
              for (final s
                  in _stages[('SceneGBuffer', crc)] ?? const <String>[])
                if (s.contains('.s0000000000000.d00000000.') &&
                    s.endsWith('.frag'))
                  s,
            ].firstOrNull
          : null;
      final test = pixel ?? (gbuffer == null ? null : _text(gbuffer));
      return (
        vertex: vertex,
        vertexBody: vertexBody,
        pixel: test,
        pixelBody: test == null ? null : _body(test),
      );
    }
    return null;
  });
}

/// Key names by their 16 hex digits, from the embedded material props' keys
/// and then from the caller.
class _KeyNames {
  _KeyNames(this.dir, this.other);
  final String dir;
  final String? Function(String key)? other;

  late final Map<String, String> _names = () {
    final out = <String, String>{};
    for (final sub in const ['meshes', 'rigs']) {
      for (final f in sliceFiles(dir, sub)) {
        if (!f.baseName.endsWith('.glb')) continue;
        for (final m
            in (readGlbHead(f)['materials'] as List? ?? const []).cast<Map>()) {
          final props =
              ((m['extras'] as Map?)?['material'] as Map?)?['properties']
                  as Map?;
          for (final k in props?.keys ?? const <Object?>[]) {
            final n = k as String;
            if (_hex.hasMatch(n)) continue;
            out[symbolConcat('0' * 16, n)] = n;
          }
        }
      }
    }
    return out;
  }();

  static final _hex = RegExp(r'^[0-9a-f]{16}$');

  String? of(String key) => _names[key] ?? other?.call(key);
}

/// The stem of a texture file in a slice, as `textures/<stem>.ktx2` has it.
String _textureStem(String file) {
  final dot = file.lastIndexOf('.');
  return safeFileName(dot < 0 ? file : file.substring(0, dot));
}
