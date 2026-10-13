import 'dart:math' as math;

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('telltaleTransform: the .fscene mirror F·M·F, and an exe-convention '
      'quaternion whose forward is the matrix\'s local +Z', () {
    // A node yawed 30° in the Telltale frame, at (1, 2, 3).
    final yaw = 30 * math.pi / 180;
    final tt = Matrix4.identity()
      ..setTranslation(Vector3(1, 2, 3))
      ..setRotation(Matrix3.rotationY(yaw));
    final mirrored = mirrorTransform(tt); // what the scene node holds
    final back = telltaleTransform(mirrored);
    expect(back.position, Vector3(1, 2, 3));
    final fwd = exeRotate(back.rotation, Vector3(0, 0, 1));
    final want = tt.getRotation() * Vector3(0, 0, 1);
    expect((fwd - want).length, lessThan(1e-6));
  });

  test('rotationOf inverts quaternionOf', () {
    final r = Matrix3.rotationY(0.7) * Matrix3.rotationX(-0.3);
    final back = rotationOf(quaternionOf(r));
    for (var i = 0; i < 9; i++) {
      expect(back.storage[i], closeTo(r.storage[i], 1e-6));
    }
  });

  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  void manifest(Map<String, Object?> keyKeys) => fx.json('manifest.json', {
    'agents': [
      {
        'name': 's.scene',
        'kind': 'scene',
        'skeleton': null,
        'keys': {
          'Ambient Color': [0.0, 0.0, 0.0, 1.0],
        },
      },
      {
        'name': 'key',
        'kind': 'light',
        'skeleton': null,
        'keys': {
          'Light Type': {'mLightType': 1},
          'Light Groups': [
            {r'$sym': 'aaaaaaaaaaaaaaaa'},
          ],
          'Light Max Distance': 100.0,
          'Light Min Distance': 99.0,
          ...keyKeys,
        },
      },
      {
        'name': 'other',
        'kind': 'light',
        'skeleton': null,
        'keys': {
          'Light Type': {'mLightType': 1},
          'Light Groups': [
            {r'$sym': 'bbbbbbbbbbbbbbbb'},
          ],
        },
      },
      {
        'name': 'A',
        'kind': 'mesh',
        'skeleton': null,
        'keys': <String, Object?>{},
      },
    ],
  });

  test('solve lights an object from its group only; a chore-keyed Light '
      'Dimmer reaches the next frame (RF1); slot 0 is remembered', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    var dimmer = 1.0;
    Object? v(String agent, String key) =>
        agent == 'key' && key == 'Light Dimmer'
        ? dimmer
        : slice.agentValue(agent, key);
    final frame = LookFrame(slice, v);
    final o = LookObject('A', 'aaaaaaaaaaaaaaaa', lightmapped: false)
      ..center = Vector3(0, 0, 0);
    frame.lights.firstWhere((l) => l.name == 'key').position = Vector3(1, 0, 0);
    final a = frame.solve(o);
    expect(a.slots.map((s) => s.light.name), ['key']);
    expect(o.previousSlot0?.name, 'key');
    final before = packLighting(a)['light_r']!.w;
    dimmer = 0.75;
    frame.refresh();
    frame.lights.firstWhere((l) => l.name == 'key').position = Vector3(1, 0, 0);
    final after = packLighting(frame.solve(o))['light_r']!.w;
    expect(after, closeTo(before * 0.75, 1e-6));
  });

  test('agent look keys follow the overlay each frame (3e review I1: a chore '
      'keying Render Constant Alpha or fog must reach the material)', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    double? alpha;
    Object? v(String agent, String key) =>
        agent == 'A' && key == 'Render Constant Alpha'
        ? alpha
        : slice.agentValue(agent, key);
    final frame = LookFrame(slice, v);
    expect(frame.agent('A').vertexAlpha, 1);
    alpha = 0.5;
    frame.refresh();
    expect(frame.agent('A').vertexAlpha, 0.5);
  });

  // perf spec R3 A2: with versionOf, refresh keeps the looks of agents whose
  // property sets didn't change.
  test('with versionOf, refresh re-reads only agents whose version moved', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    var reads = 0;
    double? alpha;
    Object? v(String agent, String key) {
      if (agent == 'A' || agent == 'B') reads++;
      return agent == 'A' && key == 'Render Constant Alpha'
          ? alpha
          : slice.agentValue(agent, key);
    }

    final versions = <String, int>{'A': 1, 'B': 1};
    final frame = LookFrame(slice, v, versionOf: (a) => versions[a] ?? 0);
    frame.agent('A');
    frame.agent('B');
    frame.refresh();
    reads = 0;
    frame.agent('A');
    frame.agent('B');
    expect(reads, 0, reason: 'unchanged agents keep their looks');
    versions['A'] = 2;
    alpha = 0.5;
    frame.refresh();
    expect(frame.agent('A').vertexAlpha, 0.5);
    expect(reads, greaterThan(0));
    final r = reads;
    frame.agent('B');
    expect(reads, r, reason: 'B is still cached');
  });

  // perf spec R3 A2: an object's lighting is reused while its inputs hold.
  test('after beginSolve, solve reuses lighting until a light, the object or '
      'the ambient changes', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    final frame = LookFrame(slice, slice.agentValue);
    final key = frame.lights.firstWhere((l) => l.name == 'key')
      ..position = Vector3(1, 0, 0);
    final o = LookObject('A', 'aaaaaaaaaaaaaaaa', lightmapped: false)
      ..center = Vector3(0, 0, 0);
    frame.beginSolve();
    final first = frame.solve(o);
    expect(o.reused, isFalse);
    frame.beginSolve();
    expect(frame.solve(o), same(first));
    expect(o.reused, isTrue);
    // Light Dimmer keyed (Review Focus 4).
    key.dimmer = 0.25;
    frame.beginSolve();
    frame.solve(o);
    expect(o.reused, isFalse);
    frame.beginSolve();
    frame.solve(o);
    expect(o.reused, isTrue);
    o.center = Vector3(0, 0.5, 0);
    frame.beginSolve();
    frame.solve(o);
    expect(o.reused, isFalse);
    // Without beginSolve after a refresh, nothing is reused (callers that
    // don't announce the frame's light state keep the old behaviour).
    frame.refresh();
    frame.solve(o);
    expect(o.reused, isFalse);
  });
}
