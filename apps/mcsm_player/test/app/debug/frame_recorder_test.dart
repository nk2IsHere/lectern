import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';
import 'package:mcsm_player/src/app/debug/frame_recorder.dart';
import 'package:vector_math/vector_math.dart';

TtLight _light(String name) => TtLight(
  name: name,
  type: 1,
  groups: {'b'},
  color: Vector4(1, 0.5, 0.25, 0),
  colorDark: Vector4.zero(),
  intensity: 2,
  dimmer: 1,
  colorCorrection: 0,
  diffuseIntensity: 1,
  specularIntensity: 1,
  minDistance: 0,
  maxDistance: 10,
  wrap: 0,
  on: true,
  dynamicOnLightmap: false,
  keyLight: false,
)..position = Vector3(1, 2, 3);

void main() {
  test('F6 is the frame recorder; F1, F5 and F12 keep their keys', () {
    expect(debugKeyOf(LogicalKeyboardKey.f6), DebugKey.recordFrames);
    expect(debugKeyOf(LogicalKeyboardKey.f1), DebugKey.panel);
    expect(debugKeyOf(LogicalKeyboardKey.f5), DebugKey.save);
    expect(debugKeyOf(LogicalKeyboardKey.f12), DebugKey.dump);
    expect(debugKeyOf(LogicalKeyboardKey.f2), isNull);
    expect(debugKeyOf(LogicalKeyboardKey.keyP), isNull);
  });

  test('the recorder builds nothing while off, then writes one json line '
      'per frame under frames/<n>/', () async {
    final run = Directory.systemTemp.createTempSync('mcsm_frames_');
    addTearDown(() => run.deleteSync(recursive: true));
    final r = FrameRecorder(seconds: 60);
    var built = 0;
    Map<String, Object?> record() => {'t': 0.5 * ++built};
    r.tick(record);
    expect(built, 0, reason: 'zero cost when not recording');
    final d = r.start(run)!;
    expect(d.path, '${run.path}/frames/0');
    expect(r.start(run), isNull, reason: 'one recording at a time');
    r
      ..tick(record)
      ..tick(record);
    await r.stop();
    expect(r.recording, isFalse);
    final lines = File('${d.path}/frames.jsonl').readAsLinesSync();
    expect(lines.map(jsonDecode).toList(), [
      {'n': 0, 't': 0.5},
      {'n': 1, 't': 1.0},
    ]);
    r.tick(record);
    expect(built, 2);
    expect(r.start(run)!.path, '${run.path}/frames/1');
    await r.stop();
  });

  test('a recording ends by itself after its seconds', () async {
    final run = Directory.systemTemp.createTempSync('mcsm_frames_');
    addTearDown(() => run.deleteSync(recursive: true));
    final r = FrameRecorder(seconds: 0)..start(run);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    r.tick(() => {});
    expect(r.recording, isFalse);
  });

  test('a light as the log writes it', () {
    final l = _light('light_key');
    expect(lightRecord(l), {
      'name': 'light_key',
      'type': 1,
      'on': true,
      'groups': ['b'],
      'color': [1.0, 0.5, 0.25, 0.0],
      'final': l.finalColor.storage.map(r5).toList(),
      'intensity': 2.0,
      'dimmer': 1.0,
      'diffuse': 1.0,
      'pos': [1.0, 2.0, 3.0],
      'dir': [0.0, 0.0, 1.0],
    });
  });

  test('sphereInView culls by the camera frustum (z mirrored)', () {
    final vp =
        makePerspectiveMatrix(radians(60), 1, 0.1, 100) *
        makeViewMatrix(Vector3.zero(), Vector3(0, 0, -1), Vector3(0, 1, 0));
    // Telltale z is the .fscene frame's −z: a Telltale (0, 0, 10) is 10
    // ahead.
    expect(sphereInView(Vector3(0, 0, 10), 1, vp), isTrue);
    expect(sphereInView(Vector3(0, 0, -10), 1, vp), isFalse);
    expect(sphereInView(Vector3(0, 0, -10), 1, null), isTrue);
  });
}
