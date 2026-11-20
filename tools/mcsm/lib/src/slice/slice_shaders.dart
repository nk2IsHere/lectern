import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show
        SliceMaterials,
        depthReduce16Shader,
        depthReduce4Shader,
        dofBlurHShader,
        dofBlurVShader,
        dofNear4Shader,
        dofNear16Shader,
        dofReachShader,
        effectFolder,
        programSamplers,
        upscaleColumnsShader,
        upscaleRowsShader;
import 'package:telltale/telltale.dart';

import 'shader_frame_s2.g.dart';
import 'shader_native.dart';
import 'slice_programs.dart';

/// The shader packs in the order their programs are looked up: the shared
/// `_mem` pack first (formats/s2/shaders.md "The packs").
const shaderPacks = [
  'MC2_pc_Shaders_mem.t3fxpack',
  'MC2_pc_Shaders02.t3fxpack',
  'MC2_pc_Shaders03.t3fxpack',
  'MC2_pc_Shaders04.t3fxpack',
  'MC2_pc_Shaders05.t3fxpack',
];

/// The id of the empty pixel shader a slice carries for depth-only draws.
const nullPixelShaderPath = 'mcsm/null.frag';

/// The id of the pixel shader a slice carries for the depth-only draws of a
/// depth-clamped vertex stage (GlslTranslator.clampDepth).
const depthClampPixelShaderPath = 'mcsm/depth_clamp.frag';

const _nullPixel = '''#version 460 core
// Stands in for Direct3D's absent pixel shader in depth-only draws.
void main() {}
''';

/// The ids of the shaders a slice carries for the renderer's stencil copies:
/// a depth target's stencil copied into a uint texture, which Direct3D reads
/// through a stencil view the engine can't make (the depth reduction reads
/// the G-buffer's).
const stencilCopyVertexShaderPath = 'mcsm/stencil_copy.vert',
    stencilCopyPixelShaderPath = 'mcsm/stencil_copy.frag';

/// The stencil copies' vertex stage: a triangle over the whole target, its
/// clip-space corners given as positions (the engine's shader bundles need a
/// vertex stage with an input).
const stencilCopyVertexSource = '''#version 460 core
layout(location = 0) in vec2 vsi0_POSITION0;
void main() { gl_Position = vec4(vsi0_POSITION0, 0.0, 1.0); }
''';

/// The stencil copies' pixel stage: each copy draw tests the stencil for
/// one value and writes it where the stencil holds it, in .y as Direct3D's
/// stencil view of D32S8 has it.
const stencilCopyPixelSource = '''#version 460 core
uniform StencilCopy {
  uvec4 data[1];
} cb0;
layout(location = 0) out uvec4 o0;
void main() { o0 = uvec4(0u, cb0.data[0].x, 0u, 0u); }
''';

/// The id of our renderer's batched skinning (every skinned mesh of a
/// frame in one dispatch, effects/compute/skin_batch.comp).
const skinBatchShader = 'mcsm/skin_batch.comp';

/// An effect file of our own with its `// Buffer…` lines as the frame
/// buffers' blocks (effects/buffers.glsl), which the renderer fills.
String _ownEffect(String path) {
  final buffers = EffectBuffers.parse(_effectFile('buffers.glsl'));
  return _effectFile(path).replaceAllMapped(
    RegExp(r'^// (Buffer\w+)$', multiLine: true),
    (m) => buffers.declarations[m[1]] ?? m[0]!,
  );
}

/// Our own depth of field blur along one axis: the game's effect file as
/// the body of dof_blur_own.frag, with its textures (each with the sampler
/// register the game's program gives it) and the reach map's lane.
String _ownDofBlur(String body, List<String> textures, String lane) {
  final declared = [
    for (final (i, t) in textures.indexed) ...[
      'uniform texture2D $t; // t$i',
      'uniform sampler s$i;',
      '#define ${t}_S s$i',
    ],
  ];
  return _ownEffect('post/dof_blur_own.frag')
      .replaceFirst('// TEXTURES', declared.join('\n'))
      .replaceFirst('DOF_REACH_LANE', lane)
      .replaceFirst('// COMMON', _effectFile('common.glsl'))
      .replaceFirst('// BODY', _effectFile(body));
}

