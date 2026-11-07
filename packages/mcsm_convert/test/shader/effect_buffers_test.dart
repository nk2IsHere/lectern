import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:test/test.dart';

const block = '''
uniform BufferCamera {
  vec4 sMatrix[2];
  vec3 sPosition;
  float sNear;
  vec2 sSize;
  float sFar;
  float pad0;
  uint sCount;
  uint sFlags;
} Camera;
''';

void main() {
  final buffers = EffectBuffers.parse(block);

  test('a block keeps its declaration by name', () {
    expect(buffers.declarations['BufferCamera'], contains('} Camera;'));
  });

  test('a row inside one member reads as that member', () {
    expect(buffers.named('CAMERA(2).xyz'), 'Camera.sPosition');
    expect(buffers.named('CAMERA(2).zx'), 'Camera.sPosition.zx');
    expect(buffers.named('CAMERA(1)'), 'Camera.sMatrix[1]');
    expect(buffers.named('CAMERA(0).w'), 'Camera.sMatrix[0].w');
  });

  test('a scalar that packs into a row keeps its std140 place', () {
    expect(buffers.named('CAMERA(2).w'), 'Camera.sNear');
    expect(buffers.named('CAMERA(3).z'), 'Camera.sFar');
  });

  test('lanes from several members build a vector', () {
    expect(
      buffers.named('CAMERA(2).zw'),
      'vec2(Camera.sPosition.z, Camera.sNear)',
    );
  });

  test('integer members read as float bits, as the rows did', () {
    expect(buffers.named('CAMERA(4).x'), 'uintBitsToFloat(Camera.sCount)');
  });

  test('a row no member covers is an error', () {
    expect(() => buffers.named('CAMERA(3).w'), returnsNormally);
    expect(() => buffers.named('CAMERA(9).x'), throwsArgumentError);
  });

  test('the shipped file holds the members the renderer writes', () {
    final file = File('lib/effects/buffers.glsl');
    final real = EffectBuffers.parse(file.readAsStringSync());
    expect(real.named('CAMERA(5).z'), 'Camera.sCameraNear');
    expect(real.named('CAMERA(5).w'), 'Camera.sCameraFar');
    expect(real.named('LIGHT_ENV(24)'), contains('sLightEnvValidLightMask'));
  });
}
