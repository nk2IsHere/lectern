import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_tool/src/slice/shader_bundle.dart';
import 'package:mcsm_tool/src/slice/shader_bundle_split.dart';
import 'package:test/test.dart';

/// A fragment shader as the translator writes its head, with or without
/// Vulkan's float controls.
String _glsl({bool floatControls = false}) =>
    '${glslPrologue(floatControls: floatControls)}'
    '${glslFloatControls(floatControls: floatControls)}'
    'layout(location = 0) in vec4 psi0;\n'
    'layout(location = 0) out vec4 pso0;\n'
    'void main() { pso0 = psi0 * psi0.wzyx + psi0; }\n';

/// Whether a SPIR-V module declares SignedZeroInfNanPreserve for 32-bit
/// floats (OpExecutionMode and its OpCapability).
bool _floatControls(Uint8List code) {
  final w = Uint32List.view(code.buffer);
  var mode = false, capability = false;
  for (var i = 5; i < w.length; i += w[i] >> 16) {
    final op = w[i] & 0xffff;
    if (op == 16 && w[i + 2] == 4461 && w[i + 3] == 32) mode = true;
    if (op == 17 && w[i + 1] == 4466) capability = true;
  }
  return mode && capability;
}

void main() {
  final imp = Platform.environment['MCSM_IMPELLERC'];
  test('a shard whose sources are unchanged comes from the cache, the same '
      'bundles and sources as compiled', () async {
    final dir = Directory.systemTemp.createTempSync('s2_bundle_cache');
    try {
      final cache = '${dir.path}/cache';
      Map<String, List<int>> build(String slice) => {
        for (final f
            in Directory('$slice/shaders')
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => !f.path.endsWith('build.log')))
          f.path.substring(slice.length): f.readAsBytesSync(),
      };
      final out = <Map<String, List<int>>>[];
      final reports = <ShaderBundleReport>[];
      for (final run in ['a', 'b']) {
        final slice = '${dir.path}/$run';
        File('$slice/shaders/programs/X/one.frag')
          ..createSync(recursive: true)
          ..writeAsStringSync(_glsl());
        File(
          '$slice/shaders/programs/X/two.frag',
        ).writeAsStringSync(_glsl().replaceFirst('psi0.wzyx', 'psi0.yxwz'));
        reports.add(
          await buildEffectShaderBundle(
            slice,
            impellerc: imp!,
            cacheDir: cache,
          ),
        );
        out.add(build(slice));
      }
      expect([for (final r in reports) r.bundled], [2, 2]);
      expect([for (final r in reports) r.cached], [0, 2]);
      expect(out[1].keys.toSet(), out[0].keys.toSet());
      for (final k in out[0].keys) {
        expect(out[1][k], out[0][k], reason: k);
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  }, skip: imp == null ? 'needs MCSM_IMPELLERC' : null);
  test(
    'bundle entries carry the S2 options (Metal invariance), float controls '
    'reach the optimized SPIR-V when a shader asks for them, and a typed UAV '
    "buffer's atomics pass Apple's Metal compiler",
    () async {
      final dir = Directory.systemTemp.createTempSync('s2_bundle');
      try {
        final tree = '${dir.path}/shaders/programs/X';
        Directory(tree).createSync(recursive: true);
        File('$tree/a.frag').writeAsStringSync(_glsl());
        File('$tree/b.frag').writeAsStringSync(_glsl(floatControls: true));
        // A typed UAV buffer with atomics beside a constant buffer: mcsm9's
        // impellerc gives the atomics' companion buffer a free Metal index.
        File('$tree/c.comp').writeAsStringSync(
          '#version 460 core\n'
          'layout(local_size_x = 1) in;\n'
          'uniform B { uvec4 data[1]; } cb0;\n'
          'layout(r32ui) uniform uimageBuffer u0;\n'
          'void main() { imageAtomicAdd(u0, 0, cb0.data[0].x); }\n',
        );
        final r = await buildEffectShaderBundle(dir.path, impellerc: imp!);
        expect(r.failed, isEmpty);
        final vk =
            decodeShaderBundle(
                  Uint8List.fromList(
                    gzip.decode(
                      File(
                        '${dir.path}/shaders/bundle/vulkan/X.0.shaderbundle.gz',
                      ).readAsBytesSync(),
                    ),
                  ),
                )
                as List;
        final seen = <String, bool>{};
        for (final shader in (vk[0] as List).cast<List>()) {
          final name = String.fromCharCodes((shader[0] as List).cast<int>());
          final backend = shader[5] as List;
          expect(backend[13], 1); // metal_options: invariance only
          seen[name] = _floatControls(
            Uint8List.fromList((backend[5] as List).cast<int>()),
          );
        }
        expect(seen, {'X/a.frag': false, 'X/b.frag': true, 'X/c.comp': false});
        // The sources moved under their shard, where a renderer finds them.
        expect(File('$tree/0/a.frag').existsSync(), isTrue);
        // Vulkan carries no library; on macOS each Metal entry carries its
        // source and the library compiled from it.
        for (final shader in (vk[0] as List).cast<List>()) {
          expect((shader[5] as List)[backendShaderCompiled], isNull);
        }
        if (Platform.isMacOS) {
          final log = File('${dir.path}/shaders/build.log').readAsStringSync();
          expect(log, isNot(contains('metal X/')));
          final mtl =
              decodeShaderBundle(
                    Uint8List.fromList(
                      gzip.decode(
                        File(
                          '${dir.path}/shaders/bundle/metal/X.0.shaderbundle.gz',
                        ).readAsBytesSync(),
                      ),
                    ),
                  )
                  as List;
          final libs = {
            for (final shader in (mtl[0] as List).cast<List>())
              String.fromCharCodes(
                (shader[0] as List).cast<int>(),
              ): String.fromCharCodes(
                (((shader[2] as List)[backendShaderCompiled] as List)
                        .cast<int>())
                    .take(4),
              ),
          };
          expect(libs, {
            'X/a.frag': 'MTLB',
            'X/b.frag': 'MTLB',
            'X/c.comp': 'MTLB',
          });
          expect(
            Directory('${dir.path}/shaders/bundle/X.0.metal').existsSync(),
            isFalse,
          );
        }
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    skip: imp == null || !File(imp).existsSync()
        ? 'MCSM_IMPELLERC (the patched engine impellerc) is not set'
        : false,
  );
}
