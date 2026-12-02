@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

/// Ep101's corpus route A through a game folder whose stack holds the
/// repository's UI mod, at its first choice: S1's subtitle and the choice
/// timer's bar read from their hidden scenes, as Lua set them. The route's
/// first 140 s are the fixture `test/fixtures/ep101_a_route.jsonl.gz`
/// (research/2026-12-02/references/route_fixture.py).
void main() {
  registerUiMod();
  final game = gameDir();
  const route = 'test/fixtures/ep101_a_route.jsonl.gz';
  const episode = 'ep101';
  final repo = mcsmRepo();
  final skip = !Directory('$game/$episode').existsSync()
      ? 'no Ep101 in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  late final Directory modded;
  setUpAll(() {
    if (skip != false) return;
    modded = Directory.systemTemp.createTempSync('ui_mod_subtitle_timer_game');
    for (final name in [episode, 's1', 's2']) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
  });
  tearDownAll(() {
    if (skip == false) modded.deleteSync(recursive: true);
  });

  test('the first choice shows its subtitle line and the timer bar\'s '
      'colour', () {
    final replay = InputReplay.parse(
      utf8.decode(gzip.decode(File(route).readAsBytesSync())),
    );
    late final GameSession g;
    g = GameSession(
      '${modded.path}/$episode',
      dt: 1 / 30,
      time: () => replay.seed + g.clock.floor(),
    );
    replay.bootWindow(g);
    bootStart(g, replay.start!);
    while (g.clock < 134) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      g.prismUi?.update(g);
    }
    final m = g.prismUi!.model;
    // S1's Lua sets the subtitle's Text Font as a file name, not a handle.
    expect(m.get('subtitle', 'ui_subtitle_text', 'shown'), isTrue);
    expect(m.get('subtitle', 'ui_subtitle_text', 'font'), isA<String>());
    expect(
      m.get('subtitle', 'ui_subtitle_text', 'text'),
      startsWith('Just to be clear'),
    );
    // The timer chore keys the bar's Render Diffuse Color from green.
    final tint = (m.get('dialog', 'ui_dialog_timerBar', 'tint')! as double)
        .toInt();
    expect((tint >> 8) & 0xff, greaterThan((tint >> 16) & 0xff));
  }, skip: skip);
}