/// The programs a slice carries of our own, by shader id (`mcsm/<file>`):
/// the empty pixel stage Direct3D's depth-only passes lack, the cascades'
/// depth clamp, the stencil copies, the batched skinning, the depth of
/// field's reach map and blurs (effects/post/dof_near.frag, dof_reach.frag,
/// dof_blur_own.frag), the depth reduction's first steps
/// (depth_reduce.frag) and the render scale's scaling passes (upscale.frag);
/// their ids are the renderer's.
Map<String, String> ownPrograms() => {
  nullPixelShaderPath: _nullPixel,
  depthClampPixelShaderPath: depthClampPixelShader,
  stencilCopyVertexShaderPath: stencilCopyVertexSource,
  stencilCopyPixelShaderPath: stencilCopyPixelSource,
  skinBatchShader: _effectFile('compute/skin_batch.comp'),
  dofNear4Shader: _effectFile('post/dof_near.frag'),
  dofNear16Shader: _effectFile('post/dof_near.frag').replaceFirst(
    'precision highp float;',
    '#define DOF_NEAR_OF_NEAR\nprecision highp float;',
  ),
  dofReachShader: _ownEffect('post/dof_reach.frag'),
  depthReduce4Shader: _ownEffect('post/depth_reduce.frag'),
  depthReduce16Shader: _ownEffect('post/depth_reduce.frag').replaceFirst(
    'precision highp float;',
    '#define DEPTH_REDUCE_NEXT\nprecision highp float;',
  ),
  upscaleRowsShader: _ownEffect('post/upscale.frag'),
  upscaleColumnsShader: _ownEffect('post/upscale.frag').replaceFirst(
    'precision highp float;',
    '#define UPSCALE_COLUMNS\nprecision highp float;',
  ),
  dofBlurHShader: _ownDofBlur('post/dof_blur.glsl', const [
    'Sampler_NewDepthOfFieldHalf',
  ], 'r'),
  dofBlurVShader: _ownDofBlur('post/dof_blur_v.glsl', const [
    'Sampler_NewDofNearH',
    'Sampler_NewDofFarH1x',
  ], 'g'),
};

/// What [writeEffectShaders] wrote.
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

/// The hand-written effects' checked variants: the (effect, static
/// features) the oracle's intro frame drew with, against which they were
/// written; an effect the intro never drew was checked on its own A/B and
/// counts as checked.
final _introEffects = {for (final (e, _) in s2FrameProgramKeys) e};
bool effectChecked(int effect, int staticFeatures) =>
    !_introEffects.contains(effect) ||
    s2FrameProgramKeys.contains((effect, staticFeatures));

/// The install's shader packs, in [shaderPacks]' order.
List<FxPack> openShaderPacks(GameVfs vfs) => [
  for (final n in shaderPacks)
    if (vfs.resolve(n) case final f?) _open(f),
];

FxPack _open(FileCopy f) => FxPack.open(f.open(), s2ComputeEffects);

String _shortPack(String file) => file
    .replaceFirst('MC2_pc_Shaders', '')
    .replaceFirst('.t3fxpack', '')
    .replaceFirst('_', '');

/// SceneShadowMap's effect id and its MESH_SHADOW_CASCADE dynamic bit
/// (formats/s2/shaders.md).
const _sceneShadowMap = 12, _meshShadowCascade = 1 << 14;

String _hex(int v, [int digits = 16]) =>
    BigInt.from(v).toUnsigned(64).toRadixString(16).padLeft(digits, '0');

