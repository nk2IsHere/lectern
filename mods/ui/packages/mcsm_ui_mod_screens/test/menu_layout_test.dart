import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_layout.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_page.dart' show GameRowKind;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

/// The UI scenes' view: 10.795 units high, 16:9.
const _h = 10.795, _w = _h * 16 / 9;

/// Sets [item] of the screen `menu` at [x], [y] in UI units from the
/// view's centre, y up, with a box [w] by [h] about its place when [w] is
/// given, as the mirror binding gives an agent.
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

/// S2's pause menu, its settings page and its Audio/Display page as the
/// mirror gives them with Audio/Display shown, its second row selected.
UiModel _audioPage() {
  final m = UiModel()..open('menu');
  _item(m, 'ui_menuPause_header', more: {'text': 'Paused'}, shown: false);
  _item(m, 'ui_menuSettings_header', more: {'text': 'Settings'}, shown: false);
  for (final (i, (id, label)) in const [
    ('controls', 'Controls'),
    ('audioDisplay', 'Audio/Display'),
    ('gameplay', 'Gameplay'),
  ].indexed) {
    final y = 3.0 - i;
    _item(m, 'ui_menuSettings_${id}_button', y: y, w: 6.7, shown: false);
    _item(
      m,
      'ui_menuSettings_${id}_label',
      y: y,
      shown: false,
      more: {'text': label},
    );
  }
  const p = 'ui_menuSettingsAudioDisplay';
  _item(m, '${p}_header', y: 4.5, more: {'text': 'Audio/Display Settings'});
  _item(
    m,
    '${p}_master_button',
    y: 3,
    w: 11,
    more: {'uvV': 0.0, 'mesh': 'ui_listButton_wideBackground.d3dmesh'},
  );
  _item(m, '${p}_master_label', x: -3, y: 3, more: {'text': 'Volume : 7'});
  _item(m, '${p}_master_background', x: 2.5, y: 3, w: 5.4, h: 0.5);
  _item(m, '${p}_master_handle', x: 2.5, y: 3, w: 0.6, h: 0.6);
  _item(m, '${p}_subtitles_button', y: 2, w: 11, more: {'uvV': 0.25});
  _item(m, '${p}_subtitles_label', x: -3, y: 2, more: {'text': 'Subtitles'});
  _item(m, '${p}_subtitles_value', x: 2, y: 2, more: {'text': 'On'});
  _item(m, '${p}_subtitles_arrowLeft', x: 0, y: 2, w: 0.5, h: 0.5);
  _item(m, '${p}_subtitles_arrowRight', x: 4.6, y: 2, w: 0.5, h: 0.5);
  _item(m, '${p}_size_button', y: 1, w: 11, more: {'uvV': 0.0});
  _item(m, '${p}_size_label', x: -3, y: 1, more: {'text': 'Size'});
  _item(m, '${p}_size_value', x: 2, y: 1, more: {'text': 'Small'});
  _item(m, '${p}_size_arrowLeft', x: 0, y: 1, w: 0.5, h: 0.5);
  _item(m, '${p}_size_arrowRight', x: 4.6, y: 1, w: 0.5, h: 0.5);
  _item(m, '${p}_tooltipDisplay', y: -3.5, more: {'text': 'Shows the lines.'});
  _item(
    m,
    '${p}_legendButton_back',
    y: -4.5,
    w: 2.4,
    h: 0.56,
    more: {'text': 'Previous Menu'},
  );
  _item(
    m,
    'ui_menuPause_background',
    w: 19.6,
    h: 11,
    more: {'mesh': 'ui_menuPause_background.d3dmesh'},
  );
  return m;
}

