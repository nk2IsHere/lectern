import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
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

  test('a light and a look object as the log writes them', () {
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
    final o = LookObject('Zombie01', 'b', lightmapped: false)
      ..center = Vector3(0.123456789, 1, 2)
      ..radius = 1.5;
    final j = objectRecord(
      LookObjectView(
        o,
        null,
        {'light_r': Vector4(1, 2, 3, 4)},
        const [],
        shown: true,
      ),
      mismatch: ['light_r'],
      sharedWith: ['Zombie02|b'],
    );
    expect(j, {
      'agent': 'Zombie01',
      'group': 'b',
      'center': [0.12346, 1.0, 2.0],
      'radius': 1.5,
      'reused': false,
      'prevSlot0': null,
      'packed': {
        'light_r': [1.0, 2.0, 3.0, 4.0],
      },
      'mismatch': ['light_r'],
      'sharedWith': ['Zombie02|b'],
    });
  });

  test('sphereInView culls by the camera frustum (z mirrored)', () {
    final vp =
        makePerspectiveMatrix(radians(60), 1, 0.1, 100) *
        makeViewMatrix(Vector3.zero(), Vector3(0, 0, -1), Vector3(0, 1, 0));
    // Telltale z is flutter_scene's −z: a Telltale (0, 0, 10) is 10 ahead.
    expect(sphereInView(Vector3(0, 0, 10), 1, vp), isTrue);
    expect(sphereInView(Vector3(0, 0, -10), 1, vp), isFalse);
    expect(sphereInView(Vector3(0, 0, -10), 1, null), isTrue);
  });

  test('encodePng(alpha: true): an RGBA PNG (a UI layer keeps its alpha)', () {
    final rgba = Uint8List.fromList([
      for (var i = 0; i < 2; i++) ...[i * 10, i * 10 + 1, i * 10 + 2, 100 + i],
    ]);
    final png = encodePng(rgba, 2, 1, alpha: true);
    final b = ByteData.sublistView(png);
    expect((png[24], png[25]), (8, 6));
    final idatLen = b.getUint32(33);
    final rows = ZLibDecoder().convert(png.sublist(41, 41 + idatLen));
    expect(rows, [0, 0, 1, 2, 100, 10, 11, 12, 101]);
  });

  test('encodePng: an RGB PNG of unfiltered rows (alpha dropped)', () {
    final rgba = Uint8List.fromList([
      for (var i = 0; i < 6; i++) ...[i * 10, i * 10 + 1, i * 10 + 2, i],
    ]);
    final png = encodePng(rgba, 3, 2);
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    final b = ByteData.sublistView(png);
    expect(String.fromCharCodes(png.sublist(12, 16)), 'IHDR');
    expect((b.getUint32(16), b.getUint32(20)), (3, 2));
    expect((png[24], png[25]), (8, 2));
    // IHDR's CRC over type + data, and IEND's well-known one.
    expect(b.getUint32(29), 0x1216f14d);
    expect(png.sublist(png.length - 12), [
      0,
      0,
      0,
      0,
      0x49,
      0x45,
      0x4e,
      0x44,
      0xae,
      0x42,
      0x60,
      0x82,
    ]);
    final idatLen = b.getUint32(33);
    expect(String.fromCharCodes(png.sublist(37, 41)), 'IDAT');
    final rows = ZLibDecoder().convert(png.sublist(41, 41 + idatLen));
    expect(rows, [
      0,
      0,
      1,
      2,
      10,
      11,
      12,
      20,
      21,
      22,
      0,
      30,
      31,
      32,
      40,
      41,
      42,
      50,
      51,
      52,
    ]);
  });
}
