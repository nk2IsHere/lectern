@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:prismarine_snap/prismarine_snap.dart' show SnapError;
import 'package:test/test.dart';

import 'plain_game.dart';

/// The treasure room's first reference route (mcsm_game's fixture
/// `test/fixtures/treasure_room`) through a game folder whose stack
/// holds the repository's UI mod: the dialog choices' screen binds the
/// hidden ui_dialog scene at the first choice, the game plays on as it does
/// without the mod, and a snapshot restored mid-choice shows the same
/// screen.
void main() {
  registerUiMod();
  final game = gameDir();
  const episode = 'adv_orderHallTreasureRoom201';
  final repo = mcsmRepo();
  final skip = !Directory('$game/$episode').existsSync()
      ? 'no treasure room in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  late final Directory modded;
  setUpAll(() {
    if (skip != false) return;
    // A game folder of links to the live overlays and a pointer to the mod.
    modded = Directory.systemTemp.createTempSync('ui_mod_game');
    for (final name in [episode, 'ep201', 'ep201_male', 's2']) {
      Link('${modded.path}/$name').createSync('$game/$name');
    }
    File('${modded.path}/ui.yml').writeAsStringSync('path: $repo/mods/ui\n');
  });
  tearDownAll(() {
    if (skip == false) modded.deleteSync(recursive: true);
  });

  (GameSession, InputReplay) start(String slice) {
    final replay = InputReplay.parse(
      utf8.decode(
        gzip.decode(
          File(
            '$repo/packages/mcsm_game/test/fixtures/treasure_room/'
            'branch-1_route.jsonl.gz',
          ).readAsBytesSync(),
        ),
      ),
    );
    late final GameSession g;
    g = GameSession(slice, time: () => replay.seed + g.clock.floor());
    replay.bootWindow(g);
    bootStart(g, replay.start!);
    return (g, replay);
  }

  /// Plays to [until], reading the UI's bindings after every tick.
  /// Returns the frames played.
  int play(GameSession g, InputReplay replay, double until) {
    var frames = 0;
    while (g.clock < until) {
      final dt = replay.beforeTick(g);
      if (dt == null) break;
      g.tick(dt);
      g.prismUi?.update(g);
      frames++;
    }
    return frames;
  }

  List<String> log(GameSession g) => [
    for (final l in g.runtime.log.lines) jsonEncode(l),
  ];

  test('the first choice reads from the hidden dialog scene, and the game '
      'plays on as without the mod', () {
    final (plain, plainReplay) = start(
      '${plainGame(game, addTearDown).path}/$episode',
    );
    play(plain, plainReplay, 40);
    final (g, replay) = start('${modded.path}/$episode');
    expect(g.prismUi, isNotNull);
    play(g, replay, 33);
    final m = g.prismUi!.model;
    expect(m.isOpen('dialog'), isTrue);
    expect(m.get('dialog', 'ui_dialog_mouse4', 'text'), '...');
    expect(m.get('dialog', 'ui_dialog_mouse2', 'shown'), isTrue);
    // Button 2 of S2's dialog is at x 2.53 UI units (formats/s2/frame.md),
    // in a view 10.795 units high.
    double v(String key) => m.get('dialog', 'ui_dialog_mouse2', key)! as double;
    final aspect = g.display.renderWidth / g.display.renderHeight;
    final box = v('x') + (v('bx0') + v('bx1')) / 2 * v('sx') / aspect;
    expect((box - 0.5) * aspect * 10.795, closeTo(2.53, 0.01));
    expect(m.get('dialog', 'ui_dialog_timer', 'length'), 4.0);
    expect(m.replaced, contains('ui_dialog.scene'));
    // The overlay of a slice without UI scene files draws no text of a
    // scene that a screen draws in its place (S2's subtitle was drawn
    // twice).
    expect([
      for (final t in g.overlay().texts)
        if (m.replaced.contains(t.scene.toLowerCase())) t.agent,
    ], isEmpty);
    play(g, replay, 40);
    expect(log(g), log(plain));
  }, skip: skip);

  test('a session refuses a snapshot whose extensions differ from its own', () {
    final reg = gameSnapRegistry();
    final (a, replayA) = start('${modded.path}/$episode');
    play(a, replayA, 2);
    final withUi = a.writeSnapshot(reg);
    final (p, replayP) = start('${plainGame(game, addTearDown).path}/$episode');
    play(p, replayP, 2);
    final plain = p.writeSnapshot(reg);
    expect(
      () => start(
        '${plainGame(game, addTearDown).path}/$episode',
      ).$1.readSnapshot(reg, withUi),
      throwsA(
        isA<SnapError>().having(
          (e) => '$e',
          'message',
          contains('the extension ui, which this game folder'),
        ),
      ),
    );
    expect(
      () => start('${modded.path}/$episode').$1.readSnapshot(reg, plain),
      throwsA(
        isA<SnapError>().having(
          (e) => '$e',
          'message',
          contains('taken without the extensions ui'),
        ),
      ),
    );
  }, skip: skip);

  test('a snapshot restored mid-choice shows the same screen', () {
    final reg = gameSnapRegistry();
    final (a, replayA) = start('${modded.path}/$episode');
    final frames = play(a, replayA, 32.95);
    final bytes = a.writeSnapshot(reg);
    play(a, replayA, 33);
    final (b, replayB) = start('${modded.path}/$episode');
    b.readSnapshot(reg, bytes);
    replayB.skipTo(frames);
    play(b, replayB, 33);
    final ma = a.prismUi!.model, mb = b.prismUi!.model;
    for (var i = 1; i <= 4; i++) {
      for (final key in ['shown', 'text', 'x', 'y', 'alpha']) {
        expect(
          mb.get('dialog', 'ui_dialog_mouse$i', key),
          ma.get('dialog', 'ui_dialog_mouse$i', key),
          reason: 'ui_dialog_mouse$i $key',
        );
      }
    }
    for (final key in ['playing', 'time', 'length']) {
      expect(
        mb.get('dialog', 'ui_dialog_timer', key),
        ma.get('dialog', 'ui_dialog_timer', key),
        reason: 'ui_dialog_timer $key',
      );
    }
  }, skip: skip);

  test('the pause menu mirrors every widget its menu clones', () {
    final g = GameSession('${modded.path}/ep201_male', timeSeed: fixedTimeSeed);
    bootStart(g, {'kind': 'episode'});
    for (var i = 0; i < 60; i++) {
      g.tick(1 / 30);
    }
    // The pause menu opens as the game's pause key opens it, on a thread of
    // its own: it waits for frames.
    g.runMain('ThreadStart(Menu_Open)');
    for (var i = 0; i < 120; i++) {
      g.tick(1 / 30);
      g.prismUi!.update(g);
    }
    final m = g.prismUi!.model;
    expect(m.replaced, contains('ui_menupause.scene'));
    expect(m.replaced, contains('ui_listbutton.scene'));
    final items = m.screens['menu']!.items;
    final labels = [
      for (final MapEntry(:key, :value) in items.entries)
        if (key.endsWith('_label') && value.values['shown'] == true)
          value.values['text'],
    ];
    print('pause menu: $labels');
    expect(labels.length, greaterThanOrEqualTo(3));
    expect(labels, everyElement(isA<String>()));
    expect(m.get('menu', 'ui_menuPause_background', 'shown'), isTrue);
  }, skip: skip);
}