/// S2's pause menu with its four buttons, Exit Game selected.
UiModel _pauseMenu() {
  final m = UiModel()..open('menu');
  _item(m, 'ui_menuPause_header', y: 4.2, more: {'text': 'Paused'});
  for (final (i, (id, label)) in const [
    ('resume', 'Resume'),
    ('settings', 'Settings'),
    ('mainMenu', 'Main Menu'),
    ('exitGame', 'Exit Game'),
  ].indexed) {
    final y = 2.0 - i;
    _item(
      m,
      'ui_menuPause_${id}_button',
      y: y,
      w: 6.7,
      more: {'uvV': id == 'exitGame' ? 0.25 : 0.0},
    );
    _item(m, 'ui_menuPause_${id}_label', y: y, more: {'text': label});
  }
  _item(
    m,
    'ui_menuPause_background',
    w: 19.6,
    h: 11,
    more: {'mesh': 'ui_menuPause_background.d3dmesh'},
  );
  return m;
}

/// Shares of the view of [r]'s centre.
Offset _share(Rect r) => Offset(r.center.dx / 1920, r.center.dy / 1080);

/// S1's popup of the pause menu's Main Menu over the pause menu, its OK
/// button selected [LOCAL ep101 UI_Popup, the s1pop route at 36 s].
UiModel _menuPopup([String message = 'Are you sure?']) {
  final m = UiModel()..open('menu');
  m.set('menu', 'scene', 'season', 's1');
  _item(m, 'ui_menuPause_header_header', y: 4.2, more: {'text': 'Paused'});
  _item(m, 'ui_menuPause_resume_button', y: 3.5, w: 7, h: 0.8);
  _item(m, 'ui_menuPause_resume_label', y: 3.5, more: {'text': 'Resume'});
  _item(m, 'ui_popup_window', w: 9.6, h: 5.6);
  _item(m, 'ui_popup_header', x: -3.8, y: 2.1, more: {'text': 'Main Menu'});
  _item(m, 'ui_popup_message', x: -3.8, y: 1.7, more: {'text': message});
  for (final (i, y, label) in [(1, -0.74, 'OK'), (2, -1.77, 'Cancel')]) {
    _item(m, 'ui_popup_button${i}_button', y: y, w: 6.95, h: 0.8);
    _item(
      m,
      'ui_popup_button${i}_label',
      y: y,
      more: {
        'text': label,
        'textColor': (i == 1 ? 0xFFFFFF00 : 0xFFDEDEE0).toDouble(),
      },
    );
  }
  return m;
}

/// [m] with S2's Resolution row under the Audio/Display page's rows, a
/// slider whose value is a resolution [LOCAL S2 Menu_Options.lua].
UiModel _withResolution(UiModel m) {
  const p = 'ui_menuSettingsAudioDisplay';
  _item(m, '${p}_resolution_button', y: 0, w: 11, more: {'uvV': 0.0});
  _item(
    m,
    '${p}_resolution_label',
    x: -3,
    y: 0,
    more: {'text': 'Resolution : 3600x2025'},
  );
  _item(m, '${p}_resolution_background', x: 2.5, y: 0, w: 5.4, h: 0.5);
  _item(m, '${p}_resolution_handle', x: 5, y: 0, w: 0.6, h: 0.6);
  return m;
}

/// The game passing through its settings page in a tab switch: the
/// settings page's buttons shown with its header, no page's rows.
UiModel _settingsPage() {
  final m = UiModel()..open('menu');
  _item(m, 'ui_menuPause_header', more: {'text': 'Paused'}, shown: false);
  _item(m, 'ui_menuSettings_header', y: 4.5, more: {'text': 'Settings'});
  for (final (i, (id, label)) in const [
    ('controls', 'Controls'),
    ('audioDisplay', 'Audio/Display'),
    ('gameplay', 'Gameplay'),
  ].indexed) {
    final y = 3.0 - i;
    _item(m, 'ui_menuSettings_${id}_button', y: y, w: 6.7, more: {'uvV': 0.0});
    _item(m, 'ui_menuSettings_${id}_label', y: y, more: {'text': label});
  }
  return m;
}

