import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_layout.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

// The player's own rows among the game's rows of the settings pages in
// play: a slider of the player's options on S2's Audio/Display page and on
// the Controls page, which has no rows of the game's.

/// The UI scenes' view: 10.795 units high, 16:9.
const _h = 10.795, _w = _h * 16 / 9;

/// The codes that S2's input maps bind to the menus' press, way back and
/// step [LOCAL ep201 WidgetInputHandler.imap, UI.imap].
const _s2 = {
  'press': '816,512,32,13',
  'back': '513,27,519,146,1537',
  'sides': '37,527,1541,39,526,1542',
};

void _item(
  UiModel m,
  String item, {
  double x = 0,
  double y = 0,
  double? w,
  double h = 0.8,
  bool shown = true,
  Map<String, Object> more = const {},
}) {
  final values = <String, Object>{
    'shown': shown,
    'alpha': 1.0,
    'priority': 300.0,
    'x': 0.5 + x / _w,
    'y': 0.5 - y / _h,
    'sx': 1 / _h,
    'sy': 1 / _h,
    if (w != null) ...{
      'bx0': -w / 2,
      'bx1': w / 2,
      'by0': -h / 2,
      'by1': h / 2,
    },
    ...more,
  };
  for (final MapEntry(:key, :value) in values.entries) {
    m.set('menu', item, key, value);
  }
}

/// The hidden settings page of S2 with its three buttons, the tabs.
void _settingsTabs(UiModel m) {
  _item(m, 'ui_menuPause_header', more: {'text': 'Paused'}, shown: false);
  _item(m, 'ui_menuSettings_header', more: {'text': 'Settings'}, shown: false);
  for (final (i, (id, label)) in const [
    ('controls', 'Controls'),
    ('audioDisplay', 'Audio/Display'),
    ('gameplay', 'Gameplay'),
  ].indexed) {
    _item(m, 'ui_menuSettings_${id}_button', y: 3.0 - i, w: 6.7, shown: false);
    _item(
      m,
      'ui_menuSettings_${id}_label',
      y: 3.0 - i,
      shown: false,
      more: {'text': label},
    );
  }
  for (final MapEntry(:key, :value) in _s2.entries) {
    m.set('menu', 'inputs', key, value);
  }
}

/// S2's Audio/Display page with its rows Volume, Subtitles and Size, the
/// row [selected] selected.
UiScreen _audioPage(String selected) {
  final m = UiModel()..open('menu');
  _settingsTabs(m);
  const p = 'ui_menuSettingsAudioDisplay';
  _item(m, '${p}_header', y: 4.5, more: {'text': 'Audio/Display Settings'});
  for (final (i, (id, label)) in const [
    ('master', 'Volume'),
    ('subtitles', 'Subtitles'),
    ('size', 'Size'),
  ].indexed) {
    final y = 3.0 - i;
    _item(
      m,
      '${p}_${id}_button',
      y: y,
      w: 11,
      more: {'uvV': id == selected ? 0.25 : 0.0},
    );
    _item(m, '${p}_${id}_label', x: -3, y: y, more: {'text': label});
    _item(m, '${p}_${id}_value', x: 2, y: y, more: {'text': 'On'});
  }
  _item(m, '${p}_legendButton_back', y: -4.5, w: 2.4, h: 0.56);
  return (UiReplica()..apply(m.takeDelta()!)).screens['menu']!;
}

/// S2's Controls page: its header and its way back, no rows.
UiScreen _controlsPage() {
  final m = UiModel()..open('menu');
  _settingsTabs(m);
  const p = 'ui_menuControls';
  _item(m, '${p}_header', y: 4.5, more: {'text': 'Controls'});
  _item(m, '${p}_legendButton_back', y: -4.5, w: 2.4, h: 0.56);
  return (UiReplica()..apply(m.takeDelta()!)).screens['menu']!;
}

/// The player's option of the tests, a slider in eighths.
double _value = 0.5;

UiSetting _row() => UiSettingSlider(
  'speed',
  'Speed',
  value: _value,
  step: 0.125,
  text: '${(_value * 8).round()}',
  onChanged: (v) {
    _value = v;
    UiPlayerRows.notify();
  },
  description: 'The speed of the tests.',
);

