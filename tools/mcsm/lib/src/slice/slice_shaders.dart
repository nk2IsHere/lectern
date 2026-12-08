import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show
        SliceMaterials,
        effectFolder,
        programSamplers,
        shaderKeys,
        shaderKeysFile;
import 'package:mcsm_paths/mcsm_paths.dart' show readText;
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
/// the effects and generated code reach and translated elsewhere, their keys
/// in `keys.json` and the frame buffers' `buffers.glsl`. The materials stage
/// reads the programs' bodies, and the slice keeps the keys alone.
ShaderSliceSummary writeEffectShaders({
  required GameVfs vfs,
  required String dir,
  required Set<int> materialCrcs,
  List<DrawablePass>? drawable,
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
  final materials = SliceMaterials(dir, keepHeads: true);
  final native = NativeMesh.load(
    packs,
    slots: [
      for (final f in materials.files())
        for (final m in materials.of(f))
          for (final slot in (m['slots'] as Map).values)
            (slot as Map).cast<String, Object?>(),
    ],
  );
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
      // The player's form is the fast one (formats/s2/shaders.md "Backend
      // settings"); the exact one is the translator's, for the oracle.
      final g = translateDxbc(
        blob.dxbc,
        blob.bindings,
        clampDepth: clamp,
        exact: false,
      );
      if (clamp) rec['depthClamp'] = true;
      final rel = 'glsl/$id.${g.inputType}';
      final features = program == null
          ? const <String>[]
          : s2FeatureNames(program.staticFeatures, program.dynamicFeatures);
      final name = program == null ? '' : s2Effects[program.effect].name ?? '';
      final String? spliced;
      if (program == null) {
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
      } else if (program != null) {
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
  final written = <String>[];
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
      written.add('$effect/$key.$name');
      _write(
        dir,
        'shaders/programs/$effect/$key.$name',
        utf8.encode(bodyOnce(dir, effect, text)),
      );
    }
  }
  // The keys of the programs, which the slice keeps once the materials stage
  // has read the programs' bodies.
  _write(dir, 'shaders/$shaderKeysFile', utf8.encode(shaderKeys(written)));
  final glsl = Directory('$dir/shaders/glsl');
  if (glsl.existsSync()) glsl.deleteSync(recursive: true);
  // The frame buffers' layout, which the renderer fills by member name.
  _write(
    dir,
    'shaders/buffers.glsl',
    utf8.encode(readText(effectsFile('buffers.glsl'))),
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

void _write(String dir, String rel, List<int> bytes) => File('$dir/$rel')
  ..parent.createSync(recursive: true)
  ..writeAsBytesSync(bytes);
