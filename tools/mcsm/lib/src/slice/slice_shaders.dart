import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

import 'shader_frame_s2.g.dart';
import 'shader_native_s2.dart';
import 'slice_programs_s2.dart';

/// The shader packs in the order their programs are looked up: the shared
/// `_mem` pack first (formats/s2/shaders.md "The packs").
const s2ShaderPacks = [
  'MC2_pc_Shaders_mem.t3fxpack',
  'MC2_pc_Shaders02.t3fxpack',
  'MC2_pc_Shaders03.t3fxpack',
  'MC2_pc_Shaders04.t3fxpack',
  'MC2_pc_Shaders05.t3fxpack',
];

/// The id of the empty pixel shader a slice carries for depth-only draws.
const s2NullPixelShader = 'mcsm_null';

const _nullPixel = '''#version 460 core
// Stands in for Direct3D's absent pixel shader in depth-only draws.
void main() {}
''';

/// The format tag of `shaders/programs.json`.
const shaderManifestFormat = 'mcsm.shaders/1';

/// What [writeS2Shaders] wrote.
class ShaderSliceSummary {
  ShaderSliceSummary(this.programs, this.shaders, this.failed, this.refused);
  final int programs, shaders;

  /// What stays translated, a to-do each: `<stage> <effect or material>`.
  final Set<String> refused;

  /// Shader id → why it did not translate.
  final Map<String, String> failed;
}

/// The material CRCs (`mMaterialCrc`, `{"$u64": hex}`) in a material
/// mirror.
void collectMaterialCrcs(Object? json, Set<int> out) {
  switch (json) {
    case final Map m:
      final v = m['mMaterialCrc'];
      if (v is Map && v[r'$u64'] is String) {
        // A 64-bit CRC above 2^63 is a negative Dart int.
        out.add(
          BigInt.parse(v[r'$u64'] as String, radix: 16).toSigned(64).toInt(),
        );
      }
      for (final x in m.values) {
        collectMaterialCrcs(x, out);
      }
    case final List l:
      for (final x in l) {
        collectMaterialCrcs(x, out);
      }
  }
}

String _shortPack(String file) => file
    .replaceFirst('MC2_pc_Shaders', '')
    .replaceFirst('.t3fxpack', '')
    .replaceFirst('_', '');

/// SceneShadowMap's effect id and its MESH_SHADOW_CASCADE dynamic bit
/// (formats/s2/shaders.md).
const _sceneShadowMap = 12, _meshShadowCascade = 1 << 14;

String _hex(int v, [int digits = 16]) =>
    BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(digits, '0');

