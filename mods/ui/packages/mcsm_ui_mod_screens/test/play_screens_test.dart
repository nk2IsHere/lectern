import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_screen.dart'
    show legendEntries;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

/// The treasure room's first choice as the game's binding gives it at
/// 33.0 s of its reference route: four buttons, the timer half run.
void _choice(UiModel m) {
  m.open('dialog');
  const texts = [
    'Anything for a good story.',
    'Better to be truthful.',
    'It’s your call, Lukas.',
    '...',
  ];
  for (var i = 0; i < 4; i++) {
    final item = 'ui_dialog_mouse${i + 1}';
    final x = i.isEven ? -2.5 : 2.53, y = i < 2 ? -2.46 : -3.25;
    _item(m, 'dialog', item, {
      'x': x,
      'y': y,
      'bx': x,
      'by': y,
      'w': 4.7,
      'h': 0.7,
      'alpha': 1.0,
      'color': 0xFFFFFFFF,
      'textScale': 0.95,
      'width': 4.5,
      'align': 2.0,
      'valign': 2.0,
      'visible': true,
      'rollover': i == 1,
      'text': texts[i],
    });
  }
  _item(m, 'dialog', 'ui_dialog_timerBackground', {
    'x': -0.06,
    'y': -4.75 + 0.8,
    'bx': -0.06,
    'by': -4.75 + 0.8,
    'w': 8.5,
    'h': 0.3,
    'alpha': 1.0,
    'visible': true,
  });
  m
    ..set('dialog', 'ui_dialog_timer', 'playing', true)
    ..set('dialog', 'ui_dialog_timer', 'time', 1.0)
    ..set('dialog', 'ui_dialog_timer', 'length', 4.0);
}

/// The UI scenes' view: 10.795 units high, 16:9.
const _h = 10.795, _w = _h * 16 / 9;

/// Sets [item] of [screen] from [values] given in UI units, y up and 0 at
/// the screen's centre, as an agent binding gives them: its place in shares
/// of the view, its unit's view height, its box about its place.
void _item(UiModel m, String screen, String item, Map<String, Object> values) {
  double d(String k) => (values[k]! as num).toDouble();
  final x = values.containsKey('x')
      ? d('x')
      : (values.containsKey('bx') ? d('bx') : 0.0);
  final y = values.containsKey('y')
      ? d('y')
      : (values.containsKey('by') ? d('by') : 0.0);
  final out = <String, Object>{
    for (final MapEntry(:key, :value) in values.entries)
      switch (key) {
        'visible' => 'shown',
        'color' => 'textColor',
        _ => key,
      }: value,
  };
  for (final k in ['x', 'y', 'bx', 'by', 'w', 'h']) {
    out.remove(k);
  }
  out
    ..['x'] = 0.5 + x / _w
    ..['y'] = 0.5 - y / _h
    ..['sx'] = 1 / _h
    ..['sy'] = 1 / _h;
  if (values.containsKey('w')) {
    final cx = (values.containsKey('bx') ? d('bx') : x) - x;
    final cy = (values.containsKey('by') ? d('by') : y) - y;
    out
      ..['bx0'] = cx - d('w') / 2
      ..['bx1'] = cx + d('w') / 2
      ..['by0'] = cy - d('h') / 2
      ..['by1'] = cy + d('h') / 2;
  }
  for (final MapEntry(:key, :value) in out.entries) {
    m.set(screen, item, key, value is int ? value.toDouble() : value);
  }
}

Future<UiKit> _kit(WidgetTester tester) async {
  final root = seasonTwo();
  if (root == null) return UiKit.empty();
  return (await tester.runAsync(
    () async => UiKit(
      await UiAssets.load(
        root,
        textures: [...UiSkin.textures, ...playTextures],
      ),
    ),
  ))!;
}

Finder _uiText(String text) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == text);

Widget _layer(UiReplica ui, UiKit kit) => UiLayer(
  ui: ui,
  kit: ValueNotifier(kit),
  screenOf: (s) => Offset.zero & s,
  post: (_) {},
);

