import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

void main() {
  test('a play request shows t = 0 on its first frame', () {
    final c = Controller(length: 2)..play();
    c.advance(0.5);
    expect(c.time, 0);
    c.advance(0.5);
    expect(c.time, 0.5);
  });

  test('past its length: ended, then stopped one frame later', () {
    final log = <String>[];
    final c = Controller(length: 1)
      ..onEnded.add(() => log.add('ended'))
      ..onStopped.add(() => log.add('stopped'))
      ..play();
    final child = Controller(length: 1, manualTime: true, parent: c)..play();
    c
      ..advance(0)
      ..advance(1.5);
    expect((c.time, c.ended, c.active), (1.0, true, true));
    expect(log, isEmpty);
    c.advance(0.1);
    expect(log, ['ended', 'stopped']);
    expect((c.active, c.contribution), (false, 0.0));
    expect((child.active, child.contribution), (false, 0.0));
  });

  test('looping wraps with fmod', () {
    final c = Controller(length: 1, looping: true)..play();
    c
      ..advance(0)
      ..advance(2.25);
    expect(c.time, closeTo(0.25, 1e-12));
    expect((c.ended, c.active), (false, true));
  });

  test('end-pause holds the last frame and keeps contributing', () {
    final c = Controller(length: 1, endPause: true)..play();
    c
      ..advance(0)
      ..advance(3)
      ..advance(1);
    expect((c.time, c.paused, c.active, c.ended), (1.0, true, true, false));
    expect(c.contribution, 1.0);
  });

  test('contribution is own × parent', () {
    final p = Controller(length: 1)
      ..play()
      ..ownContribution = 0.5;
    final c = Controller(length: 1, parent: p)
      ..play()
      ..ownContribution = 0.4;
    expect(c.contribution, closeTo(0.2, 1e-12));
    expect(p.children, [c]);
  });

  test('a fade reaches its target linearly over the time given', () {
    final c = Controller(length: 10)..play();
    c
      ..advance(0)
      ..fadeTo(0, 2)
      ..advance(0.5);
    expect(c.ownContribution, closeTo(0.75, 1e-12));
    c.advance(1);
    expect(c.ownContribution, closeTo(0.25, 1e-12));
    c.advance(1);
    expect(c.ownContribution, 0);
    c.fadeTo(1, 0);
    expect(c.ownContribution, 1);
  });

  test('fading is true until a fade completes', () {
    final c = Controller(length: 10)..play();
    c.advance(0);
    expect(c.fading, isFalse);
    // From == to completes at once (0x5fcfe0), so fade from 0.
    c.fadeTo(1, 0.5);
    expect(c.fading, isFalse);
    c
      ..ownContribution = 0
      ..fadeTo(1, 0.5);
    expect(c.fading, isTrue);
    c.advance(0.25);
    expect(c.fading, isTrue);
    c.advance(0.25);
    expect(c.fading, isFalse);
    c.fadeTo(0, 0);
    expect(c.fading, isFalse);
  });

  test('a paused controller does not advance', () {
    final c = Controller(length: 2)..play();
    c
      ..advance(0)
      ..advance(0.5)
      ..paused = true
      ..advance(1);
    expect(c.time, 0.5);
  });

  test('timeScale scales the advance', () {
    final c = Controller(length: 4)..play();
    c
      ..advance(0)
      ..timeScale = 2
      ..advance(0.5);
    expect(c.time, 1.0);
  });

  test('a manual-time controller ignores advance', () {
    final c = Controller(length: 2, manualTime: true)..play();
    c
      ..advance(0)
      ..advance(1);
    expect(c.time, 0);
    c.time = 1.5;
    c.advance(1);
    expect((c.time, c.ended), (1.5, false));
  });

  test('a stopped controller does not advance or fire again', () {
    var stops = 0;
    final c = Controller(length: 1)
      ..onStopped.add(() => stops++)
      ..play();
    c
      ..stop()
      ..stop()
      ..advance(5);
    expect((stops, c.time, c.active), (1, 0.0, false));
  });

  group('setTime follows SetTime (0x5fc7b0)', () {
    double set(double t, {double length = 2, bool looping = false}) =>
        (Controller(length: length, looping: looping)..setTime(t)).time;

    test('past the length clamps, or wraps when looping', () {
      expect(set(3), 2);
      expect(set(3, looping: true), closeTo(1, 1e-12));
    });

    test('below 0 wraps with fmod (not a clamp)', () {
      expect(set(-0.5), closeTo(1.5, 1e-12));
      expect(set(-4.5), closeTo(1.5, 1e-12));
    });

    test('a zero length adopts the time as the length', () {
      final c = Controller()..setTime(1.25);
      expect((c.length, c.time), (1.25, 1.25));
    });

    test('a negative length (the -100000 sentinel) always gives 0', () {
      for (final t in [0.0, -50000.0, -100000.0, 1.0]) {
        expect(set(t, length: -100000), 0, reason: '$t');
      }
    });

    test('a non-finite or huge time gives 0', () {
      expect(set(double.nan), 0);
      expect(set(double.infinity, looping: true), 0);
    });
  });

  group('review fixes', () {
    test(
      'end-pause: onEnded fires the update after, and it keeps playing (0x5fdc74)',
      () {
        final log = <String>[];
        final c = Controller(length: 1, endPause: true)
          ..onEnded.add(() => log.add('ended'))
          ..onStopped.add(() => log.add('stopped'))
          ..play();
        c
          ..advance(0)
          ..advance(2);
        expect((c.paused, c.ended), (true, true));
        expect(log, isEmpty);
        c.advance(0.1);
        expect((c.ended, c.active, c.time), (false, true, 1.0));
        expect(log, ['ended']);
        expect(c.contribution, 1.0);
      },
    );

    test(
      'a paused or manual controller does not fade (0x5fd7aa before 0x5fd878)',
      () {
        final c = Controller(length: 4)..play();
        c
          ..advance(0)
          ..fadeTo(0, 1)
          ..paused = true
          ..advance(0.5);
        expect(c.ownContribution, 1.0);
        c
          ..paused = false
          ..advance(0.5);
        expect(c.ownContribution, closeTo(0.5, 1e-12));
      },
    );

    test('fadeIn unpauses and skips the next advance (0x5fd080)', () {
      final c = Controller(length: 4)..play();
      c
        ..advance(0)
        ..ownContribution = 0
        ..paused = true
        ..fadeIn(1);
      expect(c.paused, isFalse);
      c.advance(0.5); // the re-armed play frame
      expect((c.time, c.ownContribution), (0.0, 0.0));
      c.advance(0.5);
      expect(c.ownContribution, closeTo(0.5, 1e-12));
    });

    test('fadeIn restarts the weight at 0 and fades to 1 (0x5fd0b0)', () {
      final c = Controller(length: 4)..play();
      c.advance(0);
      expect(c.ownContribution, 1);
      final done = <bool>[];
      c
        ..onFadeDone.add(() => done.add(true))
        ..fadeIn(0.2);
      expect(c.ownContribution, 0);
      c
        ..advance(0.1)
        ..advance(0.1);
      expect(c.ownContribution, closeTo(0.5, 1e-12));
      c.advance(0.1);
      expect(c.ownContribution, 1);
      expect(done, [true]);
    });
  });

  group('the exe flag model (REPORT-api-engine C0)', () {
    List<String> logOf(Controller c) {
      final log = <String>[];
      c
        ..onEnded.add(() => log.add('end'))
        ..onStopped.add(() => log.add('deactivate'))
        ..onFinished.add(() => log.add('finish'))
        ..onFadeDone.add(() => log.add('fade'));
      return log;
    }

    test('the end path: end callbacks, deactivate, finish, finished', () {
      final c = Controller(length: 1)..play();
      final log = logOf(c);
      c
        ..advance(0.5)
        ..advance(2);
      expect(c.finished, isFalse);
      expect(log, isEmpty);
      c.advance(0.1);
      expect(log, ['end', 'deactivate', 'finish']);
      expect((c.finished, c.playing), (true, false));
    });

    test('an end-paused controller finishes but keeps holding', () {
      final c = Controller(length: 1, endPause: true)..play();
      final log = logOf(c);
      c
        ..advance(0.5)
        ..advance(2)
        ..advance(0.1);
      expect(log, ['end']);
      expect(
        (c.finished, c.active, c.paused, c.playing),
        (true, true, true, true),
      );
    });

    test('kill fires the end callbacks synchronously, and again', () {
      final c = Controller(length: 5)..play();
      final log = logOf(c);
      c.kill();
      expect(log, ['end', 'deactivate', 'finish']);
      expect((c.finished, c.playing), (true, false));
      c.kill();
      expect(log.where((l) => l == 'end'), hasLength(2));
    });

    test('stopNow deactivates without end or finish callbacks', () {
      final c = Controller(length: 5)..pause();
      final log = logOf(c);
      c.stopNow();
      expect(log, ['deactivate']);
      expect((c.paused, c.finished, c.playing), (false, false, false));
    });

    // ControllerStop (0x5fc310) skips the +0x90 list: no removal until a
    // kill; Play reactivates the children too (0x5fc6a0) [ORACLE
    // 2026-10-30, Wine oracle].
    test('stopNow keeps the owner; play resumes it whole; kill removes', () {
      final c = Controller(length: 5)..play();
      final child = Controller(length: 5, manualTime: true, parent: c)..play();
      final log = logOf(c);
      c.onRemoved.add(() => log.add('remove'));
      c.stopNow();
      expect((c.active, child.active, c.contribution), (false, false, 0.0));
      c.play();
      expect((c.active, child.active, child.contribution), (true, true, 1.0));
      c
        ..stopNow()
        ..kill();
      expect(log, ['deactivate', 'deactivate', 'end', 'remove', 'finish']);
    });

    test(
      'a fade-out reaches 0, then ends the controller at the next update',
      () {
        final c = Controller(length: 10)..play();
        final log = logOf(c);
        c
          ..advance(0.1)
          ..fadeOut(0.5);
        c.advance(0.25);
        expect(c.ownContribution, closeTo(0.5, 1e-9));
        c.advance(0.25);
        expect(log, ['fade']);
        expect(c.ownContribution, 0);
        c.advance(0.1);
        expect(log, ['fade', 'end', 'deactivate', 'finish']);
      },
    );

    test('an eased fade-out follows 1.5u² − u³ + 0.5u of controller time', () {
      final c = Controller(length: 10)..play();
      c
        ..advance(0.1)
        ..fadeOut(1, eased: true)
        ..advance(0.25);
      expect(c.ownContribution, closeTo(1 - 0.203125, 1e-9));
    });

    test('fadeOut(0) finishes now: finish callbacks only', () {
      final c = Controller(length: 10)..play();
      final log = logOf(c);
      c.fadeOut(0);
      expect(log, ['deactivate', 'finish']);
      expect((c.finished, c.playing), (true, false));
    });

    test('fadeTo with pauseAtEnd pauses when the fade completes', () {
      final c = Controller(length: 10)..play();
      c
        ..advance(0.1)
        ..fadeTo(0.5, 0.2, pauseAtEnd: true)
        ..advance(0.1);
      expect(c.paused, isFalse);
      c.advance(0.1);
      expect((c.ownContribution, c.paused), (0.5, true));
    });

    test('playing is active or fresh; pause re-arms the fresh frame', () {
      final c = Controller(length: 10);
      expect(c.playing, isFalse);
      c.pause();
      expect((c.playing, c.active, c.paused), (true, true, true));
      c.advance(0.1);
      expect(c.time, 0);
    });

    test('a length below 1e-4 is killed by its first update', () {
      final c = Controller(length: 0)..play();
      final log = logOf(c);
      c.advance(0.1);
      expect(log, isEmpty);
      c.advance(0.1);
      expect(log, ['end', 'deactivate', 'finish']);
    });

    test("a scene's time scale multiplies the advance", () {
      final c = Controller(length: 10)..play();
      c
        ..sceneTimeScale = (() => 0.5)
        ..advance(0.1)
        ..advance(0.2);
      expect(c.time, closeTo(0.1, 1e-12));
    });

    // 0x5fcf30: S comes from the root's bound scene (+0x7c), so a nested
    // chore's resource controllers freeze with their chore.
    test('a child follows its root\'s scene scale; at 0 it holds', () {
      final root = Controller(length: 10)..play();
      final child = Controller(length: 10, parent: root)..play();
      root.sceneTimeScale = () => 0;
      for (final c in [root, child]) {
        c
          ..advance(0.1)
          ..advance(0.2);
      }
      expect((root.time, child.time), (0, 0));
      expect(child.sceneScale, 0);
    });
  });

  test('sound volume: own × the parent\'s, through the whole tree, also for '
      'a child added later (0x5fc8e0, 0x5fc5c0, 0x5fe162)', () {
    final root = Controller(length: 2)..play();
    final rc = Controller(length: 1, manualTime: true, parent: root)..play();
    expect((root.soundVolume, rc.soundVolume), (1.0, 1.0));
    root.ownSoundVolume = 0;
    expect((root.soundVolume, rc.soundVolume), (0.0, 0.0));
    root.ownSoundVolume = 0.5;
    rc.ownSoundVolume = 0.5;
    final late = Controller(length: 1, manualTime: true, parent: rc)..play();
    expect((rc.soundVolume, late.soundVolume), (0.25, 0.25));
  });
}
