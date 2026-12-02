@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/slice.dart';

/// The accepted D1 run's events that the tests compare with, a fixture whose
/// choice texts are hashes ([_textHash]).
List<Map<String, Object?>> _baseline() => [
  for (final e
      in (jsonDecode(File('test/fixtures/d1_baseline.json').readAsStringSync())
              as Map)['events']
          as List)
    (e as Map).cast<String, Object?>(),
];

/// The 64-bit FNV-1a hash of [text]'s UTF-8 bytes as 16 hex digits.
String _textHash(Object? text) {
  var h = 0xcbf29ce484222325;
  for (final c in utf8.encode('$text')) {
    h = (h ^ c) * 0x100000001b3;
  }
  return BigInt.from(h).toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

void main() {
  final skip = sliceSkip;

  test(
    'the D1 opening on the game\'s own Lua: lines, the first choice, the default',
    () {
      final base = _baseline();
      final s = GameSession(
        slicePath,
        log: (_) {},
        timeSeed: fixedTimeSeed,
        dt: 1 / 60,
      )..boot();
      final log = s.runtime.log.lines;
      bool taken() => log.any((l) => l['type'] == 'choice');
      while (!taken() && s.clock < 40) {
        s.tick();
      }

      // Times relative to cs_treeHouse_1's start (D1's t = 0 is its scene open).
      double start(List<Map<String, Object?>> ls) =>
          ls.firstWhere(
                (l) =>
                    l['type'] == 'chore_start' &&
                    l['file'] == 'env_forestTreehouse_cs_treeHouse_1.chore',
              )['t']!
              as double;
      final t0 = start(log), b0 = start(base);

      final choices = log.firstWhere((l) => l['type'] == 'choices');
      final baseChoices = base.firstWhere((l) => l['type'] == 'choices');
      // The input choices' texts; the default (no display text; D1 wrote
      // "...") is the last.
      List<Object?> texts(Map<String, Object?> e, {bool hash = false}) => [
        for (final c in e['choices']! as List)
          (c as Map)['default'] == true
              ? 'default'
              : hash
              ? _textHash(c['text'])
              : c['text'],
      ];
      expect(texts(choices, hash: true), texts(baseChoices));
      expect(
        (choices['t']! as double) - t0,
        closeTo((baseChoices['t']! as double) - b0, 1 / 60 + 1e-6),
      );

      // The voice lines up to the pick, in D1's order at D1's times (± a frame).
      final choiceAt =
          log.firstWhere((l) => l['type'] == 'choice')['t']! as double;
      final baseChoiceAt =
          base.firstWhere((l) => l['type'] == 'choice')['t']! as double;
      List<(Object?, double)> lines(
        List<Map<String, Object?>> ls,
        double from,
        double until,
      ) => [
        for (final l in ls)
          if (l['type'] == 'line_start' && (l['t']! as double) < until)
            (l['id'], (l['t']! as double) - from),
      ];
      final ours = lines(log, t0, choiceAt);
      final theirs = lines(base, b0, baseChoiceAt);
      expect(
        [for (final (id, _) in ours) id],
        [for (final (id, _) in theirs) id],
      );
      for (var i = 0; i < ours.length; i++) {
        expect(
          ours[i].$2,
          closeTo(theirs[i].$2, 1 / 60 + 1e-6),
          reason: 'line ${ours[i].$1}',
        );
      }

      // No pick: the default, when the 7 s timer runs out.
      final choice = log.firstWhere((l) => l['type'] == 'choice');
      expect(choice['default'], isTrue);
      expect(choice['index'], 3);
      expect(
        choiceAt - (choices['t']! as double),
        inInclusiveRange(7.0, 7.0 + 0.25),
      );
    },
    skip: skip,
  );

  test(
    'the picked D1: a click on "Chicken-sized zombies." at D1\'s pick time; lines through cs_treeHouse_7',
    () {
      final base = _baseline();
      final s =
          GameSession(
              slicePath,
              log: (_) {},
              timeSeed: fixedTimeSeed,
              dt: 1 / 60,
            )
            ..boot()
            ..controls.focused = true;
      double start(List<Map<String, Object?>> ls) =>
          ls.firstWhere(
                (l) =>
                    l['type'] == 'chore_start' &&
                    l['file'] == 'env_forestTreehouse_cs_treeHouse_1.chore',
              )['t']!
              as double;
      double at(List<Map<String, Object?>> ls, String type) =>
          ls.firstWhere((l) => l['type'] == type)['t']! as double;
      final b0 = start(base);
      // D1 modelled the selection's time; the click comes two frames earlier
      // (dispatch → ActivateChoice's Yield → DlgSelectChoice → the next dialog
      // update).
      final after = at(base, 'choice') - at(base, 'choices') - 2 / 60;
      final runner = InputScriptRunner(
        s,
        InputScript.parse(
          '[{"on": "choices", "n": 1, "after": $after, "click": "ui_dialog_mouse2"}]',
        ),
      );
      final log = s.runtime.log.lines;
      final end = at(base, 'd1_end') - b0;
      while (s.clock < 90) {
        runner.beforeTick();
        s.tick();
        if (log.any(
              (l) =>
                  l['type'] == 'chore_start' &&
                  l['file'] == 'env_forestTreehouse_cs_treeHouse_1.chore',
            ) &&
            s.runtime.time - start(log) > end + 1) {
          break;
        }
      }
      final t0 = start(log);
      final choice = log.firstWhere((l) => l['type'] == 'choice');
      expect(choice['index'], 1);
      expect(
        (choice['t']! as double) - t0,
        closeTo(at(base, 'choice') - b0, 1 / 60 + 1e-6),
      );
      List<(Object?, double)> lines(
        List<Map<String, Object?>> ls,
        double from,
      ) => [
        for (final l in ls)
          if (l['type'] == 'line_start' &&
              (l['t']! as double) - from <= end + 1e-6)
            (l['id'], (l['t']! as double) - from),
      ];
      final ours = lines(log, t0), theirs = lines(base, b0);
      expect(
        [for (final (id, _) in ours) id],
        [for (final (id, _) in theirs) id],
      );
      for (var i = 0; i < ours.length; i++) {
        expect(
          ours[i].$2,
          closeTo(theirs[i].$2, 1 / 60 + 1e-6),
          reason: 'line ${ours[i].$1}',
        );
      }
    },
    skip: skip,
  );
}