/// S1's Audio/Video page as the mirror gives it: a slider row without a
/// button, its label a text, its bar without height in its extents and
/// its handle at three quarters, the label in the select chore's yellow
/// [LOCAL S1 UI_ListSlider.lua, ui_listSlider_select].
UiModel _seasonOneSliders({bool selected = true}) {
  final m = UiModel()..open('menu');
  m.set('menu', 'scene', 'season', 's1');
  _item(
    m,
    'ui_menuPause_header_header',
    more: {'text': 'Paused'},
    shown: false,
  );
  _item(
    m,
    'ui_menu_options_header_header',
    shown: false,
    more: {'text': 'Settings'},
  );
  _item(
    m,
    'ui_menuAV_header_header',
    y: 4.5,
    more: {'text': 'Audio/Video Settings'},
  );
  const p = 'ui_menuAV';
  _item(
    m,
    '${p}_master_label',
    y: 3,
    w: 0.96,
    h: 0.96,
    more: {
      'text': 'Master Volume : 10',
      'textColor': (selected ? 0xFFFFFF99 : 0xFFDFDFDF).toDouble(),
    },
  );
  _item(m, '${p}_master_background', y: 3, w: 5.12, h: 0);
  _item(m, '${p}_master_handle', x: 1.155, y: 3, w: 0.5, h: 0.7);
  return m;
}

/// The model of [m] in a new replica's screen context, posting to [post].
UiScreenContext _context(UiModel m, [void Function(UiEvent)? post]) {
  final ui = UiReplica()..apply(m.takeDelta()!);
  return UiScreenContext(ui.screens['menu']!, post ?? (_) {});
}

