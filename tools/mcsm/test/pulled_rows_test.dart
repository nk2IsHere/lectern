import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart'
    show instanceRow, objectRow, ttObjectRow;
import 'package:test/test.dart';

// The app's pulled bodies read the rows as the builder packs them
// (scene_rows.dart) and the clusters as prismarine's runner culls them: a
// cluster of 64 triangles, its cascade from bit 28 of its word and a skinned
// instance's output stride from bit 8 of its flags.

const _effects = '../../packages/mcsm_look_scene/shaders/effects';

void main() {
  test("the app's pulled body reads the rows and clusters as the builder "
      'packs them', () {
    final body = File('$_effects/bodies/pulled.glsl').readAsStringSync();
    for (final part in [
      objectRow.glslStruct(),
      objectRow.glslLoader('pulledObjects.d'),
      instanceRow.glslStruct(),
      instanceRow.glslLoader('pulledInstances.d'),
    ]) {
      expect(body, contains(part.trimRight()));
    }
    expect(body, contains('pulledCascade = cluster >> 28;'));
    expect(body, contains('cluster &= ${(1 << 28) - 1}u;'));
    expect(body, contains('cluster * 192u'));
  });

  test("the app's rows of S1's pulled stages are the builder's rows", () {
    final body = File(
      '$_effects/bodies/scene/pulled_rows.glsl',
    ).readAsStringSync();
    for (final part in [
      ttObjectRow.glslStruct(),
      ttObjectRow.glslLoader('pulledObjects.d'),
      instanceRow.glslStruct(),
      instanceRow.glslLoader('pulledInstances.d'),
    ]) {
      expect(body, contains(part.trimRight()));
    }
    final vertex = File(
      '$_effects/bodies/scene/pulled_vertex.glsl',
    ).readAsStringSync();
    expect(vertex, contains('cluster * 192u'));
    expect(vertex, contains('(Instance.flags >> 8u) & 0xffu'));
  });
}