/// Writes an S2 slice's `shaders/` (formats/port/slice.md "shaders"):
/// `glsl/<pack>_<index>.<stage>` (the translation, input to the bundle
/// build, which removes it) and `programs.json`
/// (every program keyed as the exe keys it, every shader's bindings and
/// interface, and the exe's effect, feature, parameter and member tables).
/// The bundle is built after, from the GLSL (shader_bundle.dart).
ShaderSliceSummary writeS2Shaders({
  required GameVfs vfs,
  required String dir,
  required Set<int> materialCrcs,
  List<S2DrawablePass>? drawable,
  bool exact = false,
  bool nativeMesh = false,
}) {
  final packs = <FxPack>[];
  final names = <String>[];
  for (final n in s2ShaderPacks) {
    final f = vfs.resolve(n);
    if (f == null) continue;
    packs.add(FxPack.open(f.open(), s2ComputeEffects));
    names.add(_shortPack(n));
  }
  // [drawable]: only the material programs the slice's meshes can draw
  // (selectS2DrawablePrograms; a draw that still misses takes its family's
  // nearest program, s2ChooseProgram), for either HBAO preference.
  var selected = selectS2Programs(packs, materialCrcs, s2FrameProgramKeys);
  if (drawable != null) {
    selected = selectS2DrawablePrograms(
      selected,
      drawable,
      hbao: const {true, false},
    );
  }
  final shaders = <String, Map<String, Object?>>{};
  final failed = <String, String>{};
  // The exact form is for comparing with the oracle, shader for shader.
  final native = nativeMesh && !exact ? NativeMesh.load(packs) : null;
  final refused = <String>{};
  // The key light's cascade shadow maps draw with depth clamp on, which the
  // engine lacks: their vertex shaders clamp depth themselves
  // (GlslTranslator.clampDepth).
  final clamped = {
    for (final s in selected)
      if (s.program.key.effect == _sceneShadowMap &&
          s.program.key.dynamicFeatures & _meshShadowCascade != 0)
        for (final pass in s.program.passes)
          if (pass.vertex >= 0) (s.pack, pass.vertex),
  };
  String shader(int pack, int index, [FxProgramKey? program]) {
    final id = '${names[pack]}_$index';
    if (shaders.containsKey(id)) return id;
    final p = packs[pack];
    final blob = p.shaderBlob(index);
    // The shipped blob stays in its pack (the editable source, as installed);
    // the checksum is DXVK's name for it.
    final rec = <String, Object?>{
      'stage': p.shaders[index].stage.name,
      'pack': names[pack],
      'index': index,
      'checksum': [
        for (var i = 4; i < 20; i++)
          blob.dxbc[i].toRadixString(16).padLeft(2, '0'),
      ].join(),
      'vertexInputs': ?(blob.vertexInputs == null
          ? null
          : _hex(blob.vertexInputs!)),
      'bindings': [
        for (final b in blob.bindings)
          {
            'parameter': b.parameter,
            'name': b.parameter < s2Parameters.length
                ? s2Parameters[b.parameter].name
                : null,
            'size': b.size,
            'slot': b.slot,
            'sampler': ?b.samplerSlot,
          },
      ],
    };
    try {
      final clamp = clamped.contains((pack, index));
      final g = translateDxbc(
        blob.dxbc,
        blob.bindings,
        clampDepth: clamp,
        exact: exact,
      );
      if (clamp) rec['depthClamp'] = true;
      final rel = 'glsl/$id.${g.inputType}';
      final features = program == null
          ? const <String>[]
          : s2FeatureNames(program.staticFeatures, program.dynamicFeatures);
      final name = program == null ? '' : s2Effects[program.effect].name ?? '';
      final String? spliced;
      if (program == null || native == null) {
        spliced = null;
      } else if (p.shaders[index].stage == FxStage.vertex) {
        spliced = native.vertex(g.source, program.effect, name, features);
      } else if (program.effect == NativeMesh.meshEffect) {
        spliced = native.fragment(g.source, program.crcHex, features);
      } else {
        spliced = native.effectFragment(g.source, name, features);
      }
      if (spliced != null) {
        rec['native'] = true;
      } else if (native != null && program != null) {
        final what = program.effect == NativeMesh.meshEffect
            ? 'material ${program.crcHex}'
            : name;
        refused.add('${p.shaders[index].stage.name} $what');
      }
      _write(dir, 'shaders/$rel', utf8.encode(spliced ?? g.source));
      rec.addAll({
        'glsl': rel,
        'uniformBytes': g.uniformBytes,
        'blocks': [for (final b in g.blocks) b.toJson()],
        'textures': [for (final t in g.textures) t.toJson()],
        'samplers': [for (final s in g.samplers) s.toJson()],
        if (g.vertexInputs.isNotEmpty)
          'attributes': [for (final a in g.vertexInputs) a.toJson()],
        if (g.storage.isNotEmpty) 'storage': g.storage,
        'engineNeeds': g.engineNeeds.toList()..sort(),
      });
    } on DxbcError catch (e) {
      failed[id] = e.message;
      rec['error'] = e.message;
    }
    shaders[id] = rec;
    return id;
  }

  final programs = [
    for (final s in selected)
      {
        'effect': s.program.key.effect,
        'effectName': s2Effects[s.program.key.effect].name,
        'static': _hex(s.program.key.staticFeatures, 13),
        'dynamic': _hex(s.program.key.dynamicFeatures, 8),
        'features': s2FeatureNames(
          s.program.key.staticFeatures,
          s.program.key.dynamicFeatures,
        ),
        'crc': s.program.key.crcHex,
        'quality': s.program.key.quality,
        'pack': names[s.pack],
        'record': s.index,
        if (s.program.samplers.isNotEmpty) 'samplers': s.program.samplers,
        'passes': [
          for (final pass in s.program.passes)
            {
              'state': pass.state,
              'stateMask': ?pass.stateMask,
              if (pass.vertex >= 0)
                'vertex': shader(s.pack, pass.vertex, s.program.key),
              if (pass.pixel >= 0)
                'pixel': shader(s.pack, pass.pixel, s.program.key),
              if (pass.geometry >= 0) 'geometry': shader(s.pack, pass.geometry),
              if (pass.compute >= 0)
                'compute': shader(s.pack, pass.compute, s.program.key),
            },
        ],
      },
  ];
  // Direct3D draws depth-only passes (shadow maps, pre-Z) without a pixel
  // shader; the engine needs one, so the slice carries an empty one.
  _write(dir, 'shaders/glsl/$s2NullPixelShader.frag', utf8.encode(_nullPixel));
  shaders[s2NullPixelShader] = {
    'stage': 'pixel',
    'glsl': 'glsl/$s2NullPixelShader.frag',
    'uniformBytes': 0,
    'blocks': const [],
    'textures': const [],
    'samplers': const [],
    'engineNeeds': const [],
  };
  final manifest = {
    'format': shaderManifestFormat,
    'packs': [for (final n in names) s2ShaderPacks[_shortIndex(n)]],
    'materialCrcs': [for (final c in materialCrcs.toList()..sort()) _hex(c)],
    'programs': programs,
    'shaders': shaders,
    'tables': {
      'effects': [
        for (final e in s2Effects)
          {
            'id': e.id,
            'name': e.name,
            'file': e.file,
            'defines': e.defines,
            'kind': e.kind,
          },
      ],
      'features': [
        for (final f in s2Features)
          {'bit': f.bit, 'define': f.define, 'short': f.short},
      ],
      'parameters': [
        for (final p in s2Parameters)
          {
            'id': p.id,
            'name': p.name,
            'class': p.parameterClass.name,
            'size': p.size,
          },
      ],
      'members': [
        for (final m in s2Members)
          {
            'name': m.name,
            'buffer': m.buffer,
            'type': m.valueType,
            'count': m.count,
            'offset': m.offset,
          },
      ],
    },
  };
  _write(dir, 'shaders/programs.json', utf8.encode(jsonEncode(manifest)));
  _write(
    dir,
    'shaders/not_native.txt',
    utf8.encode(refused.map((r) => '$r\n').join()),
  );
  return ShaderSliceSummary(programs.length, shaders.length, failed, refused);
}

int _shortIndex(String short) =>
    s2ShaderPacks.indexWhere((p) => _shortPack(p) == short);

void _write(String dir, String rel, List<int> bytes) => File('$dir/$rel')
  ..parent.createSync(recursive: true)
  ..writeAsBytesSync(bytes);