void main() {
  registerUiModScreens();
  legendTests();
  testWidgets('the dialog choices show the bound texts at their buttons and '
      'the timer from its chore', (tester) async {
    final root = seasonTwo();
    final kit = root == null
        ? UiKit.empty()
        : (await tester.runAsync(
            () async =>
                UiKit(await UiAssets.load(root, textures: [...playTextures])),
          ))!;
    final model = UiModel();
    _choice(model);
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(
      tester,
      kit,
      'dialog_choices',
      ColoredBox(color: const Color(0xFF203040), child: _layer(ui, kit)),
    );
    expect(find.byType(UiText), findsNWidgets(4));
    // Button 2 at x 2.53 UI units: right of the centre by a quarter of
    // the screen's height.
    final b2 = tester.getCenter(find.byType(UiText).at(1));
    expect(b2.dx, closeTo(640 + 2.53 * 720 / 10.795, 2));

    // A hidden button and a stopped timer draw nothing.
    model
      ..set('dialog', 'ui_dialog_mouse4', 'shown', false)
      ..set('dialog', 'ui_dialog_timer', 'playing', false);
    ui.apply(model.takeDelta()!);
    await tester.pump();
    expect(find.byType(UiText), findsNWidgets(3));
    expect(find.byType(UiSliceBox), findsNWidgets(3));
  });

  testWidgets("S1's choices draw at S2's places and the cursor follows", (
    tester,
  ) async {
    final model = UiModel()..open('dialog');
    model.set('dialog', 'scene', 'season', 's1');
    // S1's list of rows in the middle of the screen [LOCAL ep101-A, 136 s].
    for (var i = 0; i < 4; i++) {
      final y = -2.3 - 0.4 * i;
      _item(model, 'dialog', 'ui_dialog_mouse${i + 1}', {
        'visible': true,
        'alpha': 1,
        'x': 0,
        'y': y,
        'bx': 0,
        'by': y,
        'w': 4,
        'h': 0.36,
        'text': 'Choice ${i + 1}',
      });
    }
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(tester, UiKit.empty(), 's1_choices', _layer(ui, UiKit.empty()));
    // Button 2 at S2's top right: x 2.53 and y -2.46 UI units.
    final b2 = tester.getCenter(_uiText('Choice 2'));
    expect(b2.dx, closeTo(640 + 2.53 * 720 / 10.795, 2));
    expect(b2.dy, closeTo(360 + 2.46 * 720 / 10.795, 4));
    // A cursor on the drawn button 2 goes into the hidden row 2.
    const view = Size(1280, 720);
    final p = UiPointerMaps.map(
      [('ui', ui)],
      view,
      Offset(b2.dx / view.width, b2.dy / view.height),
    );
    expect(p.dx, closeTo(0.5, 0.01));
    expect(p.dy, closeTo(0.5 + 2.7 / 10.795, 0.01));
  });

  testWidgets('a mod draws the first of two choices on the left', (
    tester,
  ) async {
    const view = Size(1280, 720);
    tester.view
      ..physicalSize = view
      ..devicePixelRatio = 1;
    addTearDown(() => UiActiveInput.use(pad: false));
    Future<UiReplica> show(UiModel model) async {
      final ui = UiReplica()..apply(model.takeDelta()!);
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) =>
              UiActiveInputScope(child: _layer(ui, UiKit.empty())),
        ),
      );
      return ui;
    }

    // The places of the choices that show, by their numbers, and the hidden row
    // that a cursor on each of them reaches.
    Future<Map<int, (double, int?)>> places({
      required List<int> shown,
      String? season = 's1',
      bool firstLeft = false,
      bool pad = false,
    }) async {
      UiActiveInput.use(pad: pad);
      // A screen without choices ends the set of the last question.
      await show(UiModel()..open('dialog'));
      final model = UiModel()..open('dialog');
      if (season != null) model.set('dialog', 'scene', 'season', season);
      if (firstLeft) model.set('dialog', 'scene', 'firstLeft', true);
      double row(int i) => -2.3 - 0.4 * (i - 1);
      for (final i in shown) {
        _item(model, 'dialog', 'ui_dialog_${pad ? 'controller' : 'mouse'}$i', {
          'visible': true,
          'alpha': 1,
          'x': 0,
          'y': row(i),
          'bx': 0,
          'by': row(i),
          'w': 4,
          'h': 0.36,
          'color': 0xFFDFDFDF,
          'text': 'Choice $i',
        });
      }
      final ui = await show(model);
      return {
        for (final i in shown)
          i: () {
            final at = tester.getCenter(_uiText('Choice $i'));
            final p = UiPointerMaps.map(
              [('ui', ui)],
              view,
              Offset(at.dx / view.width, at.dy / view.height),
            );
            final y = (0.5 - p.dy) * 10.795;
            final hit = [
              for (final k in shown)
                if (!pad && (y - row(k)).abs() < 0.18) k,
            ].firstOrNull;
            return ((at.dx - view.width / 2).sign, hit);
          }(),
      };
    }

    // The game's two choices are the second and the third button.
    expect(await places(shown: [2, 3]), {2: (1.0, 2), 3: (-1.0, 3)});
    expect(await places(shown: [2, 3], firstLeft: true), {
      2: (-1.0, 2),
      3: (1.0, 3),
    });
    // Other sets, a pad and the choices of Season Two stay where they are.
    for (final shown in [
      [1, 2, 3, 4],
      [1, 2, 4],
    ]) {
      expect(
        await places(shown: shown, firstLeft: true),
        await places(shown: shown),
      );
    }
    expect(
      await places(shown: [2, 3], pad: true, firstLeft: true),
      await places(shown: [2, 3], pad: true),
    );
    expect(await places(shown: [2, 3], season: null), {
      2: (1.0, 2),
      3: (-1.0, 3),
    });
  });

  testWidgets("the console layout's choices draw as buttons with the pad's "
      'glyphs of the style in use', (tester) async {
    final model = UiModel()..open('dialog');
    model.set('dialog', 'scene', 'season', 's1');
    // Two choices on X and B, as GameDialog.lua maps them in pad mode.
    for (final (i, text) in [(2, 'Run!'), (3, 'Stay close.')]) {
      _item(model, 'dialog', 'ui_dialog_controller$i', {
        'visible': true,
        'alpha': 1,
        'x': i == 2 ? 0.35 : -0.35,
        'y': -3.5,
        'color': 0xFFDFDFDF,
        'text': text,
      });
    }
    final ui = UiReplica()..apply(model.takeDelta()!);
    addTearDown(() {
      UiActiveInput.prompts = null;
      UiActiveInput.use(pad: false);
    });
    UiActiveInput.prompts = UiPadStyle.xbox;
    UiActiveInput.use(pad: true);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiActiveInputScope(child: _layer(ui, UiKit.empty())),
      ),
    );
    List<String> glyphs() => [
      for (final g in tester.widgetList<UiGlyph>(find.byType(UiGlyph)))
        g.texture,
    ];
    expect(find.byType(UiSliceBox), findsNWidgets(2));
    expect(
      glyphs(),
      unorderedEquals([
        'ui_legend_faceButtonRight',
        'ui_legend_faceButtonLeft',
      ]),
    );
    // X's choice is left of B's in the lower row, the mouse layout's place
    // of two choices.
    final x = tester.getCenter(_uiText('Stay close.'));
    final b = tester.getCenter(_uiText('Run!'));
    expect(x.dx, lessThan(640));
    expect(b.dx, greaterThan(640));
    expect(x.dy, closeTo(b.dy, 1));
    expect(x.dy, closeTo(360 + 3.25 * 720 / 10.795, 4));
    // The glyphs follow the style of the pad in use.
    UiActiveInput.prompts = UiPadStyle.playStation;
    UiActiveInput.use(pad: true);
    await tester.pump();
    expect(glyphs(), unorderedEquals(['pad_ps_circle', 'pad_ps_square']));
  });

  testWidgets('a picked choice of two keeps its place while the other '
      'fades out', (tester) async {
    // Two choices on buttons 2 and 3, as both games map them; picking the
    // first fades button 3 out and holds button 2 for its press [LOCAL S1
    // and S2 ui_dialog_mouseUnpress.chore, ui_dialog_mousePress.chore].
    for (final (season, prefix, texts) in [
      ('s1', 'ui_dialog_mouse', ['Come on!', 'Stay here!']),
      ('', 'ui_dialog_mouse', ['Run!', 'Stay close.']),
      ('s1', 'ui_dialog_controller', ['Go!', 'Wait.']),
    ]) {
      final model = UiModel()..open('dialog');
      if (season.isNotEmpty) model.set('dialog', 'scene', 'season', season);
      for (final (i, text) in [(2, texts[0]), (3, texts[1])]) {
        // S2's show chore leaves two choices on two rows.
        final x = i == 2 ? 2.53 : -2.5, y = i == 2 ? -2.46 : -3.25;
        _item(model, 'dialog', '$prefix$i', {
          'visible': true,
          'alpha': 1,
          'x': x,
          'y': y,
          'bx': x,
          'by': y,
          'w': 4.7,
          'h': 0.7,
          'color': 0xFFDFDFDF,
          'text': text,
        });
      }
      final ui = UiReplica()..apply(model.takeDelta()!);
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) =>
              UiActiveInputScope(child: _layer(ui, UiKit.empty())),
        ),
      );
      final before = tester.getCenter(_uiText(texts[0]));
      // Side by side in the lower row.
      final other = tester.getCenter(_uiText(texts[1]));
      expect(before.dy, closeTo(other.dy, 1), reason: '$season $prefix');
      expect(before.dx, greaterThan(other.dx), reason: '$season $prefix');
      model.set('dialog', '${prefix}3', 'alpha', 0.0);
      ui.apply(model.takeDelta()!);
      await tester.pump();
      expect(_uiText(texts[1]), findsNothing);
      final after = tester.getCenter(_uiText(texts[0]));
      expect(after.dx, closeTo(before.dx, 1), reason: '$season $prefix');
      expect(after.dy, closeTo(before.dy, 1), reason: '$season $prefix');
      // A new set after the choices close takes its own places.
      model.set('dialog', '${prefix}2', 'shown', false);
      ui.apply(model.takeDelta()!);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("S1's verb draws as S2's verb with its preset's icon", (
    tester,
  ) async {
    final model = UiModel()..open('reticle');
    model
      ..set('reticle', 'scene', 'season', 's1')
      ..set('reticle', 'verbs', 'ui_reticle_icon1', 'Open');
    _item(model, 'reticle', 'ui_reticle_icon1', {
      'visible': true,
      'alpha': 1,
      'x': -2.0,
      'y': 0.5,
      'roll': 180,
      'text': 'Open',
      'font': 'pexico_small.font',
      'mesh': 'ui_reticle_verbBacking.d3dmesh',
    });
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(tester, UiKit.empty(), 's1_verb', _layer(ui, UiKit.empty()));
    // The text ends left of the button, along the pill that runs left.
    final r = tester.getRect(_uiText('Open'));
    expect(r.right, lessThan(640 - 2.0 * 720 / 10.795));
  });

  testWidgets('a subtitle shows the revealed part of its line', (tester) async {
    final model = UiModel()..open('subtitle');
    _item(model, 'subtitle', 'ui_subtitle_text', {
      'visible': true,
      'text': 'It’s all fair game.',
      'reveal': 0.25,
      'speed': 2.0,
      'y': -5.35,
      'width': 15.0,
    });
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(tester, UiKit.empty(), 'subtitle', _layer(ui, UiKit.empty()));
    final t = tester.widget<UiText>(find.byType(UiText));
    expect(t.text, 'It’s all ');
  });

  testWidgets("S1's notification, the reticle, the fade and a dialog box", (
    tester,
  ) async {
    final kit = await _kit(tester);
    final model = UiModel()
      ..open('ui_notification')
      ..open('reticle')
      ..open('hud')
      ..open('dialogBox');
    // Ep101's first tutorial at 133.5 s [LOCAL ep101-A route].
    for (final (item, v) in [
      ('ui_notification_background', {'x': -8.75, 'y': 4.5}),
      ('ui_notification_tutorialIcon', {'x': -8.2, 'y': 4.5}),
      (
        'ui_notification_tutorialText',
        {'x': -7.9, 'y': 4.5, 'text': 'You have a limited time to choose!'},
      ),
    ]) {
      _item(model, 'ui_notification', item, {
        'visible': true,
        'alpha': 1,
        ...v,
      });
    }
    // S1's reticle on a banner with one verb [LOCAL ep101-A route, 284.6 s].
    _item(model, 'reticle', 'ui_reticle_expandDefault', {
      'visible': true,
      'alpha': 1,
      'x': 1.0,
      'y': 0.5,
    });
    _item(model, 'reticle', 'ui_reticle_textNoun', {
      'visible': true,
      'alpha': 1,
      'x': 1.0,
      'y': 1.0,
      'text': 'Banner',
      'font': 'pexico_medium.font',
      'align': 2,
      'valign': 3,
      'textScale': 0.85,
    });
    _item(model, 'reticle', 'ui_reticle_icon4', {
      'visible': true,
      'alpha': 1,
      'x': 3.35,
      'y': 1.95,
      'ox': 0.3,
      'text': 'Look At',
      'font': 'pexico_small.font',
      'align': 1,
      'valign': 2,
    });
    _item(model, 'reticle', 'ui_reticle_expandDefaultFacebutton4', {
      'visible': true,
      'alpha': 1,
      'x': 3.35,
      'y': 1.95,
      'texture': 'ui_reticle_expandDefaultFacebuttonUp',
    });
    // A half faded screen.
    _item(model, 'hud', 'ui_overlay', {'visible': true, 'alpha': 1});
    _item(model, 'hud', 'fade', {'r': 0, 'g': 0, 'b': 0, 'a': 0.5});
    // S2's dialog box with two buttons [LOCAL Ep201 ui_dialogBox].
    _item(model, 'dialogBox', 'ui_dialogBox_window', {
      'visible': true,
      'alpha': 1,
      'bx': 0,
      'by': 0.1,
      'w': 9.04,
      'h': 6.44,
    });
    _item(model, 'dialogBox', 'ui_dialogbox_header', {
      'visible': true,
      'alpha': 1,
      'y': 2.1,
      'width': 7,
      'text': 'Main Menu',
      'color': 0xFF5D5D5D,
    });
    _item(model, 'dialogBox', 'ui_dialogbox_message', {
      'visible': true,
      'alpha': 1,
      'y': 1.0,
      'width': 7,
      'text': 'Progress since the last checkpoint will be lost.',
      'color': 0xFF5D5D5D,
      'textScale': 1.1,
    });
    for (final (i, y, label) in [(1, -1.85, 'No'), (2, -0.85, 'Yes')]) {
      _item(model, 'dialogBox', 'ui_dialogBox_button$i', {
        'visible': true,
        'alpha': 1,
        'x': 0,
        'y': y,
        'bx': 0,
        'by': y,
        'w': 5,
        'h': 0.8,
        'text': label,
        'textScale': 0.8,
        'rollover': i == 2,
      });
    }
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(tester, kit, 'play_others', _layer(ui, kit));
    final texts = [
      for (final t in tester.widgetList<UiText>(find.byType(UiText))) t.text,
    ];
    expect(
      texts,
      containsAll([
        'You have a limited time to choose!',
        'Banner',
        'Look At',
        'Main Menu',
        'Yes',
      ]),
    );
  });
}

void legendTests() {
  test("a legend's text splits into an icon and a label per entry", () {
    final e = legendEntries(
      '^imageScale:0.5^<ui_legend_backIcon.d3dtx:-15> Previous Menu',
    );
    expect(
      [for (final x in e) (x.icon, x.label)],
      [('ui_legend_backIcon', 'Previous Menu')],
    );
    final two = legendEntries(
      '^shadowHeight:0^<ui_legend_faceButtonDown.d3dtx: -12>^^ Select    '
      '^shadowHeight:0^<ui_legend_faceButtonRight.d3dtx: -12>^^ Resume Game',
    );
    expect(
      [for (final x in two) (x.icon, x.label)],
      [
        ('ui_legend_faceButtonDown', 'Select'),
        ('ui_legend_faceButtonRight', 'Resume Game'),
      ],
    );
    expect(legendEntries('Paused'), isEmpty);
  });
}
