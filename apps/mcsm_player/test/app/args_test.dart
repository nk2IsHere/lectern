import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/args.dart';

void main() {
  test(
    'capture: times sorted and de-duplicated; size; scene from the slice',
    () {
      final a = PlayerArgs.parse([
        '--slice=/d/slices/adv_forestTreehouse',
        '--capture=/o',
        '--at=8.4,2,6.1,2',
        '--size=640x360',
      ]);
      expect(a.slice, '/d/slices/adv_forestTreehouse');
      expect(a.scene, 'adv_forestTreehouse');
      expect(a.capture, '/o');
      expect(a.at, [2.0, 6.1, 8.4]);
      expect((a.width, a.height), (640, 360));
      expect(
        a.scenePath,
        '/d/slices/adv_forestTreehouse/scenes/adv_forestTreehouse.fscene',
      );
    },
  );

  test('real time: defaults', () {
    final a = PlayerArgs.parse(['--slice=/d/s/x']);
    expect((a.capture, a.width, a.height, a.until), (null, 1280, 720, null));
    expect(a.at, isEmpty);
  });

  test('audio: on by default; --audio=off silences; anything else is a usage '
      'error', () {
    expect(PlayerArgs.parse(['--slice=/s']).audio, isTrue);
    expect(PlayerArgs.parse(['--slice=/s', '--audio=off']).audio, isFalse);
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--audio=loud']),
      throwsA(isA<UsageError>()),
    );
  });

  test('look: the Telltale look by default; --look=pbr keeps flutter_scene\'s '
      'materials; anything else is a usage error', () {
    expect(PlayerArgs.parse(['--slice=/s']).telltaleLook, isTrue);
    expect(
      PlayerArgs.parse(['--slice=/s', '--look=pbr']).telltaleLook,
      isFalse,
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--look=toon']),
      throwsA(isA<UsageError>()),
    );
  });

  test('choice: --choice=<index>@<seconds> picks a first-choice option at a '
      'runtime time (the footage\'s path); none by default', () {
    expect(PlayerArgs.parse(['--slice=/s']).choice, isNull);
    expect(PlayerArgs.parse(['--slice=/s', '--choice=1@19.5']).choice, (
      1,
      19.5,
    ));
    for (final bad in ['7@1', '1', 'x@2', '1@x']) {
      expect(
        () => PlayerArgs.parse(['--slice=/s', '--choice=$bad']),
        throwsA(isA<UsageError>()),
        reason: bad,
      );
    }
  });

  test('camera: --camera=<eye>:<target>:<fovY°> overrides the runtime\'s '
      'camera (Telltale frame; a debug view); none by default', () {
    expect(PlayerArgs.parse(['--slice=/s']).camera, isNull);
    final c = PlayerArgs.parse([
      '--slice=/s',
      '--camera=1,2,-3:4.5,5,6:40',
    ]).camera!;
    expect(c.eye, [1.0, 2.0, -3.0]);
    expect(c.target, [4.5, 5.0, 6.0]);
    expect(c.fovDegrees, 40.0);
    for (final bad in ['1,2,3:4,5,6', '1,2:4,5,6:40', 'a,2,3:4,5,6:40']) {
      expect(
        () => PlayerArgs.parse(['--slice=/s', '--camera=$bad']),
        throwsA(isA<UsageError>()),
        reason: bad,
      );
    }
  });

  test('glow: the render feature (REPORT-glow §3.2) on by default; '
      '--glow=off turns it off', () {
    expect(PlayerArgs.parse(['--slice=/s']).glow, isTrue);
    expect(PlayerArgs.parse(['--slice=/s', '--glow=off']).glow, isFalse);
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--glow=maybe']),
      throwsA(isA<UsageError>()),
    );
  });

  test('usage errors', () {
    expect(() => PlayerArgs.parse([]), throwsA(isA<UsageError>()));
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--at=x']),
      throwsA(isA<UsageError>()),
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--size=12']),
      throwsA(isA<UsageError>()),
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--at=2']),
      throwsA(isA<UsageError>()),
      reason: '--at needs --capture',
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--bogus']),
      throwsA(isA<UsageError>()),
    );
  });

  test('entry: boot by default, d1 on request; --input and --seed', () {
    final a = PlayerArgs.parse(['--slice=/s']);
    expect((a.entry, a.input, a.seed), ('boot', null, 0));
    final b = PlayerArgs.parse([
      '--slice=/s',
      '--entry=d1',
      '--input=/x.json',
      '--seed=7',
    ]);
    expect((b.entry, b.input, b.seed), ('d1', '/x.json', 7));
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--entry=menu']),
      throwsA(isA<UsageError>()),
    );
  });
}
