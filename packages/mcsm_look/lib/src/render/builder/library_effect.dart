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

/// Returns the library form of the episode's index [index] that stands for
/// the slice's main pass program [key] for the material [m] on the mesh
/// [mesh], as the cook made its forms (library_cook.dart), with its stages'
/// interfaces from [records] (the cooked programs'), or null for the slice's
/// program: a key that the effect does not stand for, a mesh that lacks a
/// stream that the form reads, or an entry or a form that the cook did not
/// write.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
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
  if (skinned && m.vertex != null ||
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
    baseInput: -1,
    baseName: null,
    roles: form['SURFACE'] != 1,
    library: info,
  );
}

/// mesh_clustered's forms, for the constants' ids of the library forms,
/// which take its specialized features.
final _forms = EffectForms(effectTable['mesh/mesh_clustered']!);