/// Writes an S2 slice's `shaders/` (formats/port/slice.md "shaders"): each
/// program's stages under `programs/<effect>/`, named by its key, native where
/// the effects and generated code reach and translated elsewhere, and the
/// frame buffers' `buffers.glsl`. The bundle is built after, from those files
/// (shader_bundle.dart), which a renderer then finds by name: no index.
ShaderSliceSummary writeEffectShaders({
  required GameVfs vfs,
  required String dir,
  required Set<int> materialCrcs,
  List<DrawablePass>? drawable,
  bool exact = false,
  bool nativeMesh = false,
}) {
  final packs = <FxPack>[];
  final names = <String>[];
  for (final n in shaderPacks) {
    final f = vfs.resolve(n);
    if (f == null) continue;
    packs.add(_open(f));
    names.add(_shortPack(n));
  }
  // [drawable]: only the material programs the slice's meshes can draw
  // (selectDrawablePrograms; a draw that still misses takes its family's
  // nearest program, chooseProgram), for either HBAO preference.
  var selected = selectEffectPrograms(packs, materialCrcs);
  if (drawable != null) {
    selected = selectDrawablePrograms(
      selected,
      drawable,
      hbao: const {true, false},
    );
  }
  final shaders = <String, Map<String, Object?>>{};
  final failed = <String, String>{};
  // The exact form is for comparing with the oracle, shader for shader.
  final materials = SliceMaterials(dir);
  final native = nativeMesh && !exact
      ? NativeMesh.load(
          packs,
          slots: [
            for (final f in materials.files())
              for (final m in materials.of(f))
                for (final slot in (m['slots'] as Map).values)
                  (slot as Map).cast<String, Object?>(),
          ],
        )
      : null;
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
  String shader(int pack, int index, [FxProgramKey? program, int pass = 0]) {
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
        spliced = native.vertex(
          g.source,
          program.effect,
          name,
          program.crcHex,
          features,
        );
      } else if (program.effect == NativeMesh.meshEffect) {
        spliced = native.fragment(g.source, program.crcHex, features);
      } else {
        spliced = native.effectFragment(
          g.source,
          name,
          program.crcHex,
          features,
          checked: effectChecked(program.effect, program.staticFeatures),
          pass: pass,
          folder: effectFolder(program.effect),
        );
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
      // The record is only where the source is: the renderer reads the rest
      // from the source the bundle step keeps.
      rec['glsl'] = rel;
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
          for (final (i, pass) in s.program.passes.indexed)
            {
              'state': pass.state,
              'stateMask': ?pass.stateMask,
              if (pass.vertex >= 0)
                'vertex': shader(s.pack, pass.vertex, s.program.key, i),
              if (pass.pixel >= 0)
                'pixel': shader(s.pack, pass.pixel, s.program.key, i),
              if (pass.geometry >= 0) 'geometry': shader(s.pack, pass.geometry),
              if (pass.compute >= 0)
                'compute': shader(s.pack, pass.compute, s.program.key, i),
            },
        ],
      },
  ];
  // Each program's stages as files named by its key, which is how a renderer
  // finds them: `programs/<effect>/<crc>.q<quality>.s<static>.d<dynamic>.p<pass>.<stage>`.
  // Each program's stages as text, to write and to compare.
  Map<String, String>? stagesOf(Map<String, Object?> p) {
    final out = <String, String>{};
    final passes = (p['passes'] as List).cast<Map<String, Object?>>();
    for (var i = 0; i < passes.length; i++) {
      for (final stage in const ['vertex', 'pixel', 'geometry', 'compute']) {
        final id = passes[i][stage] as String?;
        if (id == null) continue;
        final rel = shaders[id]?['glsl'] as String?;
        if (rel == null) return null;
        out['p$i.${rel.split('.').last}'] = File(
          '$dir/shaders/$rel',
        ).readAsStringSync();
      }
    }
    return out;
  }

  int bits(int v) => v == 0 ? 0 : (v & 1) + bits(v >> 1);
  final kept = <String, List<(int, int, Map<String, String>)>>{};
  final ordered = [...programs]
    ..sort((a, b) {
      int count(Map p) =>
          bits(int.parse(p['static'] as String, radix: 16)) +
          bits(int.parse(p['dynamic'] as String, radix: 16));
      return count(a).compareTo(count(b));
    });
  for (final p in ordered) {
    final effect = effectFolder(p['effect'] as int);
    final key = '${p['crc']}.q${p['quality']}.s${p['static']}.d${p['dynamic']}';
    // A post program's sampler set is code now; one that differs is refused.
    // Mesh's follow the material and go unread (programSamplers).
    final features = (p['features'] as List).cast<String>();
    final samplers = programSamplers(
      p['effectName'] as String? ?? '',
      features,
    );
    if (p['effect'] != NativeMesh.meshEffect &&
        jsonEncode(samplers) != jsonEncode(p['samplers'] ?? const [])) {
      refused.add('sampler set of $effect ${features.join(' ')}');
    }
    final stages = stagesOf(p);
    if (stages == null) continue;
    // A material program the renderer's fallback (chooseProgram: the
    // family member with the most of the asked bits and no others) would
    // replace with the same code is left out; engine programs are looked
    // up exactly, so all stay.
    final s = int.parse(p['static'] as String, radix: 16);
    final d = int.parse(p['dynamic'] as String, radix: 16);
    final family = kept['$effect/${p['crc']}/${p['quality']}'] ??= [];
    if (p['crc'] != '0000000000000000') {
      var best = -1;
      final top = <Map<String, String>>[];
      for (final (ks, kd, text) in family) {
        if (ks & ~s != 0 || kd & ~d != 0) continue;
        final score = bits(ks & s) * 64 + bits(kd & d);
        if (score > best) {
          best = score;
          top.clear();
        }
        if (score == best) top.add(text);
      }
      final same =
          top.isNotEmpty &&
          top.every((t) => jsonEncode(t) == jsonEncode(stages));
      if (same) continue;
    }
    family.add((s, d, stages));
    for (final MapEntry(key: name, value: text) in stages.entries) {
      _write(
        dir,
        'shaders/programs/$effect/$key.$name',
        utf8.encode(bodyOnce(dir, effect, text)),
      );
    }
  }
  for (final MapEntry(:key, :value) in ownPrograms().entries) {
    _write(dir, 'shaders/programs/$key', utf8.encode(value));
  }
  final glsl = Directory('$dir/shaders/glsl');
  if (glsl.existsSync()) glsl.deleteSync(recursive: true);
  // The frame buffers' layout, which the renderer fills by member name.
  _write(
    dir,
    'shaders/buffers.glsl',
    utf8.encode(
      File.fromUri(
        Isolate.resolvePackageUriSync(
          Uri.parse('package:mcsm_convert/effects/buffers.glsl'),
        )!,
      ).readAsStringSync(),
    ),
  );
  _write(
    dir,
    'shaders/not_native.txt',
    utf8.encode(refused.map((r) => '$r\n').join()),
  );
  return ShaderSliceSummary(programs.length, shaders.length, failed, refused);
}

