import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test('a slice without programs gives its keys from keys.json, as the '
      "programs' files named them", () {
    final tmp = Directory.systemTemp.createTempSync('shader_keys').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    const files = [
      'Mesh/12/6254f51fdbda0d47.q0.s0000000000108.d00000038.p0.vert',
      'Mesh/12/6254f51fdbda0d47.q0.s0000000000108.d00000038.p0.frag',
      'Mesh/bodies/abc.glsl',
      'SceneShadowMap/0/bacd97ed15ee32ce.q0.s0000000000000.d00004000.p0.vert',
    ];
    final keys = shaderKeys(files);
    File('$tmp/shaders/keys.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(keys);
    File('$tmp/shaders/buffers.glsl').writeAsStringSync('');
    final index = ShaderIndex.load(tmp)!;
    expect(index.programs.keys, hasLength(2));
    final mesh = index.programs.values.firstWhere((p) => p.key.effect == 0);
    expect(mesh.key.crc, '6254f51fdbda0d47');
    expect(mesh.key.staticBits, 0x108);
    expect(mesh.key.dynamicBits, 0x38);
    expect(mesh.passes, isEmpty);
    expect(index.shaders, isEmpty);
    // The main pass orders its draws by the program's name as the slice
    // filed it.
    expect(programPixelName(mesh.key), files[1].replaceFirst('/12/', '/'));
  });
}
