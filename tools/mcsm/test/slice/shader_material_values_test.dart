import 'dart:convert';

import 'package:mcsm_tool/src/slice/shader_material_values.dart';
import 'package:test/test.dart';

/// A template whose one program pushes input 0 splat and ends, writing two
/// scalars of Main from scalar 4.
Map<String, Object?> template() => {
  'passes': [
    {'pass': 0, 'blend': 0, 'crc': 'aaaa'},
  ],
  'preShaders': [
    {'value': 1, 'flags': 0, 'at': 0, 'row': 4},
  ],
  'preShaderCode': base64Encode([0x06, 0, 0x01]),
  'inputs': 2,
  'rows': [0, 8],
};

const head = 'uniform BufferMaterialMain { uvec4 data[2]; } cb4;\n';

void main() {
  final values = MaterialValues([template()]);

  test('a row a pre-shader writes reads its value', () {
    final (grown, body) = values.apply(
      'aaaa',
      head,
      'void shaderMain() {\n  x = MATERIAL_MAIN(1).yx;\n}\n',
    );
    expect(body, contains('x = vec2(pre0.y, pre0.x);'));
    expect(body, contains('void shaderMain() {\n  materialValues();'));
    expect(body, contains('pre0 = vec4(uintBitsToFloat(cb4.data[2].x));'));
    // Two rows of parameters, then a row of inputs and the time.
    expect(grown, contains('data[3]'));
  });

  test('lanes it leaves alone stay rows', () {
    final (_, body) = values.apply(
      'aaaa',
      head,
      'void shaderMain() {\n  x = MATERIAL_MAIN(1).xz;\n}\n',
    );
    expect(body, contains('vec2(pre0.x, MATERIAL_MAIN(1).z)'));
  });

  test('a shader reading none of it is untouched', () {
    const body = 'void shaderMain() {\n  x = MATERIAL_MAIN(0).x;\n}\n';
    expect(values.apply('aaaa', head, body), (head, body));
    expect(values.apply('bbbb', head, body), (head, body));
  });
}