/// [text] with its native body (between [bodyBegin] and [bodyEnd]) kept once
/// as `programs/<effect>/bodies/<hash>.glsl` and included from there, by its
/// path from the program tree's root (the bundle's include directory).
String bodyOnce(String dir, String effect, String text) {
  final a = text.indexOf(bodyBegin), b = text.indexOf(bodyEnd);
  if (a < 0 || b < a) return text;
  final body = text.substring(a + bodyBegin.length, b);
  final name = sha1.convert(utf8.encode(body)).toString().substring(0, 16);
  final rel = '$effect/bodies/$name.glsl';
  final f = File('$dir/shaders/programs/$rel');
  if (!f.existsSync()) _write(dir, 'shaders/programs/$rel', utf8.encode(body));
  return '${text.substring(0, a)}#include "$rel"\n'
      '${text.substring(b + bodyEnd.length)}';
}

/// An effects file of mcsm_convert's, as text.
String _effectFile(String path) => File.fromUri(
  Isolate.resolvePackageUriSync(
    Uri.parse('package:mcsm_convert/effects/$path'),
  )!,
).readAsStringSync();

void _write(String dir, String rel, List<int> bytes) => File('$dir/$rel')
  ..parent.createSync(recursive: true)
  ..writeAsBytesSync(bytes);