void main() {
  registerUiModScreens();
  setUp(MenuLayout.endSwitch);

  test('S1\'s slider row is selected by its label\'s colour and its drawn '
      'bar sends the cursor to the hidden bar at its handle\'s height', () {
    final layout = MenuLayout.of(_context(_seasonOneSliders()))!;
    final row = layout.page.rows.single;
    expect(row.hit, 'ui_menuAV_master_label');
    expect(row.kind, GameRowKind.slider);
    expect(row.value, '10');
    expect(row.selected, isTrue);
    expect(row.amount, closeTo(0.75, 0.01));
    final off = MenuLayout.of(_context(_seasonOneSliders(selected: false)))!;
    expect(off.page.rows.single.selected, isFalse);
    // The drawn bar's middle goes to the hidden bar's middle at the
    // handle's height, inside the handle's rows of pixels.
    final pairs = layout.pairs();
    final (_, hidden) = pairs.first;
    expect(hidden.height, greaterThan(0));
    expect(hidden.center.dy, closeTo(1080 * (0.5 - 3 / _h), 1));
  });

  test('the page, its tabs and rows come from the hidden menu', () {
    final ui = UiReplica()..apply(_audioPage().takeDelta()!);
    final c = UiScreenContext(ui.screens['menu']!, (_) {});
    final layout = MenuLayout.of(c)!;
    expect(layout.page.prefix, 'ui_menuSettingsAudioDisplay');
    expect(layout.path, ['Paused', 'Settings', 'Audio/Display Settings']);
    expect(
      [for (final t in layout.tabs) t.$1],
      ['controls', 'audioDisplay', 'gameplay'],
    );
    expect(layout.tab, 1);
    final rows = layout.page.rows;
    expect([for (final r in rows) r.id], ['master', 'subtitles', 'size']);
    expect(rows[0].label, 'Volume');
    expect(rows[0].value, '7');
    expect(rows[0].amount, closeTo(0.5, 0.01));
    expect(layout.page.selected, 'subtitles');
    expect(layout.page.tooltip, 'Shows the lines.');
    // A tab switch is the page's way back, then the tab's command.
    expect(layout.switchTo(2), 'Options_ExitSettings|Menu_Gameplay');
    expect(layout.switchTo(1), isNull);
    final e = menuKeyMap(ui.screens['menu']!, UiKey.tabRight)!;
    expect(e.toJson(), [
      'menu',
      'gameplay',
      'tab',
      'Options_ExitSettings|Menu_Gameplay',
    ]);
  });

  testWidgets('the pause menu shows the Developer entry under its buttons '
      'while the developer options are on; Down from the last button gives '
      'it the focus and a press opens the page', (tester) async {
    addTearDown(() {
      UiDeveloperEntry.shown = false;
      UiDeveloperEntry.focused = false;
      UiDeveloperEntry.open = null;
      UiActiveInput.use(pad: false);
    });
    final ui = UiReplica()..apply(_pauseMenu().takeDelta()!);
    final screen = ui.screens['menu']!;
    // With the options off the keys are the game's.
    expect(menuKeyMap(screen, UiKey.down), isNull);
    UiDeveloperEntry.shown = true;
    List<Object?>? key(UiKey k) => menuKeyMap(screen, k)?.toJson();
    expect(key(UiKey.up), isNull);
    expect(key(UiKey.down), ['menu', 'developer', 'focus']);
    UiDeveloperEntry.focused = true;
    expect(key(UiKey.down), ['menu', 'developer', 'stay']);
    expect(key(UiKey.press), ['menu', 'developer', 'open']);
    expect(key(UiKey.up), ['menu', 'developer', 'blur']);
    // The tab keys stay the game's on the pause menu.
    expect(key(UiKey.tabRight), isNull);
    // Over the entry the game's cursor goes under its hidden buttons.
    const view = Size(1920, 1080);
    const b = UiSkin.listButtonSize;
    final entry = Rect.fromLTWH(135, 190 + 4 * b.height, b.width, b.height);
    final q = menuPointerMap(screen, view, _share(entry))!;
    expect(q.dy, greaterThan(0.5 + 1.0 / _h));
    final root = seasonTwo();
    final kit = root == null
        ? UiKit.empty()
        : (await tester.runAsync(
            () async => UiKit(
              await UiAssets.load(
                root,
                textures: [
                  ...UiSkin.textures,
                  ...uiPadGlyphTextures,
                  ...playTextures,
                ],
                fallbacks: ['../../s2'],
              ),
            ),
          ))!;
    var opened = 0;
    UiDeveloperEntry.open = () => opened++;
    // A pad plays, and the hint line shows its buttons.
    UiActiveInput.use(pad: true);
    await shoot(
      tester,
      kit,
      'menu_pause_developer',
      UiLayer(
        ui: ui,
        kit: ValueNotifier(kit),
        screenOf: (s) => Offset.zero & s,
        post: (_) {},
      ),
      size: view,
    );
    final drawn = find.byWidgetPredicate(
      (w) => w is UiListButtonLook && w.label == UiDeveloperEntry.label,
    );
    expect(tester.widget<UiListButtonLook>(drawn).selected, isTrue);
    expect(find.byType(UiHintGlyph), findsNWidgets(2));
    expect(
      find.byWidgetPredicate((w) => w is UiText && w.text == 'Enter'),
      findsNothing,
    );
    await tester.tap(drawn);
    expect(opened, 1);
  });

  test('a drawn row and its value take the cursor into the hidden agents', () {
    final ui = UiReplica()..apply(_audioPage().takeDelta()!);
    const view = Size(1920, 1080);
    final screen = ui.screens['menu']!;
    // The second row's label: the hidden subtitles button.
    final row = UiSettingsLayout.rowRect(1, 0);
    final onLabel = Offset((row.left + 100) / 1920, row.center.dy / 1080);
    final q = menuPointerMap(screen, view, onLabel)!;
    expect(q.dy, closeTo(0.5 - 2 / _h, 0.01));
    // Its checkbox: the hidden right arrow, which steps the toggle.
    final box = Rect.fromLTWH(
      UiSettingsLayout.left + UiSettingsLayout.valueLeft,
      row.top,
      44,
      row.height,
    );
    final a = menuPointerMap(screen, view, _share(box))!;
    expect(a.dx, closeTo(0.5 + 4.6 / _w, 0.02));
    // The cycle's left chevron of the third row: the hidden left arrow.
    final row3 = UiSettingsLayout.rowRect(2, 0);
    final left = Rect.fromLTWH(
      UiSettingsLayout.left + UiSettingsLayout.valueLeft,
      row3.top,
      UiCycleBox.end,
      row3.height,
    );
    final l = menuPointerMap(screen, view, _share(left))!;
    expect(l.dx, closeTo(0.5, 0.02));
    expect(l.dy, closeTo(0.5 - 1 / _h, 0.01));
  });

  testWidgets('the screen draws the page in the settings layout', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null
        ? UiKit.empty()
        : (await tester.runAsync(
            () async => UiKit(
              await UiAssets.load(
                root,
                textures: [...UiSkin.textures, ...playTextures],
              ),
            ),
          ))!;
    final ui = UiReplica()..apply(_audioPage().takeDelta()!);
    final posted = <UiEvent>[];
    await shoot(
      tester,
      kit,
      'menu_in_play',
      UiLayer(
        ui: ui,
        kit: ValueNotifier(kit),
        screenOf: (s) => Offset.zero & s,
        post: posted.add,
      ),
      size: const Size(1920, 1080),
    );
    expect(find.byType(UiSettingsScreen), findsOneWidget);
    // A click on a tab runs the game's commands for it.
    await tester.tap(
      find.byWidgetPredicate((w) => w is UiText && w.text == 'Gameplay'),
    );
    await tester.pump();
    expect(posted.single.toJson().last, 'Options_ExitSettings|Menu_Gameplay');
  });

  test('a tab switch keeps the page before, with the tab on its way '
      'marked, until the next page shows its rows; the game steps faster '
      'meanwhile', () {
    final before = MenuLayout.of(_context(_audioPage()))!;
    expect(before.settings().tab, 1);
    final e = before.tabEvent(2)!;
    expect(e.toJson().last, 'Options_ExitSettings|Menu_Gameplay');
    expect(menuSwitching(_context(_audioPage()).screen), isTrue);
    // The game passes through its settings page.
    final through = MenuLayout.of(_context(_settingsPage()))!.settings();
    expect(through.tab, 1);
    expect(through.marked, 2);
    expect(
      [for (final r in through.shown!.rows) r.id],
      ['master', 'subtitles', 'size'],
    );
    // Between two pages no page shows its header: the page before stays.
    final between = MenuLayout.keptPage!;
    expect(between.tab, 1);
    expect(between.marked, 2);
    // The next page with its rows ends the switch.
    final next = UiModel()..open('menu');
    _item(
      next,
      'ui_menuSettings_header',
      more: {'text': 'Settings'},
      shown: false,
    );
    for (final (i, (id, label)) in const [
      ('controls', 'Controls'),
      ('audioDisplay', 'Audio/Display'),
      ('gameplay', 'Gameplay'),
    ].indexed) {
      _item(
        next,
        'ui_menuSettings_${id}_button',
        y: 3.0 - i,
        w: 6.7,
        shown: false,
      );
      _item(
        next,
        'ui_menuSettings_${id}_label',
        y: 3.0 - i,
        shown: false,
        more: {'text': label},
      );
    }
    const g = 'ui_menuSettingsGameplay';
    _item(next, '${g}_header', y: 4.5, more: {'text': 'Gameplay'});
    _item(next, '${g}_hints_button', y: 3, w: 11, more: {'uvV': 0.25});
    _item(next, '${g}_hints_label', x: -3, y: 3, more: {'text': 'Hints'});
    _item(next, '${g}_hints_value', x: 2, y: 3, more: {'text': 'On'});
    final shown = MenuLayout.of(_context(next))!.settings();
    expect(shown.tab, 2);
    expect(shown.marked, 2);
    expect(shown.shown!.rows.single.id, 'hints');
    expect(MenuLayout.switching, isFalse);
    expect(MenuLayout.keptPage, isNull);
  });

  testWidgets('a slider whose value is no number draws as a box with '
      'arrows that steps the game\'s slider', (tester) async {
    final posted = <UiEvent>[];
    final ui = UiReplica()..apply(_withResolution(_audioPage()).takeDelta()!);
    final c = UiScreenContext(ui.screens['menu']!, posted.add);
    final rows = MenuLayout.of(c)!.settings().shown!.rows;
    final res = rows.last as UiSettingCycle;
    expect(res.value, '3600x2025');
    expect(res.ownClicks, isTrue);
    expect(rows.first, isA<UiSettingSlider>());
    // The box takes the cursor to the hidden row's label, left of its bar.
    final row = UiSettingsLayout.rowRect(3, 0);
    final box = Rect.fromLTWH(
      UiSettingsLayout.left + UiSettingsLayout.valueLeft,
      row.top,
      UiCycleBox.end,
      row.height,
    );
    final q = menuPointerMap(
      ui.screens['menu']!,
      const Size(1920, 1080),
      _share(box),
    )!;
    expect(q.dx, lessThan(0.5 - 2 / _w));
    await shoot(
      tester,
      UiKit.empty(),
      'menu_resolution',
      UiLayer(
        ui: ui,
        kit: ValueNotifier(UiKit.empty()),
        screenOf: (s) => Offset.zero & s,
        post: posted.add,
      ),
      size: const Size(1920, 1080),
    );
    final r = tester.getRect(find.byType(UiCycleBox).last);
    await tester.tapAt(Offset(r.right - 10, r.center.dy));
    await tester.pump();
    await tester.tapAt(Offset(r.left + 10, r.center.dy));
    await tester.pump();
    expect(
      [for (final e in posted) e.toJson()],
      [
        [
          'menu',
          'resolution',
          'step',
          'ui_menuSettingsAudioDisplay_resolution:1',
        ],
        [
          'menu',
          'resolution',
          'step',
          'ui_menuSettingsAudioDisplay_resolution:-1',
        ],
      ],
    );
  });

  for (final (name, message) in [
    ('popup_in_play', 'Are you sure?'),
    (
      'popup_in_play_two_lines',
      'Are you sure you want return to the Main Menu? All unsaved progress '
          'will be lost!',
    ),
  ]) {
    testWidgets("S1's popup draws in the popup look ($name)", (tester) async {
      final root = seasonTwo();
      final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
      final ui = UiReplica()..apply(_menuPopup(message).takeDelta()!);
      await shoot(
        tester,
        kit,
        name,
        UiLayer(
          ui: ui,
          kit: ValueNotifier(kit),
          screenOf: (s) => Offset.zero & s,
          post: (_) {},
        ),
        size: const Size(1920, 1080),
      );
      final looks = tester
          .widgetList<UiPopupButtonLook>(find.byType(UiPopupButtonLook))
          .toList();
      expect([for (final b in looks) b.label], ['OK', 'Cancel']);
      expect([for (final b in looks) b.selected], [true, false]);
      // The buttons are the menus' height, not S1's popup buttons.
      final ok = tester.getRect(find.byWidget(looks.first));
      expect(ok.height, closeTo(90, 1));
      expect(ok.width, closeTo(512, 1));
      // The drawn Cancel takes the cursor into S1's hidden Cancel.
      final cancel = tester.getRect(find.byWidget(looks.last));
      final q = menuPointerMap(
        ui.screens['menu']!,
        const Size(1920, 1080),
        Offset(cancel.center.dx / 1920, cancel.center.dy / 1080),
      )!;
      expect(q.dy, closeTo(0.5 + 1.77 / _h, 0.01));
      // The game's cursor does not draw over the popup.
      expect(UiPlatformPointer.shown([('ui', ui)]), isTrue);
      // The window holds its content with even padding over the header
      // and under the last button, and one step over the buttons.
      final window = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is UiSliceBox && w.slice == UiSkin.popupWindow,
        ),
      );
      Rect text(String t) => tester.getRect(
        find.byWidgetPredicate((w) => w is UiText && w.text == t),
      );
      expect(window.bottom - cancel.bottom, closeTo(45, 1));
      expect(text('Main Menu').top - window.top, closeTo(45, 1));
      expect(ok.top - text(message).bottom, closeTo(40, 1));
    });
  }
}
