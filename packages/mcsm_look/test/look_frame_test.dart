import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/frame/look_reads.dart';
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

  test('a light the game creates at run time joins the frame (ReticleSelection '
      '.lua\'s light_ui_dots: a Local Ambient Light of the dots\' group) and '
      'leaves it when destroyed', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    // The runtime agent's keys come from the game's property sets, not the
    // manifest: a Local Ambient Light in group cccc….
    Object? v(String agent, String key) => agent == 'light_ui_dots'
        ? switch (key) {
            'Light Type' => {'mLightType': 2},
            'Light Groups' => [
              {r'$sym': 'cccccccccccccccc'},
            ],
            _ => null,
          }
        : slice.agentValue(agent, key);
    final frame = LookFrame(slice, v);
    final dot = LookObject('A', 'cccccccccccccccc', lightmapped: false)
      ..center = Vector3(40, 3, -7);
    frame.beginSolve();
    // Without the light the dot's group is unlit: the DC term is the scene's
    // ambient alone (black).
    expect(frame.solve(dot).sh.first, Vector3.zero());
    frame.addLight('light_ui_dots');
    frame.addLight('light_ui_dots'); // once only
    expect(frame.lights.where((l) => l.name == 'light_ui_dots').length, 1);
    expect(frame.lights.last.name, 'light_ui_dots');
    frame.refresh();
    frame.beginSolve();
    // A local ambient light adds its colour to the DC term at any distance.
    expect(frame.solve(dot).sh.first, Vector3(1, 1, 1));
    frame.removeLight('light_ui_dots');
    frame.refresh();
    frame.beginSolve();
    expect(frame.solve(dot).sh.first, Vector3.zero());
    expect(frame.lights.map((l) => l.name), ['key', 'other']);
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

  test('with key reads, refresh keeps a look while the keys it read read '
      'the same', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    final marks = KeyMarks();
    double? alpha;
    Object? other;
    Object? raw(String agent, String key) => switch ((agent, key)) {
      ('A', 'Render Constant Alpha') => alpha,
      ('A', 'Chore Only Key') => other,
      _ => slice.agentValue(agent, key),
    };
    void write(String key) => marks.mark(PropKeys.crcOf(PropKeys.named(key)));
    final reads = LookKeyReads(raw, () => marks, slice);
    final versions = <String, int>{'A': 1};
    final frame = LookFrame(
      slice,
      reads.values,
      reads: reads,
      versionOf: (a) => versions[a] ?? 0,
    );
    final first = frame.agent('A');
    frame.refresh();
    // A chore keys a value that the look does not read.
    versions['A'] = 2;
    other = 3;
    write('Chore Only Key');
    frame.refresh();
    expect(frame.agent('A'), same(first));
    // A key that the look read is written with the value it had.
    versions['A'] = 3;
    write('Render Constant Alpha');
    frame.refresh();
    expect(frame.agent('A'), same(first));
    // A key that the look read changes.
    versions['A'] = 4;
    alpha = 0.5;
    write('Render Constant Alpha');
    frame.refresh();
    final again = frame.agent('A');
    expect(again, isNot(same(first)));
    expect(again.vertexAlpha, 0.5);
  });

  test('with key reads, a look whose texture keys alone moved stays and '
      'reads those keys again', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    final marks = KeyMarks();
    double? moveU, alpha, constant;
    Object? raw(String agent, String key) => switch ((agent, key)) {
      ('A', 'tex - Move U') => moveU,
      ('A', 'tex - Alpha') => alpha,
      ('A', 'Render Constant Alpha') => constant,
      _ => slice.agentValue(agent, key),
    };
    void write(String key) => marks.mark(PropKeys.crcOf(PropKeys.named(key)));
    final reads = LookKeyReads(raw, () => marks, slice);
    final versions = <String, int>{'A': 1};
    final frame = LookFrame(
      slice,
      reads.values,
      reads: reads,
      versionOf: (a) => versions[a] ?? 0,
    );
    final first = frame.agent('A');
    expect(first.textureTransform('tex').z, 0);
    expect(first.textureInstance('tex').alpha, 1);
    frame.refresh();
    final epoch = first.textureEpoch;
    // A UV key moves: the look stays with that texture's transform again.
    versions['A'] = 2;
    moveU = 0.25;
    write('tex - Move U');
    frame.refresh();
    expect(frame.agent('A'), same(first));
    expect(first.textureTransform('tex').z, 0.25);
    expect(first.textureEpoch, greaterThan(epoch));
    // An instance key moves the same way.
    versions['A'] = 3;
    alpha = 0.5;
    write('tex - Alpha');
    frame.refresh();
    expect(frame.agent('A'), same(first));
    expect(first.textureInstance('tex').alpha, 0.5);
    // The moved keys read as they now are: written again unchanged, the look
    // and its epoch stay.
    final held = first.textureEpoch;
    versions['A'] = 4;
    write('tex - Move U');
    frame.refresh();
    expect(frame.agent('A'), same(first));
    expect(first.textureEpoch, held);
    // Another key that the look read reads the whole look again.
    versions['A'] = 5;
    constant = 0.5;
    write('Render Constant Alpha');
    frame.refresh();
    expect(frame.agent('A'), isNot(same(first)));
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
    frame.solve(o);
    expect(o.reused, isFalse);
    // Slot 0 went from none to `key`: the hysteresis input changed, so the
    // next frame recomputes once (review C1), then reuse holds.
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

  test('solveHolds answers as the solve reuses its lighting: a light of the '
      'group or the object that moved, not a light of another group', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    final frame = LookFrame(slice, slice.agentValue);
    final key = frame.lights.firstWhere((l) => l.name == 'key')
      ..position = Vector3(1, 0, 0);
    final other = frame.lights.firstWhere((l) => l.name == 'other');
    final look = frame.agent('A');
    final o = LookObject('A', 'aaaaaaaaaaaaaaaa', lightmapped: false)
      ..center = Vector3(0, 0, 0);
    // The first solve, then the frame that settles slot 0.
    for (var i = 0; i < 2; i++) {
      frame.beginSolve();
      frame.solve(o);
    }
    frame.beginSolve();
    expect(frame.solveHolds(o, look), isTrue);
    final held = frame.solve(o);
    expect(o.reused, isTrue);
    // A light of another group moved.
    other.position = Vector3(5, 5, 5);
    frame.beginSolve();
    expect(frame.solveHolds(o, look), isTrue);
    expect(frame.solve(o), same(held));
    // A light of the group changed.
    key.dimmer = 0.5;
    frame.beginSolve();
    expect(frame.solveHolds(o, look), isFalse);
    frame.solve(o);
    frame.beginSolve();
    expect(frame.solveHolds(o, look), isTrue);
    frame.solve(o);
    // The object moved.
    o.center = Vector3(0, 0.5, 0);
    frame.beginSolve();
    expect(frame.solveHolds(o, look), isFalse);
  });

  // Review C1/I1: reuse must equal a fresh solve every frame — slot-0
  // hysteresis (×10 for last frame's slot 0) and light groups included.
  test('cached lighting equals a fresh solve each frame while the object '
      'moves among lights and then stands still; a light changing groups '
      'is seen', () {
    fx.json('manifest.json', {
      'agents': [
        {
          'name': 's.scene',
          'kind': 'scene',
          'skeleton': null,
          'keys': {
            'Ambient Color': [0.0, 0.0, 0.0, 1.0],
          },
        },
        for (var i = 0; i < 6; i++)
          {
            'name': 'p$i',
            'kind': 'light',
            'skeleton': null,
            'keys': {
              'Light Type': {'mLightType': 1},
              'Light Groups': [
                {r'$sym': 'aaaaaaaaaaaaaaaa'},
              ],
              'Light Max Distance': 30.0,
              'Light Min Distance': 0.0,
              'Light Intensity': 0.6 + 0.15 * i,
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
    final slice = SliceIndex(fx.path);
    // The agent's keys never change (a constant version), as in the player;
    // the lights' versions move every frame (Lua swaps a group below), so
    // they are re-read as the fresh frame re-reads them.
    var lightVersion = 0;
    final cached = LookFrame(
      slice,
      slice.agentValue,
      versionOf: (name) => name.startsWith('p') ? lightVersion : 1,
    );
    final fresh = LookFrame(slice, slice.agentValue);
    void place(LookFrame f) {
      for (var i = 0; i < 6; i++) {
        f.lights[i].position = Vector3(i * 2.0 - 5, 1, (i % 2) * 3.0);
      }
    }

    final oc = LookObject('A', 'aaaaaaaaaaaaaaaa', lightmapped: false);
    final of = LookObject('A', 'aaaaaaaaaaaaaaaa', lightmapped: false);
    final path = [
      for (var k = 0; k < 6; k++) ...[
        Vector3(k * 1.7 - 4, 0, 0.5 * k),
        for (var r = 0; r < 3; r++) Vector3(k * 1.7 - 4, 0, 0.5 * k),
      ],
    ];
    for (final (n, at) in path.indexed) {
      lightVersion = n;
      for (final (f, o) in [(cached, oc), (fresh, of)]) {
        f.refresh();
        place(f);
        o.center = at.clone();
        if (n == 14) {
          // Lua swaps a light's group for another (same count).
          f.lights[2].groups = {'bbbbbbbbbbbbbbbb'};
        }
      }
      cached.beginSolve();
      final a = packLighting(cached.solve(oc));
      final b = packLighting(fresh.solve(of));
      expect(a, b, reason: 'frame $n at $at');
    }
  });

  // A light whose properties didn't move keeps what it read; one whose
  // version moved is read again (Light Dimmer keyed by a chore).
  test('refresh re-reads a light only when its property version moved', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    var reads = 0;
    var version = 1;
    Object? value(String agent, String key) {
      if (agent == 'key') reads++;
      return slice.agentValue(agent, key);
    }

    final frame = LookFrame(slice, value, versionOf: (_) => version);
    final key = frame.lights.firstWhere((l) => l.name == 'key');
    frame.refresh();
    final r = reads;
    expect(r, greaterThan(0));
    // Not a key change: a local edit stands until the version moves.
    key.dimmer = 0.25;
    frame.refresh();
    expect(reads, r);
    expect(key.dimmer, 0.25);
    version = 2;
    frame.refresh();
    expect(reads, greaterThan(r));
    expect(key.dimmer, 1);
  });

  // Review B-minor-6: groups normally hold 16-hex Symbols, but a plain name
  // must not throw in the light-state fingerprint.
  test('beginSolve accepts a light group that is not a 16-hex Symbol', () {
    manifest({});
    final slice = SliceIndex(fx.path);
    final frame = LookFrame(slice, slice.agentValue);
    frame.lights.first.groups = {'groupA', 'b'};
    frame.beginSolve();
    frame.lights.first.groups = {'groupB', 'b'};
    frame.beginSolve();
  });
}
