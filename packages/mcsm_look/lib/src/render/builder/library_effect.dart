import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/library_form.dart';
import '../materials/look_material.dart';
import '../materials/mesh_streams.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'shadow_effect.dart';

/// The folder of an episode's library forms in its cooked programs.
const libraryProgramFolder = 'MeshLibrary';

/// A library form's draw of a material's main pass: the effect and the
/// material's entry in the episode's library.
typedef LibraryDraw = ({DepthEffect effect, int entry, LibraryLayout layout});

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// Returns the library form of the episode's index [index] that stands for
/// the slice's main pass program [key] for the material [m] on the mesh
/// [mesh], as the cook made its forms (library_cook.dart), with its stages'
/// interfaces from [records] (the cooked programs'), or null for the slice's
/// program: a key that the effect does not stand for, a mesh that lacks a
/// stream that the form reads, or an entry or a form that the cook did not
/// write.
LibraryDraw? libraryDraw(
  LibraryIndex index,
  ProgramKey key,
  LookMaterial m,
  MeshStreams mesh,
  ShaderRecord? Function(String id) records,
) {
  if (key.effect != 0 ||
      key.staticBits & ~libraryStaticBits != 0 ||
      key.dynamicBits & ~libraryDynamicBits != 0) {
    return null;
  }
  final entryKey = libraryEntryKey(m);
  final entry = index.indexOf(entryKey);
  final layout = index.entries[entryKey];
  final shading = libraryShading(m);
  if (entry == null || layout == null || shading == null) return null;
  final skinned = key.staticBits & skinningCompute != 0;
  final lightmap = key.staticBits & lgtTexture != 0;
  final enlighten = key.dynamicBits & enlTexture != 0;
  final needs = layout.needs;
  // alloc: a draw made anew
  bool has(String semantic, int set) => mesh.attribute(semantic, set) != null;
  if (skinned && m.vertex != null && !layout.skinnedVertex ||
      !has('TEXCOORD', 0) ||
      lightmap && !has('TEXCOORD', 5) ||
      enlighten && !has('TEXCOORD', 4) ||
      needs.color && !has('COLOR', 0) ||
      needs.uv1 && !has('TEXCOORD', 1) ||
      needs.uv2 && !has('TEXCOORD', 2)) {
    return null;
  }
  final custom = libraryCustom(m);
  final form = libraryForm(
    staticBits: key.staticBits,
    dynamicBits: key.dynamicBits,
    m: m,
    needs: needs,
    tangent: has('TANGENT', 0) && libraryTangent(m),
    uv1: custom ? needs.uv1 : has('TEXCOORD', 1),
  );
  final formKey = libraryFormKey(form);
  final info = index.forms[formKey];
  if (info == null || !info.entries.contains(entryKey)) return null;
  final specular = !custom && (m.specular != null || m.gloss == 'specularRed');
  // In the order of mesh_clustered's declarations.
  // alloc: a draw made anew
  final values = {
    'SHADING': shading,
    'ENV_KEY_LIGHT': key.dynamicBits & envKeyLight != 0 ? 1 : 0,
    'NORMAL_MAP': (custom ? m.flags.contains('normal') : m.normal != null)
        ? 1
        : 0,
    'SPECULAR_MAP': specular ? 1 : 0,
    'EMISSIVE_MAP': !custom && m.emissive != null ? 1 : 0,
    'ENVIRONMENT': !custom && m.environment != null ? 1 : 0,
  };
  // alloc: a draw made anew
  final constants = [for (final c in _forms.effect.constants) values[c.name]!];
  // alloc: a draw made anew
  final made = _made[index] ??= {};
  // alloc: a draw made anew
  final at = '$formKey/$constants';
  final effect = made.containsKey(at)
      ? made[at]
      : made[at] = _effect(info, form, constants, records);
  if (effect == null) return null;
  // alloc: a draw made anew
  return (effect: effect, entry: entry, layout: layout);
}

/// The effects made per index, by form and constants.
final _made = Expando<Map<String, DepthEffect?>>('library effects');

// alloc-cold: once per form and constants.
DepthEffect? _effect(
  LibraryFormInfo info,
  Map<String, int> form,
  List<int> constants,
  ShaderRecord? Function(String id) records,
) {
  final vertex = '$libraryProgramFolder/${info.program}.vert';
  final pixel = '$libraryProgramFolder/${info.program}.frag';
  final vertexRecord = records(vertex), pixelRecord = records(pixel);
  if (vertexRecord == null || pixelRecord == null) return null;
  return (
    program: EffectProgram(
      vertex,
      pixel,
      _forms.program(const [], constants).constants,
    ),
    vertex: vertexRecord,
    pixel: true,
    pixelRecord: pixelRecord,
    roles: form['SURFACE'] != 1,
    library: info,
  );
}

