import 'dart:convert';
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
  test(
    'bundle entries carry the S2 options (Metal invariance), float controls '
    'reach the optimized SPIR-V when a shader asks for them, and MSL that '
    'Metal refuses is recorded',
    () async {
      final dir = Directory.systemTemp.createTempSync('s2_bundle');
      try {
        Directory('${dir.path}/shaders/glsl').createSync(recursive: true);
        File('${dir.path}/shaders/glsl/a.frag').writeAsStringSync(_glsl());
        File(
          '${dir.path}/shaders/glsl/b.frag',
        ).writeAsStringSync(_glsl(floatControls: true));
        // A typed UAV buffer with atomics beside a constant buffer: impellerc's
        // MSL puts the atomics' buffer at index 0 too, which Metal refuses.
        File('${dir.path}/shaders/glsl/c.comp').writeAsStringSync(
          '#version 460 core\n'
          'layout(local_size_x = 1) in;\n'
          'uniform B { uvec4 data[1]; } cb0;\n'
          'layout(r32ui) uniform uimageBuffer u0;\n'
          'void main() { imageAtomicAdd(u0, 0, cb0.data[0].x); }\n',
        );
        File('${dir.path}/shaders/programs.json').writeAsStringSync(
          jsonEncode({
            'shaders': {
              'mem_1': {'stage': 'pixel', 'glsl': 'glsl/a.frag'},
              'mem_2': {'stage': 'pixel', 'glsl': 'glsl/b.frag'},
              'mem_3': {'stage': 'compute', 'glsl': 'glsl/c.comp'},
            },
          }),
        );
        final r = await buildS2ShaderBundle(dir.path, impellerc: imp!);
        expect(r.failed, isEmpty);
        final build =
            jsonDecode(
                  File('${dir.path}/shaders/build.json').readAsStringSync(),
                )
                as Map;
        final entryOf = {
          for (final MapEntry(:key, :value)
              in (build['shaders'] as Map).entries)
            (value as Map)['entry']: key,
        };
        final vk =
            decodeShaderBundle(
                  Uint8List.fromList(
                    gzip.decode(
                      File(
                        '${dir.path}/shaders/bundle/vulkan/0.shaderbundle.gz',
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
          seen[entryOf[name] as String] = _floatControls(
            Uint8List.fromList((backend[5] as List).cast<int>()),
          );
        }
        expect(seen, {'mem_1': false, 'mem_2': true, 'mem_3': false});
        if (Platform.isMacOS) {
          final status = (build['shaders'] as Map).cast<String, Map>();
          expect(status['mem_1']!['metalError'], isNull);
          expect(
            status['mem_3']!['metalError'],
            contains('cannot reserve \'buffer\' resource location'),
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
