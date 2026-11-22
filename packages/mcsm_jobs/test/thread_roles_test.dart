import 'dart:io' show Platform;

import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:test/test.dart';

/// A thread as the system keeps it, recording each call that changes it.
class _Thread implements ThreadCalls {
  _Thread(this.lvl, {this.pol = linuxSchedOther});

  int lvl, pol;
  bool? eco;
  final calls = <String>[];

  @override
  int level() => lvl;
  @override
  void setLevel(int level) {
    calls.add('level $level');
    lvl = level;
  }

  @override
  void setEcoQos(bool? on) {
    calls.add('eco $on');
    eco = on;
  }

  @override
  int policy() => pol;
  @override
  void setPolicy(int policy) {
    calls.add('policy $policy');
    pol = policy;
  }
}

void main() {
  group('macOS', () {
    test('raise sets user-interactive once', () {
      final t = _Thread(macDefault);
      final r = ThreadRoles(ThreadOs.macos, t)..raise();
      r.raise();
      expect(t.calls, ['level $macUserInteractive']);
      expect(r.inFrameRole(), isTrue);
    });

    test('lower to utility and back; unspecified comes back as default', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.macos, t);
      final prev = r.lower();
      expect(t.lvl, macUtility);
      expect(r.lower(), isNull, reason: 'already utility');
      r.restore(prev);
      expect(t.lvl, macDefault);
    });

    test('a niced process keeps its threads where they are', () {
      final t = _Thread(macDefault);
      final r = ThreadRoles(ThreadOs.macos, t, niced: true);
      expect(r.lower(), isNull);
      expect(t.calls, isEmpty);
    });
  });

  group('Windows', () {
    test('raise: above normal, out of EcoQoS, once', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.windows, t)..raise();
      r.raise();
      expect(t.calls, ['level $winAboveNormal', 'eco false']);
      expect(r.inFrameRole(), isTrue);
    });

    test('lower: below normal in EcoQoS; restore to the system', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.windows, t);
      final prev = r.lower();
      expect((t.lvl, t.eco), (winBelowNormal, true));
      expect(r.inFrameRole(), isFalse);
      r.restore(prev);
      expect((t.lvl, t.eco), (0, null));
    });

    test('a frame thread lowered and restored is opted out again', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.windows, t)..raise();
      r.restore(r.lower());
      expect((t.lvl, t.eco), (winAboveNormal, false));
    });

    test('already low, or an error reading, changes nothing', () {
      for (final level in [winBelowNormal, -2, 0x7fffffff]) {
        final t = _Thread(level);
        expect(ThreadRoles(ThreadOs.windows, t).lower(), isNull);
        expect(t.calls, isEmpty);
      }
    });
  });

  group('Linux', () {
    test('without RLIMIT_NICE: no raise; background by SCHED_BATCH', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.linux, t)..raise();
      expect(t.calls, isEmpty);
      expect(r.inFrameRole(), isTrue);
      final prev = r.lower();
      expect((t.lvl, t.pol), (0, linuxSchedBatch));
      expect(r.lower(), isNull, reason: 'already batch');
      r.restore(prev);
      expect((t.lvl, t.pol), (0, linuxSchedOther));
    });

    test('with RLIMIT_NICE: frame at -5, background at +10 and back', () {
      final t = _Thread(0);
      final r = ThreadRoles(ThreadOs.linux, t, rlimitNice: 25)..raise();
      r.raise();
      expect(t.calls, ['level -5']);
      final prev = r.lower();
      expect(t.lvl, 10);
      r.restore(prev);
      expect(t.lvl, -5);
      expect(t.pol, linuxSchedOther);
    });

    test('a thread under another policy is left alone', () {
      final t = _Thread(0, pol: 5); // SCHED_IDLE
      expect(ThreadRoles(ThreadOs.linux, t).lower(), isNull);
      expect(t.calls, isEmpty);
    });

    test('a limit that only allows the process nice', () {
      final t = _Thread(10);
      final r = ThreadRoles(ThreadOs.linux, t, rlimitNice: 20);
      expect(r.frameNice, 0);
      r.raise();
      expect(t.lvl, 0, reason: 'a thread left high comes back');
    });

    test('the step is from the process nice; niced keeps threads', () {
      final r = ThreadRoles(
        ThreadOs.linux,
        _Thread(15),
        processNice: 15,
        niced: true,
        rlimitNice: 40,
      );
      expect((r.frameNice, r.backgroundNice), (10, 19));
      expect(r.lower(), isNull);
    });
  });

  test('elsewhere: nothing', () {
    final t = _Thread(0);
    final r = ThreadRoles(ThreadOs.none, t)..raise();
    r.restore(r.lower());
    expect(t.calls, isEmpty);
    expect(r.inFrameRole(), isNull);
  });

  test('this system: the real calls take and report the roles', () {
    final known = Platform.isMacOS || Platform.isWindows || Platform.isLinux;
    final prev = lowerThreadQos();
    if (known && !processNiced) {
      expect(prev, isNotNull);
      expect(threadHasFrameRole(), isFalse);
    }
    restoreThreadQos(prev);
    raiseThreadQos();
    // Linux: whether a thread can go above the process depends on RLIMIT_NICE;
    // at the process nice it has the role either way.
    expect(threadHasFrameRole(), known ? isTrue : isNull);
  });
}