/// mesh_clustered's forms, for the constants' ids of the library forms,
/// which take its specialized features.
final _forms = EffectForms(effectTable['mesh/mesh_clustered']!);

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// Returns the library form of the depth effect of pass type [passType]
/// (pre-Z 1, shadow map 2, G-buffer 5) in the episode's index [index] for
/// the program key [key], the material [m] and the mesh [mesh], with its
/// stages' interfaces from [records]. Null for a material without a vertex
/// function and without a custom surface that discards, a key that the
/// effect does not draw, a skinned key of a vertex function without a
/// skinned form, a mesh that lacks a stream that the form reads, or an
/// entry or a form that the cook did not write. The G-buffer's and pre-Z's
/// form tests the standard alpha of a material that [depthLibraryAlpha]
/// takes, or runs its custom surface over its texture inputs.
DepthEffect? depthLibraryDraw(
  LibraryIndex index,
  ProgramKey key,
  int passType,
  LookMaterial m,
  MeshStreams mesh,
  ShaderRecord? Function(String id) records,
) {
  final (effect, id, dynamics) = switch (passType) {
    1 => ('depth/prez', 9, alphaTest),
    2 => ('depth/shadow', 12, _clipPlanes | meshShadowCascade),
    5 => ('depth/gbuffer', 13, alphaTest | programVarAlpha | _outputDepth),
    _ => ('', -1, 0),
  };
  if (key.effect != id ||
      key.dynamicBits & ~dynamics != 0 ||
      key.staticBits & ~(skinningOn | skinningCompute) != 0) {
    return null;
  }
  final entryKey = libraryEntryKey(m);
  final layout = index.entries[entryKey];
  if (layout == null) return null;
  final skinned = key.staticBits & skinningCompute != 0;
  if (skinned && m.vertex != null && !layout.skinnedVertex) return null;
  final surface = passType != 2 && libraryCustom(m) && layout.discards;
  if (m.vertex == null && !surface) return null;
  final alpha = passType != 2 && !surface && depthLibraryAlpha(m);
  final depth = passType == 5 && key.dynamicBits & _outputDepth != 0;
  final needs = layout.needs;
  // alloc: a draw made anew
  bool has(String semantic, int set) => mesh.attribute(semantic, set) != null;
  if (!has('NORMAL', 0) ||
      needs.color && !has('COLOR', 0) ||
      (alpha || surface) && !has('TEXCOORD', 0) ||
      surface && needs.uv1 && !has('TEXCOORD', 1) ||
      surface && needs.uv2 && !has('TEXCOORD', 2)) {
    return null;
  }
  int bit(bool b) => b ? 1 : 0;
  final formKey = depthLibraryFormKey(effect, {
    'SKINNED': bit(skinned),
    'COLOR': bit(needs.color),
    'ALPHA': bit(alpha),
    'OUTPUT_DEPTH': bit(depth),
    if (surface) ...{
      'SURFACE': 1,
      'UV1': bit(needs.uv1),
      'UV2': bit(needs.uv2),
      'DATA': bit(needs.data),
      'TANGENT': bit(has('TANGENT', 0)),
    },
  });
  final info = index.forms[formKey];
  if (info == null || !info.entries.contains(entryKey)) return null;
  final cascade = key.dynamicBits & meshShadowCascade != 0 ? 1 : 0;
  final clip = key.dynamicBits & _clipPlanes != 0 ? 1 : 0;
  // alloc: a draw made anew
  final made = _depthMade[index] ??= {};
  // alloc: a draw made anew
  final at = '$formKey/$cascade$clip';
  return made.containsKey(at)
      ? made[at]
      : made[at] = _depthEffect(
          info,
          passType,
          alpha || surface,
          passType == 2
              ? _shadowForms.program(const [], [cascade, clip]).constants
              : null,
          records,
          cascade: cascade == 1,
          roles: alpha,
        );
}

/// SceneShadowMap's dynamic bit VAR_CAMERA_CLIP_PLANES and SceneGBuffer's
/// VAR_OUTPUT_DEPTH (formats/s2/shaders.md).
const _clipPlanes = 1 << 13, _outputDepth = 1 << 20;

/// The depth library's effects made per index, by form and constants.
final _depthMade = Expando<Map<String, DepthEffect?>>('depth library effects');

final _shadowForms = EffectForms(effectTable['depth/shadow']!);

// alloc-cold: once per form and constants.
DepthEffect? _depthEffect(
  LibraryFormInfo info,
  int passType,
  bool alpha,
  Float32List? constants,
  ShaderRecord? Function(String id) records, {
  required bool cascade,
  required bool roles,
}) {
  final vertex = '$depthLibraryFolder/${info.program}.vert';
  final pixel = '$depthLibraryFolder/${info.program}.frag';
  final vertexRecord = records(vertex), pixelRecord = records(pixel);
  if (vertexRecord == null || pixelRecord == null) return null;
  // A local light's map and pre-Z without an alpha test draw no pixel
  // stage.
  final draws = passType == 5 || passType == 2 && cascade || alpha;
  return (
    program: EffectProgram(vertex, pixel, constants),
    vertex: vertexRecord,
    pixel: draws,
    pixelRecord: alpha ? pixelRecord : null,
    roles: roles,
    library: info,
  );
}