/// Declares the option `speed` on [page] after [after].
void _declare(String page, {String? after}) {
  UiPlayerRows.declared = [
    UiPlayerRow(page: page, option: 'speed', after: after),
  ];
}

/// The input of the screen [s] for [key] as the menu's key map gives it,
/// answered when it is the player's. Returns the event's parts and whether
/// the player kept the key.
(List<Object?>?, bool) _press(UiScreen s, UiKey key) {
  final e = menuKeyMap(s, key);
  if (e == null || e.item != UiPlayerRows.item) return (e?.toJson(), false);
  final kept = UiPlayerRows.answer(
    e.action,
    e.value as String?,
    UiSounds.silent,
  );
  return (e.toJson(), kept);
}

Offset _share(Rect r) => Offset(r.center.dx / 1920, r.center.dy / 1080);

void main() {
  registerUiModScreens();
  setUp(() {
    MenuLayout.endSwitch();
    _value = 0.5;
    UiPlayerRows.rowOf = (o) => o == 'speed' ? _row() : null;
  });
  tearDown(() {
    UiPlayerRows.declared = const [];
    UiPlayerRows.rowOf = (_) => null;
    UiPlayerRows.focused = null;
    UiActiveInput.use(pad: false);
  });

  test('a declared row shows after the page\'s rows, or after the game\'s '
      'row that it gives, and an option the player lacks shows none', () {
    const page = 'ui_menuSettingsAudioDisplay';
    List<String> ids(UiScreen s) => [
      for (final r in MenuLayout.of(
        UiScreenContext(s, (_) {}),
      )!.settings().shown!.rows)
        r.id,
    ];
    _declare(page);
    expect(ids(_audioPage('master')), ['master', 'subtitles', 'size', 'speed']);
    _declare(page, after: 'master');
    expect(ids(_audioPage('master')), ['master', 'speed', 'subtitles', 'size']);
    _declare('ui_menuControls');
    expect(ids(_audioPage('master')), ['master', 'subtitles', 'size']);
    UiPlayerRows.declared = const [UiPlayerRow(page: page, option: 'unknown')];
    expect(ids(_audioPage('master')), ['master', 'subtitles', 'size']);
  });

  test('Down from the game\'s last row focuses the player\'s row after it, '
      'left and right change its value, Up gives the game its row back', () {
    _declare('ui_menuSettingsAudioDisplay');
    // Down on a row with a game's row after it stays the game's.
    expect(_press(_audioPage('subtitles'), UiKey.down).$1, isNull);
    final s = _audioPage('size');
    expect(_press(s, UiKey.up).$1, isNull);
    expect(_press(s, UiKey.left).$1, isNull);
    final (focus, kept) = _press(s, UiKey.down);
    expect(focus, [
      'menu',
      UiPlayerRows.item,
      'focus',
      'ui_menuSettingsAudioDisplay|speed',
    ]);
    expect(kept, isTrue);
    expect(UiPlayerRows.focused?.option, 'speed');
    expect(
      MenuLayout.of(UiScreenContext(s, (_) {}))!.settings().focus,
      'speed',
    );
    // The last row keeps the focus on Down.
    expect(_press(s, UiKey.down).$1?[2], 'stay');
    expect(_press(s, UiKey.right).$1?[2], 'step');
    expect(_value, 0.625);
    _press(s, UiKey.left);
    _press(s, UiKey.left);
    expect(_value, 0.375);
    // Press does nothing on a slider, and the game does not receive it.
    final (press, pressKept) = _press(s, UiKey.press);
    expect(press, [
      'menu',
      UiPlayerRows.item,
      'press',
      'ui_menuSettingsAudioDisplay|speed',
    ]);
    expect(pressKept, isTrue);
    expect(_press(s, UiKey.up).$1?[2], 'blur');
    expect(UiPlayerRows.focused, isNull);
    expect(MenuLayout.of(UiScreenContext(s, (_) {}))!.settings().focus, 'size');
    // The tab keys stay the tab bar's.
    expect(_press(s, UiKey.tabRight).$1?[2], 'tab');
  });

  test('a row between the game\'s rows passes Down on to the game, whose '
      'selection is still on the row before it', () {
    _declare('ui_menuSettingsAudioDisplay', after: 'master');
    final s = _audioPage('master');
    expect(_press(s, UiKey.down).$1?[2], 'focus');
    final (e, kept) = _press(s, UiKey.down);
    expect(e?[2], 'leave');
    expect(kept, isFalse);
    expect(UiPlayerRows.focused, isNull);
    // From Subtitles, Up comes back to the player's row.
    expect(_press(_audioPage('subtitles'), UiKey.up).$1?[2], 'focus');
  });

  test('on a page without the game\'s rows the player\'s first row has the '
      'focus and keeps it', () {
    _declare('ui_menuControls');
    final s = _controlsPage();
    final page = MenuLayout.of(UiScreenContext(s, (_) {}))!.settings();
    expect(page.focus, 'speed');
    expect(page.own, {'speed'});
    // The game's picture, the controls diagram, scales down under the row
    // to the list's bottom, and the panel gives it its room.
    final layout = MenuLayout.of(UiScreenContext(s, (_) {}))!;
    expect(layout.pictureScale, closeTo(642 / 778, 1e-9));
    expect(page.panel, isFalse);
    final audio = MenuLayout.of(UiScreenContext(_audioPage('size'), (_) {}))!;
    expect(audio.pictureScale, 1);
    expect(audio.settings().panel, isTrue);
    expect(_press(s, UiKey.up).$1?[2], 'stay');
    expect(_press(s, UiKey.down).$1?[2], 'stay');
    _press(s, UiKey.right);
    expect(_value, 0.625);
    expect(_press(s, UiKey.tabLeft).$1?[2], 'tab');
  });

  test('the pointer over the player\'s row gives the game a place under its '
      'hidden rows, and the game\'s rows after it keep their hidden rows', () {
    _declare('ui_menuSettingsAudioDisplay', after: 'master');
    final s = _audioPage('master');
    const view = Size(1920, 1080);
    final own = menuPointerMap(
      s,
      view,
      _share(UiSettingsLayout.rowRect(1, 0)),
    )!;
    // Under the lowest hidden row, Size at 1 unit above the centre.
    expect(own.dy, greaterThan(0.5 - 1 / _h + 0.4 / _h));
    // The third drawn row is the game's Subtitles.
    final subtitles = menuPointerMap(
      s,
      view,
      _share(UiSettingsLayout.rowRect(2, 0)),
    )!;
    expect(subtitles.dy, closeTo(0.5 - 2 / _h, 0.01));
    // The Controls page has no hidden rows. The row's place is the top
    // left corner of the view.
    _declare('ui_menuControls');
    final c = menuPointerMap(
      _controlsPage(),
      view,
      _share(UiSettingsLayout.rowRect(0, 0)),
    )!;
    expect(c.dx, lessThan(0.01));
    expect(c.dy, lessThan(0.01));
  });

  Future<UiKit> kit(WidgetTester tester) async {
    final root = seasonTwo();
    return root == null ? UiKit.empty() : loadKit(tester, root);
  }

  Widget layer(UiScreen s, UiKit kit) {
    final ui = UiReplica();
    ui.screens['menu'] = s;
    return UiLayer(
      ui: ui,
      kit: ValueNotifier(kit),
      screenOf: (s) => Offset.zero & s,
      post: (_) {},
    );
  }

  testWidgets('the row draws with the game\'s rows, the pointer focuses it '
      'and a click and a drag on its bar change its value', (tester) async {
    _declare('ui_menuSettingsAudioDisplay');
    final k = await kit(tester);
    await shoot(
      tester,
      k,
      'menu_player_row',
      layer(_audioPage('size'), k),
      size: const Size(1920, 1080),
    );
    final rows = tester.widgetList<UiSettingRow>(find.byType(UiSettingRow));
    expect(
      [for (final r in rows) r.setting.id],
      ['master', 'subtitles', 'size', 'speed'],
    );
    expect([for (final r in rows) r.own], [false, false, false, true]);
    final own = find.byWidgetPredicate(
      (w) => w is UiSettingRow && w.setting.id == 'speed',
    );
    final size = find.byWidgetPredicate(
      (w) => w is UiSettingRow && w.setting.id == 'size',
    );
    // The row is the next row down at the rows' pitch.
    expect(
      tester.getRect(own).top - tester.getRect(size).top,
      UiSettingsLayout.rowPitch,
    );
    expect(tester.getRect(own).left, tester.getRect(size).left);
    // The pointer over it gives it the focus, and off it the game's row.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getRect(own).centerLeft);
    await mouse.moveTo(tester.getRect(own).centerLeft + const Offset(40, 0));
    await tester.pump();
    expect(UiPlayerRows.focused?.option, 'speed');
    expect(tester.widget<UiSettingRow>(own).selected, isTrue);
    expect(tester.widget<UiSettingRow>(size).selected, isFalse);
    // The panel shows its description and the hint line its keys.
    expect(
      find.byWidgetPredicate(
        (w) => w is UiText && w.text == 'The speed of the tests.',
      ),
      findsOneWidget,
    );
    final line = tester.widget<UiHintLine>(find.byType(UiHintLine));
    expect(line.hints.first.label, 'Change');
    expect(line.hints.first.keys, [
      UiInput.key(LogicalKeyboardKey.arrowLeft.keyId),
      UiInput.key(LogicalKeyboardKey.arrowRight.keyId),
    ]);
    // A click at the bar's right end and a drag to its left end.
    final bar = tester.getRect(
      find.descendant(of: own, matching: find.byType(UiSliderBar)),
    );
    await tester.tapAt(Offset(bar.right - 4, bar.center.dy));
    await tester.pump();
    expect(_value, 1);
    await tester.timedDragFrom(
      Offset(bar.right - 4, bar.center.dy),
      Offset(-bar.width, 0),
      const Duration(milliseconds: 200),
    );
    await tester.pump();
    expect(_value, 0);
    await mouse.moveTo(Offset(bar.right + 400, 40));
    await tester.pump();
    expect(UiPlayerRows.focused, isNull);
    expect(tester.widget<UiSettingRow>(size).selected, isTrue);
  });

  for (final (dpr, physical) in [
    (1.25, const Size(1920, 1080)),
    (1.25, const Size(2400, 1350)),
    (1.5, const Size(2560, 1440)),
  ]) {
    testWidgets('the row lines up with the game\'s rows and the pointer map '
        'at a device pixel ratio of $dpr in ${physical.width.round()} by '
        '${physical.height.round()} pixels', (tester) async {
      _declare('ui_menuSettingsAudioDisplay', after: 'master');
      final k = await kit(tester);
      tester.view
        ..physicalSize = physical
        ..devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      final s = _audioPage('master');
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) => UiActiveInputScope(
            child: UiTheme(kit: k, child: layer(s, k)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final view = physical / dpr;
      final px = view.height / 1080;
      Rect row(String id) => tester.getRect(
        find.byWidgetPredicate((w) => w is UiSettingRow && w.setting.id == id),
      );
      final layout = MenuLayout.of(UiScreenContext(s, (_) {}))!;
      final pairs = layout.pairs();
      for (final (i, id) in ['master', 'speed', 'subtitles', 'size'].indexed) {
        final drawn = UiSettingsLayout.rowRect(i, 0);
        final r = row(id);
        // Each row is where the pointer map takes it to be, to a tenth of a
        // logical pixel.
        expect(r.top, closeTo(drawn.top * px, 0.1), reason: id);
        expect(r.left, closeTo(drawn.left * px, 0.1), reason: id);
        expect(r.height, closeTo(drawn.height * px, 0.1), reason: id);
        expect(pairs.any((p) => p.$1 == drawn), isTrue, reason: id);
      }
      // The pointer in the middle of the player's row reaches it and the
      // game's cursor goes under the hidden rows.
      final mid = row('speed').center;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: mid);
      await mouse.moveTo(mid + const Offset(1, 0));
      await tester.pump();
      expect(UiPlayerRows.focused?.option, 'speed');
      final q = menuPointerMap(
        s,
        view,
        Offset(mid.dx / view.width, mid.dy / view.height),
      )!;
      expect(q.dy, greaterThan(0.5 - 1 / _h + 0.4 / _h));
    });
  }
}
