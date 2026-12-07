import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_inputs.dart';
import 'package:mcsm_ui_mod_screens/src/play/menu_layout.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

/// The UI scenes' view height in units.
const _h = 10.795;

/// The codes that S1's and S2's input maps bind to the pause menu's
/// press, way back and step, as the menu module's bindings give them
/// [LOCAL ep101 and ep201 WidgetInputHandler.imap, UI.imap].
const _s1 = {
  'press': '816,512',
  'back': '513,27,519',
  'sides': '37,527,1541,39,526,1542',
};
const _s2 = {
  'press': '816,512,32,13',
  'back': '513,27,519,146,1537',
  'sides': '37,527,1541,39,526,1542',
};

void _item(UiModel m, String item, {double y = 0, double? w, Map? more}) {
  final values = <String, Object>{
    'shown': true,
    'alpha': 1.0,
    'priority': 100.0,
    'x': 0.5,
    'y': 0.5 - y / _h,
    'sx': 1 / _h,
    'sy': 1 / _h,
    if (w != null) ...{'bx0': -w / 2, 'bx1': w / 2, 'by0': -0.4, 'by1': 0.4},
    ...?more?.cast<String, Object>(),
  };
  for (final MapEntry(:key, :value) in values.entries) {
    m.set('menu', item, key, value);
  }
}

/// S1's pause menu with Main Menu selected and the inputs [inputs] of the
/// game's maps, none when null.
UiReplica _pauseMenu(Map<String, String>? inputs) {
  final m = UiModel()..open('menu');
  m.set('menu', 'scene', 'season', 's1');
  _item(m, 'ui_menuPause_header_header', y: 4.2, more: {'text': 'Paused'});
  for (final (i, (id, label)) in const [
    ('resume', 'Resume Game'),
    ('settings', 'Settings'),
    ('ui_buttonMain', 'Main Menu'),
    ('exit', 'Exit Game'),
  ].indexed) {
    final y = 2.0 - i;
    _item(
      m,
      'ui_menuPause_${id}_button',
      y: y,
      w: 6.7,
      more: {'uvV': id == 'ui_buttonMain' ? 0.25 : 0.0},
    );
    _item(m, 'ui_menuPause_${id}_label', y: y, more: {'text': label});
  }
  _item(
    m,
    'ui_menuPause_background',
    w: 19.6,
    more: {'mesh': 'ui_menu_pause_background.d3dmesh'},
  );
  for (final MapEntry(:key, :value) in (inputs ?? const {}).entries) {
    m.set('menu', 'inputs', key, value);
  }
  return UiReplica()..apply(m.takeDelta()!);
}

UiInput _key(LogicalKeyboardKey k) => UiInput.key(k.keyId);

