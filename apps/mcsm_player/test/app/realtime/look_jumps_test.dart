import 'dart:ui' show VoidCallback;

import 'package:flutter/services.dart' show PhysicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_player/src/app/debug/fast_forward.dart';
import 'package:mcsm_player/src/app/realtime/look_jumps.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiJump;

class _Host implements JumpHost {
  List<DebugMenuEntry>? all = const [
    DebugMenuEntry(1, 1, 'Act 1', null, null),
    DebugMenuEntry(1, 2, 'New World', 'NewWorld', null),
    DebugMenuEntry(1, 3, 'Skyland Town', 'SkylandTown.lua', null),
    DebugMenuEntry(1, 4, 'Skyland Town - Milo', 'SkylandTown.lua', 'x()'),
    DebugMenuEntry(1, 5, 'New World - Return', 'NewWorld', 'y()'),
  ];
  VoidCallback? read;
  @override
  String? shownScene = 'adv_skylandTown';
  String? route = 'route';
  FastForwardResult next = FastForwardResult(true, 1, 'cut', [12]);
  final log = <String>[];

  @override
  List<DebugMenuEntry>? points(VoidCallback onRead) {
    read = onRead;
    return all;
  }

  @override
  Future<FastForwardResult> runTo(FastForwardTarget target) async {
    log.add('$target');
    return next;
  }

  @override
  Future<String?> recording() async => route;
  @override
  void showHeld() => log.add('show');
  @override
  void startAt(DebugMenuEntry point) => log.add(point.text);
  @override
  void replayTo(String recording, double time) => log.add('$recording:$time');
}

void main() {
  setUp(LookJumps.forget);

  test('the scenes go along the points of the debug menu', () {
    final host = _Host();
    var jumps = LookJumps(host);
    expect(jumps.scenes, hasLength(4));
    // The first point that runs the scene on the screen.
    expect(jumps.at, 1);
    jumps.jump(UiJump.nextScene);
    expect(host.log, ['Skyland Town - Milo']);
    expect(jumps.busy, isNotNull);
    jumps.jump(UiJump.nextScene);
    expect(host.log, hasLength(1), reason: 'one jump at a time');
    // The next session keeps the place, also in a scene with two points.
    expect(LookJumps.reopens, isTrue);
    jumps = LookJumps(host)..opened();
    expect(LookJumps.reopens, isFalse);
    expect(jumps.at, 2);
    // The story goes on into a scene that the list has twice.
    host.shownScene = 'adv_newWorld';
    expect(jumps.at, 3);
    jumps.jump(UiJump.nextScene);
    expect(jumps.note, contains('last scene'));
    // A session that no jump started forgets the place.
    expect(LookJumps(host).at, 0);
  });

  test('a list that is still read or empty says so', () {
    final host = _Host()..all = null;
    final jumps = LookJumps(host);
    var told = 0;
    jumps.addListener(() => told++);
    expect(jumps.scenes, isNull);
    jumps.jump(UiJump.nextScene);
    expect(jumps.note, contains('being read'));
    host
      ..all = const []
      ..read!();
    expect(told, 2);
    expect(jumps.scenes, isEmpty);
    jumps.jump(UiJump.lastScene);
    expect(jumps.note, contains('no list'));
    expect(host.log, isEmpty);
  });

  test(
    'a run ahead tells why it stopped and the way back knows its cuts',
    () async {
      final host = _Host();
      var jumps = LookJumps(host)..cut(3);
      jumps.jump(UiJump.lastCut);
      expect(jumps.note, contains('first shot'));
      jumps.jump(UiJump.nextCut);
      await pumpEventQueue();
      expect(host.log, ['next:cut', 'show']);
      expect((jumps.busy, jumps.note), (null, null));
      // The first frame after the run shows the same cut again.
      jumps.cut(12.03);
      host.next = FastForwardResult(true, 9, 'choice', [15, 18]);
      jumps.jump(UiJump.ahead);
      await pumpEventQueue();
      expect(jumps.note, contains('choice'));
      host.log.clear();
      jumps.jump(UiJump.lastCut);
      await pumpEventQueue();
      expect(host.log, ['route:15.0']);
      jumps = LookJumps(host);
      // The replay ends at that shot.
      jumps
        ..cut(15)
        ..jump(UiJump.lastCut);
      await pumpEventQueue();
      expect(host.log.last, 'route:12.0');
    },
  );

  test('a run without a recording cannot go back', () async {
    final host = _Host()..route = null;
    final jumps = LookJumps(host)
      ..cut(1)
      ..cut(2)
      ..jump(UiJump.lastCut);
    await pumpEventQueue();
    expect(jumps.note, contains('no recording'));
    expect(host.log, isEmpty);
  });

  test('three keys side by side go every step', () {
    UiJump? at(PhysicalKeyboardKey k, bool shift) =>
        LookJumps.stepOf(k, shift: shift);
    const comma = PhysicalKeyboardKey.comma;
    const period = PhysicalKeyboardKey.period;
    const slash = PhysicalKeyboardKey.slash;
    expect({
      for (final k in [comma, period, slash])
        for (final shift in [false, true]) at(k, shift),
    }, UiJump.values.toSet());
    expect(at(PhysicalKeyboardKey.keyW, false), isNull);
  });

  test('a scene belongs to a script whatever the season calls it', () {
    expect(LookJumps.isOf('BeaconTown.lua', 'adv_beaconTown'), isTrue);
    expect(LookJumps.isOf('NewWorld', 'adv_newWorld'), isTrue);
    expect(LookJumps.isOf('BeaconTown.lua', 'adv_beaconTownAlley'), isFalse);
  });
}
