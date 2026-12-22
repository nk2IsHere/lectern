// Pictures of the sample screens with the S2 season's assets, written with
// MCSM_UI_SHOTS set to a folder.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mod_screen_samples.dart';
import 'shots.dart';

/// The S2 season's overlay, in its folder or its archive.
String? _season() {
  try {
    final d = '${gameDir()}/s2';
    return File('$d/s2.zip').existsSync() ? d : seasonTwo();
  } on StateError {
    return null;
  }
}

void main() {
  final root = _season();
  if (root == null) {
    test('the S2 season', () {}, skip: 'the data folder lacks it');
    return;
  }

  testWidgets('the sample screens draw without an error', (t) async {
    final kit = await loadKit(t, root);
    const size = Size(1920, 1080);
    final map = (await t.runAsync(() async {
      final r = ui.PictureRecorder();
      final c = Canvas(r);
      for (var i = 0; i < 128; i++) {
        c.drawRect(
          Rect.fromLTWH(i % 16, i ~/ 16 + 0.0, 1, 1),
          Paint()
            ..color = Color(0xFF204060 + (i * 37 % 90) * 0x10100 + i % 7 * 9),
        );
      }
      final i = await r.endRecording().toImage(16, 8);
      final b = await i.toByteData(format: ui.ImageByteFormat.png);
      return b!.buffer.asUint8List();
    }))!;
    final mods = await loadMod(t, 'm', {
      'screens/page.rfwtxt': pageSample,
      'screens/chart.rfwtxt': chartSample,
      'screens/hud.rfwtxt': hudSample,
      'pictures/map.png': map,
    });
    final page = Follow(
      UiModel()
        ..open('m.page')
        ..set('m.page', 'page', 'title', 'Runs')
        ..set('m.page', 'clock', 'text', 'On')
        ..set('m.page', 'best', 'text', '12:41')
        ..set('m.page', 'best', 'chapter', 3.0)
        ..set('m.page', 'size', 'value', 2.0),
    );
    // A frame of the game stands in as a plain colour.
    Widget game(Widget child) =>
        ColoredBox(color: const Color(0xFF40566A), child: child);
    final files = mods.screens['m.page']!.files;
    await t.runAsync(() => mods.loadPicture(files, 'map'));
    await shoot(t, kit, 'page', game(page.keys(mods, 'm.page')), size: size);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await shootAgain(t, 'page-slider');

    await t.pumpWidget(const SizedBox());
    final chart = Follow(chartModel(255, screen: 'm.chart'));
    await shoot(t, kit, 'chart', game(chart.keys(mods, 'm.chart')), size: size);
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
    }
    await shootAgain(t, 'chart-far');

    await t.pumpWidget(const SizedBox());
    final hud = Follow(
      UiModel()
        ..open('m.hud')
        ..set('m.hud', 'coins', 'count', 7.0),
    );
    await shoot(t, kit, 'hud', game(hud.layer(mods, kit)), size: size);
    // A narrow window keeps the screen in the game's 16:9 view.
    await shoot(
      t,
      kit,
      'page-1280x800',
      game(page.keys(mods, 'm.page')),
      size: const Size(1280, 800),
    );
    expect(mods.problems, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    mods.dispose();
  });

  testWidgets('the dialog log', (t) async {
    final kit = await loadKit(t, root);
    final text = File(
      '${mcsmRepo()}/mods/examples/dialog_log/screens/main.rfwtxt',
    ).readAsStringSync();
    final mods = await loadMod(t, 'log', {'screens/main.rfwtxt': text});
    const olivia = '#f7776d', lukas = '#bcb5e6', jesse = '#ffffff';
    // The latest entry comes first, as the mod gives them.
    final entries = <Map<String, Object>>[
      for (var part = 0; part < 4; part++) ...[
        {'who': 'Jesse', 'text': 'We should get going!', 'color': jesse},
        {
          'text':
              'A long line of dialog that needs more than one line of the '
              'log, as the people of this game like to talk and seldom stop '
              'at the end of a sentence.',
          'color': lukas,
          'gap': 6.0,
        },
        {'who': 'Lukas', 'text': 'Well, not yet.', 'color': lukas},
        {
          'kind': 'choice',
          'note': part.isEven ? 'They will remember that.' : '',
          for (final (i, o) in const [
            'Not now.',
            'That is a long answer to a question.',
            'Yes!',
            '...',
            'A fifth one',
          ].indexed)
            if (i < 3 + part % 3) ...{
              'o${i + 1}': o,
              's${i + 1}': i == part % 3 ? 'taken' : 'other',
            },
        },
        {'who': 'Olivia', 'text': 'Are we done?', 'color': olivia},
        {'who': 'White Pumpkin', 'text': 'Never.', 'color': '#ffb347'},
        {
          'kind': 'scene',
          'text': 'Treasure Room $part',
          'gap': part == 3 ? 0.0 : 44.0,
        },
      ],
    ];
    final model = UiModel()
      ..open('log.main')
      ..set('log.main', 'head', 'title', 'Hero in Residence');
    var stops = 0;
    for (final (i, e) in entries.indexed) {
      ({
        'kind': 'line',
        'gap': 24.0,
        ...e,
      }).forEach((k, v) => model.set('log.main', 'entries#${i + 1}', k, v));
      if (e['kind'] == 'choice') {
        model.set('log.main', 'choices#${++stops}', 'at', i + 1.0);
      }
    }
    final log = Follow(model);
    // The frame of the game as the pause menu dims it.
    Widget page(Follow f) => ColoredBox(
      color: const Color(0xFF1C2630),
      child: f.keys(mods, 'log.main'),
    );
    const size = Size(1920, 1080);
    await shoot(t, kit, 'dialog-log', page(log), size: size);
    for (final (i, k) in const [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowLeft,
    ].indexed) {
      await t.sendKeyEvent(k);
      await t.pump();
      await shootAgain(t, 'dialog-log-choice$i');
    }
    for (var i = 0; i < 12; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump(const Duration(milliseconds: 200));
    }
    await shootAgain(t, 'dialog-log-start');
    final empty = Follow(
      UiModel()
        ..open('log.main')
        ..set('log.main', 'head', 'title', 'Hero in Residence')
        ..set('log.main', 'head', 'empty', 'Nobody has said anything yet.'),
    );
    await shoot(t, kit, 'dialog-log-empty', page(empty), size: size);
    expect(mods.problems, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    mods.dispose();
  });
}