void main() {
  registerUiModScreens();
  tearDown(() {
    UiActiveInput.use(pad: false);
    UiDeveloperEntry.shown = false;
    UiDeveloperEntry.focused = false;
  });

  test("the game's input codes are the keys, clicks and buttons", () {
    expect(gameInputOfCode(0x0d), _key(LogicalKeyboardKey.enter));
    expect(gameInputOfCode(0x1b), _key(LogicalKeyboardKey.escape));
    expect(gameInputOfCode(0x20), _key(LogicalKeyboardKey.space));
    expect(gameInputOfCode(0x57), _key(LogicalKeyboardKey.keyW));
    expect(gameInputOfCode(0x25), _key(LogicalKeyboardKey.arrowLeft));
    expect(gameInputOfCode(0x71), _key(LogicalKeyboardKey.f2));
    expect(gameInputOfCode(0x330), const UiInput.mouse(1));
    expect(gameInputOfCode(0x331), const UiInput.mouse(2));
    expect(gameInputOfCode(0x200), const UiInput.pad(0));
    expect(gameInputOfCode(0x201), const UiInput.pad(1));
    expect(gameInputOfCode(0x207), const UiInput.pad(7));
    expect(gameInputOfCode(0x209), const UiInput.pad(UiInput.padRightTrigger));
    expect(gameInputOfCode(0x20e), const UiInput.pad(13));
    expect(gameInputOfCode(0x20f), const UiInput.pad(12));
    // Swipes and the sticks have no input of the hints.
    expect(gameInputOfCode(0x605), isNull);
    expect(gameInputOfCode(0x400), isNull);
    expect(gameInputsOf(''), isEmpty);
    expect(gameInputsOf('816,512'), [
      const UiInput.mouse(1),
      const UiInput.pad(0),
    ]);
  });

  /// The inputs of the hint line's glyphs and its labels, in their order.
  (List<UiInput>, List<String>) hintsOf(WidgetTester tester) {
    final line = tester.widget<UiHintLine>(find.byType(UiHintLine));
    final pad = UiActiveInput.pad;
    return (
      [for (final h in line.hints) ...(pad ? h.pad : h.keys)],
      [
        for (final h in line.hints)
          if ((pad ? h.pad : h.keys).isNotEmpty) h.label,
      ],
    );
  }

  Future<void> show(
    WidgetTester tester,
    UiReplica ui,
    String name, {
    required bool pad,
  }) async {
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
    UiActiveInput.use(pad: pad);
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
  }

  testWidgets("S1's pause menu selects with the click on the keys, as its "
      'maps bind no key to the press, and with A on a pad', (tester) async {
    final ui = _pauseMenu(_s1);
    await show(tester, ui, 'menu_hint_s1_keys', pad: false);
    expect(hintsOf(tester).$1, [
      const UiInput.mouse(1),
      _key(LogicalKeyboardKey.escape),
    ]);
    expect(hintsOf(tester).$2, ['Select', 'Back']);
    await show(tester, ui, 'menu_hint_s1_pad', pad: true);
    expect(hintsOf(tester).$1, [const UiInput.pad(0), const UiInput.pad(1)]);
    expect(hintsOf(tester).$2, ['Select', 'Back']);
  });

  testWidgets("S2's pause menu selects with Enter, which its maps bind", (
    tester,
  ) async {
    await show(tester, _pauseMenu(_s2), 'menu_hint_s2_keys', pad: false);
    expect(hintsOf(tester).$1, [
      _key(LogicalKeyboardKey.enter),
      _key(LogicalKeyboardKey.escape),
    ]);
  });

  testWidgets('a menu without the inputs of the maps keeps the own hints, '
      "and the Developer entry, the player's own, takes Enter", (tester) async {
    await show(tester, _pauseMenu(null), 'menu_hint_none', pad: false);
    expect(hintsOf(tester).$1.first, _key(LogicalKeyboardKey.enter));
    UiDeveloperEntry.shown = true;
    UiDeveloperEntry.focused = true;
    await show(tester, _pauseMenu(_s1), 'menu_hint_developer', pad: false);
    expect(hintsOf(tester).$1.first, _key(LogicalKeyboardKey.enter));
  });

  test("the settings pages in play take the hints' inputs from the maps", () {
    final m = UiModel()..open('menu');
    _item(m, 'ui_menuPause_header_header', more: {'text': 'Paused'});
    m.set('menu', 'ui_menuPause_header_header', 'shown', false);
    _item(m, 'ui_menu_options_header_header', more: {'text': 'Settings'});
    for (final MapEntry(:key, :value) in _s1.entries) {
      m.set('menu', 'inputs', key, value);
    }
    final ui = UiReplica()..apply(m.takeDelta()!);
    final layout = MenuLayout.of(UiScreenContext(ui.screens['menu']!, (_) {}))!;
    final acting = layout.settings().acting!;
    final toggle = acting.filter(
      uiSettingsHints(
        UiSettingCheck(
          'subtitles',
          'Subtitles',
          value: true,
          onChanged: (_) {},
        ),
        tabs: true,
      ),
    );
    expect([for (final h in toggle) h.label], ['Toggle', 'Back', 'Tabs']);
    expect(toggle[0].keys, [const UiInput.mouse(1)]);
    expect(toggle[0].pad, [const UiInput.pad(0)]);
    // The tabs are the player's own keys.
    expect(toggle[2].keys, hasLength(2));
    final slider = acting.filter(
      uiSettingsHints(
        UiSettingSlider('volume', 'Volume', value: 0.5, onChanged: (_) {}),
        tabs: false,
      ),
    );
    expect(slider[0].label, 'Change');
    expect(slider[0].keys, hasLength(2));
    expect(slider[0].pad, [const UiInput.pad(UiInput.padDpadSides)]);
  });
}
