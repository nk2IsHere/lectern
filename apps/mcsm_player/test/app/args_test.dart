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

  test(
    '--sim: real time runs the sim on its own isolate, a capture in '
    'this one; inline or isolate chooses; anything else is a usage error',
    () {
      expect(PlayerArgs.parse(['--slice=/s']).sim, 'isolate');
      expect(PlayerArgs.parse(['--slice=/s', '--capture=/o']).sim, 'inline');
      expect(PlayerArgs.parse(['--slice=/s', '--sim=inline']).sim, 'inline');
      expect(
        PlayerArgs.parse(['--slice=/s', '--capture=/o', '--sim=isolate']).sim,
        'isolate',
      );
      expect(
        () => PlayerArgs.parse(['--slice=/s', '--sim=thread']),
        throwsA(isA<UsageError>()),
      );
    },
  );

  test('--ui-preload: real time loads the UI scenes before play, a capture '
      'as the game opens them; on or off chooses', () {
    expect(PlayerArgs.parse(['--slice=/s']).uiPreload, isTrue);
    expect(PlayerArgs.parse(['--slice=/s', '--capture=/o']).uiPreload, isFalse);
    expect(
      PlayerArgs.parse(['--slice=/s', '--ui-preload=off']).uiPreload,
      isFalse,
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--ui-preload=later']),
      throwsA(isA<UsageError>()),
    );
  });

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

  test('background runs (--background=on or MCSM_BACKGROUND=1) are silent '
      'unless --audio=on; captures still render their audio.wav', () {
    const bg = {'MCSM_BACKGROUND': '1'};
    final env = PlayerArgs.parse(['--slice=/s'], env: bg);
    expect((env.background, env.audio), (true, false));
    final flag = PlayerArgs.parse(['--slice=/s', '--background=on']);
    expect((flag.background, flag.audio), (true, false));
    expect(
      PlayerArgs.parse(['--slice=/s', '--audio=on'], env: bg).audio,
      isTrue,
    );
    expect(
      PlayerArgs.parse(['--slice=/s', '--background=off'], env: bg).background,
      isFalse,
    );
    expect(
      PlayerArgs.parse(['--slice=/s', '--capture=/o'], env: bg).audio,
      isTrue,
    );
    expect(PlayerArgs.parse(['--slice=/s'], env: const {}).audio, isTrue);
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

  test(
    '--input and --seed (unset is null, 0 refused); the D1 driver\'s '
        '--entry and --choice are gone',
    () {
      final a = PlayerArgs.parse(['--slice=/s']);
      expect((a.input, a.seed), (null, null));
      final b = PlayerArgs.parse(['--slice=/s', '--input=/x.json', '--seed=7']);
      expect((b.input, b.seed), ('/x.json', 7));
      // Seed 0 would stick the engine RNG at 0, which the exe's time() can't
      // (lua-runtime.md "The all-zero state").
      for (final bad in [
        '--entry=d1',
        '--choice=1@19',
        '--seed=0',
        '--seed=x',
      ]) {
        expect(
          () => PlayerArgs.parse(['--slice=/s', bad]),
          throwsA(isA<UsageError>()),
        );
      }
    },
  );

  // Episode M0 R8: where a run starts — the prologue (a new game) or the
  // treehouse seed; unset, the session decides from the slice.
  test('start: episode or treehouse; unset is null; others are errors', () {
    expect(PlayerArgs.parse(['--slice=/s']).start, isNull);
    expect(
      PlayerArgs.parse(['--slice=/s', '--start=episode']).start,
      'episode',
    );
    expect(
      PlayerArgs.parse(['--slice=/s', '--start=treehouse']).start,
      'treehouse',
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--start=menu']),
      throwsA(isA<UsageError>()),
    );
  });

  // A later episode's earlier choices (lua-and-resdesc.md "Episode boot").
  test('choices: random, A, B or save; unset is null', () {
    List<String?> parse(List<String> v) => [
      for (final x in v)
        PlayerArgs.parse(['--slice=/s', '--choices=$x']).choices,
    ];
    expect(PlayerArgs.parse(['--slice=/s']).choices, isNull);
    expect(parse(['random', 'a', 'B', 'save', 'SAVE']), [
      'random',
      'A',
      'B',
      'save',
      'save',
    ]);
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--choices=C']),
      throwsA(isA<UsageError>()),
    );
  });

  test('ui: assets or overlay; unset is null', () {
    expect(PlayerArgs.parse(['--slice=/s']).ui, isNull);
    expect(PlayerArgs.parse(['--slice=/s', '--ui=overlay']).ui, 'overlay');
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--ui=flat']),
      throwsA(isA<UsageError>()),
    );
  });

  test('--render-quality: 1 to 9, else a usage error; none by default', () {
    expect(PlayerArgs.parse(['--slice=/s']).renderQuality, isNull);
    expect(
      PlayerArgs.parse(['--slice=/s', '--render-quality=6']).renderQuality,
      6,
    );
    for (final bad in ['0', '10', 'top']) {
      expect(
        () => PlayerArgs.parse(['--slice=/s', '--render-quality=$bad']),
        throwsA(isA<UsageError>()),
      );
    }
  });

  // Save/load spec R2–R4.
  test('start: continue; saves: real time uses <data>/saves/default, '
      'captures none, --saves=off none, --saves=<dir> that dir; --load', () {
    expect(
      PlayerArgs.parse(['--slice=/s', '--start=continue']).start,
      'continue',
    );
    expect(PlayerArgs.parse(['--slice=/s']).saves, endsWith('/saves/default'));
    expect(
      PlayerArgs.parse(['--slice=/s', '--capture=/o', '--at=1']).saves,
      isNull,
    );
    expect(PlayerArgs.parse(['--slice=/s', '--saves=off']).saves, isNull);
    expect(PlayerArgs.parse(['--slice=/s', '--saves=/x/p']).saves, '/x/p');
    expect(
      PlayerArgs.parse(['--slice=/s', '--load=/r/saves/2']).load,
      '/r/saves/2',
    );
    expect(PlayerArgs.parse(['--slice=/s']).load, isNull);
  });

  // The launcher (new game, saves, the shipped debug menu) opens for a plain
  // real-time start; any explicit start, route, capture or unattended run
  // skips it.
  test('launcher: only a plain real-time start opens it', () {
    expect(PlayerArgs.parse(['--slice=/s']).launcher, isTrue);
    for (final extra in [
      '--start=episode',
      '--start=continue',
      '--load=/r/saves/1',
      '--start-at=t:5',
      '--route=/r/route.jsonl',
      '--input=/x.json',
      '--background=on',
    ]) {
      expect(
        PlayerArgs.parse(['--slice=/s', extra]).launcher,
        isFalse,
        reason: extra,
      );
    }
    expect(
      PlayerArgs.parse(['--slice=/s', '--capture=/o', '--at=1']).launcher,
      isFalse,
    );
  });

  test('--record-frames: the recorder starts by itself at each t, for n s', () {
    expect(PlayerArgs.parse(['--slice=/s']).recordFrames, isEmpty);
    expect(
      PlayerArgs.parse(['--slice=/s', '--record-frames=36.5']).recordFrames,
      [(at: 36.5, seconds: 2.0)],
    );
    expect(
      PlayerArgs.parse(['--slice=/s', '--record-frames=40:5']).recordFrames,
      [(at: 40.0, seconds: 5.0)],
    );
    expect(
      PlayerArgs.parse([
        '--slice=/s',
        '--record-frames=40:1,52.5',
      ]).recordFrames,
      [(at: 40.0, seconds: 1.0), (at: 52.5, seconds: 2.0)],
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--record-frames=x']),
      throwsA(isA<UsageError>()),
    );
  });

  test('--panel opens the F1 panel; --cull picks the view culling (ab/aa '
      'for captures); --window is the unattended window\'s size', () {
    final d = PlayerArgs.parse(['--slice=/s']);
    expect((d.panel, d.cull), (false, 'on'));
    final a = PlayerArgs.parse([
      '--slice=/s',
      '--panel=on',
      '--cull=ab',
      '--window=1414x796',
    ]);
    expect((a.panel, a.cull), (true, 'ab'));
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--cull=maybe']),
      throwsA(isA<UsageError>()),
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--panel=yes']),
      throwsA(isA<UsageError>()),
    );
  });

  test('--glow-mask: the exe\'s mask over the depth prepass by default '
      '(the user, 2026-10-22); own keeps the earlier one', () {
    expect(PlayerArgs.parse(['--slice=/s']).glowMaskOverPrepass, isTrue);
    expect(
      PlayerArgs.parse([
        '--slice=/s',
        '--glow-mask=own',
      ]).glowMaskOverPrepass,
      isFalse,
    );
    expect(
      () => PlayerArgs.parse(['--slice=/s', '--glow-mask=both']),
      throwsA(isA<UsageError>()),
    );
  });
}
