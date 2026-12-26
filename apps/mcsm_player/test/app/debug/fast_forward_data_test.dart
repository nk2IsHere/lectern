@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/fast_forward.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

const _walk = '''[
  {"at": 163.5, "aim": "obj_chestForestStageTreehouseB"},
  {"at": 164.0, "aim": "ui_reticle_icon1"},
  {"at": 164.3, "key": "0x1080"},
  {"at": 172.5, "hold": ["0x41", 1.2]},
  {"at": 174.5, "aim": "obj_chestForestStageTreehouseA"},
  {"at": 175.0, "aim": "ui_reticle_icon1"},
  {"at": 175.3, "key": "0x1080"},
  {"at": 182.5, "hold": ["0x44", 0.9]},
  {"at": 183.5, "hold": ["0x53", 1.4]},
  {"at": 185.0, "aim": "obj_logicalTrapDoor"},
  {"at": 186.0, "aim": "obj_logicalTrapDoor"},
  {"at": 186.5, "aim": "ui_reticle_icon1"},
  {"at": 186.8, "key": "0x1080"}
]''';

/// Fast-forward to a target along the slice's own logic.
void main() {
  final skip = (overlayGameFile(_slice, 'manifest.json') != null)
      ? false
      : 'no slice at $_slice';

  GameSession boot() =>
      GameSession(_slice, log: (_) {}, timeSeed: fixedTimeSeed)
        ..boot()
        ..controls.focused = true;

  test('targets parse: chore:, line:, t:', () {
    expect(FastForwardTarget.parse('t:12.5').time, 12.5);
    expect(
      FastForwardTarget.parse('chore:cs_forestWalk_7').chore,
      'cs_forestWalk_7',
    );
    expect(FastForwardTarget.parse('line:SOLD OUT').line, 'SOLD OUT');
    // A scene's entry, as the episode reaches it.
    expect(
      FastForwardTarget.parse('scene:adv_forestStage').scene,
      'adv_forestStage',
    );
    expect(FastForwardTarget.parse('next:+10').ahead, 10);
    expect('${FastForwardTarget.parse('next:+10')}', 'next:+10');
    expect(FastForwardTarget.parse('next:cut').next, 'cut');
    for (final bad in ['nope', 'next:+x', 'next:word']) {
      expect(() => FastForwardTarget.parse(bad), throwsFormatException);
    }
  });

  test('next:cut stops at the next shot and next:+1 a second later, both at '
      'an open choice too', () async {
    final g = boot();
    final first = await fastForwardGame(g, FastForwardTarget.parse('next:cut'));
    expect((first.reached, first.why), (true, 'cut'));
    final at = g.runtime.time;
    expect(first.cuts, [at]);
    final second = await fastForwardGame(
      g,
      FastForwardTarget.parse('next:cut'),
    );
    expect(second.why, 'cut');
    expect(second.cuts.single, greaterThan(at));
    final from = g.runtime.time;
    // A choice is the person's own.
    final waits = await fastForwardGame(g, FastForwardTarget.parse('next:+60'));
    expect(waits.why, 'choice');
    expect(waits.cuts, everyElement(inInclusiveRange(from, g.runtime.time)));
    expect(
      (await fastForwardGame(g, FastForwardTarget.parse('next:cut'))).frames,
      0,
    );
    // The same game run again has its shots at the same times.
    final again = boot();
    final r = await fastForwardGame(again, FastForwardTarget.parse('t:$from'));
    expect(r.cuts, [...first.cuts, ...second.cuts]);
    final ahead = await fastForwardGame(
      boot(),
      FastForwardTarget.parse('next:+1'),
    );
    expect((ahead.why, ahead.frames), ('time', 30));
  }, skip: skip);

  test(
    'a skip takes the first answer of a choice, also in its recording',
    () async {
      final g = boot();
      final rec = InputRecorder(g, seed: fixedTimeSeed);
      final r = await fastForwardGame(g, FastForwardTarget.skim('next:+30'));
      expect((r.why, r.answers), ('time', 1));
      List<Object?> said(GameSession g) => [
        for (final l in g.runtime.log.lines)
          if (l['type'] == 'line_start') l['text'],
      ];
      final lines = said(g);
      final route = rec.toJsonLines();
      expect(route, contains('"probe":[["answer"]]'));
      final again = GameSession(
        _slice,
        log: (_) {},
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
      )..boot();
      final on = InputRecorder(again, seed: fixedTimeSeed);
      await fastForwardGame(
        again,
        FastForwardTarget.parse('t:${g.runtime.time - 0.1}'),
        route: InputReplay.parse(route),
      );
      expect(said(again), lines);
      // A recording of the replay has the answer too.
      expect(on.toJsonLines(), contains('"probe":[["answer"]]'));
      // The next cut lies behind the choice.
      final cut = boot();
      await fastForwardGame(cut, FastForwardTarget.parse('next:choice'));
      final next = await fastForwardGame(
        cut,
        FastForwardTarget.skim('next:cut'),
      );
      expect((next.why, next.answers), ('cut', 1));
    },
    skip: skip,
  );

  test('along the free-walk script, chore:…cs_forestWalk_1 is reached at '
      'about 211 s', () async {
    final g = boot();
    final r = await fastForwardGame(
      g,
      FastForwardTarget.parse('chore:env_forestTreehouse_cs_forestWalk_1'),
      script: InputScriptRunner(g, InputScript.parse(_walk)),
    );
    expect(r.reached, isTrue);
    expect(g.runtime.time, closeTo(211, 1));
  }, skip: skip);

  test('t: stops at the time; without input the treehouse dialog plays on '
      '(timed choices default)', () async {
    final g = boot();
    final r = await fastForwardGame(g, FastForwardTarget.parse('t:60'));
    expect(r.reached, isTrue);
    expect(g.runtime.time, closeTo(60, 1 / 30 + 1e-9));
  }, skip: skip);

  test('scene: stops at the scene\'s open', () async {
    final g = boot();
    final r = await fastForwardGame(
      g,
      FastForwardTarget.parse('scene:adv_forestTreehouse'),
    );
    expect(r.reached, isTrue);
    expect(g.scenes.scene('adv_forestTreehouse')!.active, isTrue);
  }, skip: skip);

  test('a target never reached stops at the limit', () async {
    final g = boot();
    final r = await fastForwardGame(
      g,
      FastForwardTarget.parse('chore:no_such.chore'),
      limit: 5,
    );
    expect(r.reached, isFalse);
    expect(g.runtime.time, closeTo(5, 1 / 30 + 1e-9));
  }, skip: skip);

  test('in free walk without input it stops as stalled (no chore, line or '
      'choice for 90 game seconds), not at the limit', () async {
    final g = boot();
    final r = await fastForwardGame(
      g,
      FastForwardTarget.parse('chore:env_forestTreehouse_cs_forestWalk_1'),
    );
    expect(r.reached, isFalse);
    expect(r.why, 'stalled');
    // Free walk starts at ~163 s.
    expect(g.runtime.time, lessThan(163 + 120));
  }, skip: skip);

  test('next:choice stops at each choice and at the free walk', () async {
    final g = boot();
    final next = FastForwardTarget.parse('next:choice');
    final r = await fastForwardGame(g, next);
    expect((r.reached, r.why), (true, 'choice'));
    expect(g.runtime.time, closeTo(18.1, 0.5));
    // It does not pass a choice that is open.
    expect((await fastForwardGame(g, next)).frames, 0);
    var last = r;
    for (var i = 0; i < 8 && last.why == 'choice'; i++) {
      while (g.choiceOpen) {
        g.tick(1 / 30);
      }
      last = await fastForwardGame(g, next);
    }
    expect(last.why, 'control');
    expect(g.playerHasControl, isTrue);
    expect(g.runtime.time, closeTo(160, 10));
    expect(() => FastForwardTarget.parse('next:line'), throwsFormatException);
  }, skip: skip);
}
