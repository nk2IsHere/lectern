import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/effect_programs.dart';
import 'package:mcsm_look/src/render/builder/lit_effect.dart';
import 'package:mcsm_look/src/render/builder/look_mirror.dart';
import 'package:test/test.dart';

import '../../tool/effect_table.dart';

CameraState _camera(double x) => CameraState(
  agent: 'cam',
  keys: (_) => null,
  position: [x, 0, 0],
  rotation: const [0, 0, 0, 1],
  fovDegrees: 60,
  near: 0.1,
  far: 1000,
);

void main() {
  test("the pane draw's interface is its stages'", () {
    final vs = File('$effectsDir/depth/mirror.vert').readAsStringSync();
    final fs = File('$effectsDir/depth/mirror.frag').readAsStringSync();
    Set<String?> blocks(String text) => {
      for (final m in RegExp(
        r'#include "bodies/(buffer_\w+)\.glsl"',
      ).allMatches(text))
        RegExp(r'uniform (\w+) \{').firstMatch(
          File('$effectsDir/bodies/${m[1]}.glsl').readAsStringSync(),
        )![1],
    };
    Set<String?> declared(String text) => {
      for (final m in RegExp(r'uniform (\w+) \{').allMatches(text)) m[1],
    };
    expect(declared(paneVertexInterface), blocks(vs));
    expect(blocks(fs), {'BufferCamera'});
    expect(vs, contains(paneVertexInterface.trim().split('\n').last));
    expect(paneEffect.program.vertex, 'depth/mirror.vert');
  });

  test('the number of rays holds at every size of the scene', () {
    expect(pixelsPerRay(1, 1080), 2);
    expect(pixelsPerRay(1, 2160), 4);
    expect(pixelsPerRay(1, 720), 2);
    expect(pixelsPerRay(2, 1080), 1);
    expect(pixelsPerRay(2, 2160), 2);
  });

  test('a copy of another view does not show in this frame', () {
    final m = LookMirror();
    bool next(
      double x,
      int frame, {
      String scene = 'a.scene',
      int width = 1920,
    }) => m.follows(
      _camera(x),
      frame: frame,
      scene: scene,
      width: width,
      height: 1080,
    );
    expect(next(0, 0), isFalse);
    expect(next(0.1, 1), isTrue);
    // A cut, then the frame after it.
    expect(next(50, 2), isFalse);
    expect(next(50, 3), isTrue);
    // A gap, another size and another scene.
    expect(next(50, 5), isFalse);
    expect(next(50, 6, width: 1280), isFalse);
    expect(next(50, 7, width: 1280, scene: 'b.scene'), isFalse);
    expect(next(50, 8, width: 1280, scene: 'b.scene'), isTrue);
  });

  test('a program takes REFLECT only in a look with reflections', () {
    final constants = Float32List.fromList([1, 2, 0, 0, 0, 0]);
    final had = (
      program: EffectProgram('v', 'p', constants),
      vertex: paneEffect.vertex,
      pixel: true,
      pixelRecord: paneEffect.pixelRecord,
      roles: true,
      library: null,
    );
    expect(reflectConstants(had, 0), same(constants));
    expect(reflectConstants(had, 2), [1, 2, 0, 0, 0, 0, 0, 0, 2]);
    final id = RegExp(r'constant_id = (\d+)\) const float REFLECT');
    for (final f in ['mesh_lit', 'mesh_water']) {
      final fs = File('$effectsDir/mesh/$f.frag').readAsStringSync();
      expect(int.parse(id.firstMatch(fs)![1]!), mirrorConstant);
    }
  });
}
