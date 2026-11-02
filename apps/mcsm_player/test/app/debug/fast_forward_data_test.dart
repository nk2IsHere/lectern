@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_player/src/app/debug/fast_forward.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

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

/// docs/superpowers/specs/2026-10-13-player-debug-tools-design.md R6.
void main() {
  final skip = File('$_slice/manifest.json').existsSync()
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
    // Episode M0 R8: a scene's entry, as the episode reaches it.
    expect(
      FastForwardTarget.parse('scene:adv_forestStage').scene,
      'adv_forestStage',
    );
    expect(() => FastForwardTarget.parse('nope'), throwsFormatException);
  });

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
}
