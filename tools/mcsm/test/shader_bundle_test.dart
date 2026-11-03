import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_tool/src/slice/shader_bundle.dart';
import 'package:mcsm_tool/src/slice/shader_bundle_split.dart';
import 'package:test/test.dart';

/// A fragment shader as the translator writes its head, adding NaN-safe
/// arithmetic to show the float controls apply.
String _glsl() =>
    '${glslPrologue()}${glslFloatControls()}'
    'layout(location = 0) in vec4 psi0;\n'
    'layout(location = 0) out vec4 pso0;\n'
    'void main() { pso0 = psi0 * psi0.wzyx + psi0; }\n';

void main() {
  final imp = Platform.environment['MCSM_IMPELLERC'];
  test(
    'bundle entries carry the S2 options: Metal invariance and safe math, '
    'Vulkan float controls, no spirv-opt',
    () async {
      final dir = Directory.systemTemp.createTempSync('s2_bundle');
      try {
        Directory('${dir.path}/shaders/glsl').createSync(recursive: true);
        File('${dir.path}/shaders/glsl/a.frag').writeAsStringSync(_glsl());
        File('${dir.path}/shaders/programs.json').writeAsStringSync(
          jsonEncode({
            'shaders': {
              'mem_1': {'stage': 'pixel', 'glsl': 'glsl/a.frag'},
            },
          }),
        );
        final r = await buildS2ShaderBundle(dir.path, impellerc: imp!);
        expect(r.failed, isEmpty);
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
        final backend = ((vk[0] as List)[0] as List)[5] as List;
        expect(backend[13], 3); // metal_options: invariance | safe math
        final code = Uint8List.fromList((backend[5] as List).cast<int>());
        final w = Uint32List.view(code.buffer);
        var mode = false, capability = false;
        for (var i = 5; i < w.length; i += w[i] >> 16) {
          final op = w[i] & 0xffff;
          // OpExecutionMode <main> SignedZeroInfNanPreserve 32; OpCapability.
          if (op == 16 && w[i + 2] == 4461 && w[i + 3] == 32) mode = true;
          if (op == 17 && w[i + 1] == 4466) capability = true;
        }
        expect(mode && capability, isTrue);
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    skip: imp == null || !File(imp).existsSync()
        ? 'MCSM_IMPELLERC (the patched engine impellerc) is not set'
        : false,
  );
}
