import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_tool/src/slice/metal_check.dart';
import 'package:test/test.dart';

void main() {
  test('only blocks with a buffer binding count', () {
    const msl = '''
struct BufferCamera { uint4 data[2]; };
struct BufferMaterialMain { uint4 data[2]; };
fragment main0_out main0(main0_in in [[stage_in]],
    constant BufferScene& cb1 [[buffer(1)]],
    constant BufferCamera& cb0 [[buffer(0)]],
    device RawU0& u0 [[buffer(2)]],
    texture2d<float> t0 [[texture(0)]])
''';
    expect(metalBoundBlocks(Uint8List.fromList(utf8.encode(msl))), [
      'BufferCamera',
      'BufferScene',
    ]);
  });
}
