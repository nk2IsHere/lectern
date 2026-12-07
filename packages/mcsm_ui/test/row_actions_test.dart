import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

/// A list of saves whose rows delete a save or its playthrough after the
/// popup's question, as the menu's Save Files does.
class _Saves extends StatefulWidget {
  const _Saves();

  @override
  State<_Saves> createState() => _SavesState();
}

class _SavesState extends State<_Saves> {
  final saves = ['a1', 'a2', 'b1', 'b2'];
  final ran = <String>[];
  ({String header, VoidCallback ok})? asking;

  void _ask(String header, VoidCallback ok) =>
      setState(() => asking = (header: header, ok: ok));

  @override
  Widget build(BuildContext context) => UiView(
    background: const ColoredBox(color: Color(0xFF203040)),
    child: Stack(
      children: [
        UiSettingsScreen(
          UiSettingsPage(
            path: const ['Main Menu', 'Save Files'],
            tab: 0,
            onTab: (_) {},
            onBack: () {},
            tabs: [
              UiSettingsTab('saves', 'Season One', [
                for (final s in saves)
                  UiSettingButton(
                    s,
                    'Episode ${s[1]}',
                    action: '2026-11-30 21:0${s[1]}',
                    plain: true,
                    onPressed: () => ran.add('load $s'),
                    description: 'Playthrough ${s[0]}',
                    actions: [
                      UiRowAction(
                        'Delete Save',
                        () => _ask('save $s', () => saves.remove(s)),
                        deletes: true,
                      ),
                      UiRowAction(
                        'Delete Playthrough ${s[0]}',
                        () => _ask(
                          'slot ${s[0]}',
                          () => saves.removeWhere((x) => x[0] == s[0]),
                        ),
                        deletes: true,
                      ),
                    ],
                  ),
              ]),
            ],
          ),
        ),
        if (asking case final a?)
          Positioned.fill(
            child: FocusScope(
              autofocus: true,
              child: UiPopup(
                header: a.header,
                message: 'Are you sure?',
                buttons: [
                  UiPopupButton(
                    'Cancel',
                    () => setState(() {
                      ran.add('cancel ${a.header}');
                      asking = null;
                    }),
                  ),
                  UiPopupButton(
                    'OK',
                    () => setState(() {
                      ran.add('ok ${a.header}');
                      asking = null;
                      a.ok();
                    }),
                  ),
                ],
                onBack: () => setState(() => asking = null),
              ),
            ),
          ),
      ],
    ),
  );
}

Finder _text(String t) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == t);

String? _panel(WidgetTester tester) =>
    tester.widget<UiSettingPanel>(find.byType(UiSettingPanel)).setting?.id;

void main() {
  testWidgets('a row\'s second actions run by Delete, Shift with Delete, a '
      'pad\'s Y and X and the panel\'s buttons, each behind the popup', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    await shoot(tester, kit, 'row_actions_panel', const _Saves());
    final h = tester.state<_SavesState>(find.byType(_Saves));
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(_panel(tester), 'a1');
    // The panel's button and the hint line.
    expect(_text('Delete Save'), findsNWidgets(2));
    expect(_text('Delete Playthrough a'), findsOneWidget);
    // Delete asks, with the focus on Cancel. Enter cancels.
    await key(LogicalKeyboardKey.delete);
    expect(h.asking?.header, 'save a1');
    await shootAgain(tester, 'row_actions_popup');
    expect(Focus.of(tester.element(_text('Cancel'))).hasFocus, isTrue);
    await key(LogicalKeyboardKey.enter);
    expect(h.ran.last, 'cancel save a1');
    expect(h.saves, hasLength(4));
    // Down to OK and Enter deletes. The next row takes the focus.
    await key(LogicalKeyboardKey.delete);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(h.saves, ['a2', 'b1', 'b2']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_panel(tester), 'a2');
    expect(Focus.of(tester.element(_text('Episode 2').first)).hasFocus, isTrue);
    // Shift with Delete asks for the playthrough.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await key(LogicalKeyboardKey.delete);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(h.asking?.header, 'slot a');
    await key(LogicalKeyboardKey.escape);
    expect(h.asking, isNull);
    // A pad's Y and X.
    final pad = UiPadNavigator();
    const frame = Duration(milliseconds: 16);
    pad
      ..update(const UiPadButtons(raw: 1 << UiPadNavigator.padY), frame)
      ..update(const UiPadButtons(), frame);
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.asking?.header, 'save a2');
    await key(LogicalKeyboardKey.escape);
    pad
      ..update(const UiPadButtons(raw: 1 << UiPadNavigator.padX), frame)
      ..update(const UiPadButtons(), frame);
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.asking?.header, 'slot a');
    // The popup's OK by the mouse deletes the playthrough.
    await tester.tap(_text('OK'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(h.saves, ['b1', 'b2']);
    expect(_panel(tester), 'b1');
    // The panel's button by the mouse, which leaves the focus on the row.
    await tester.pump(const Duration(milliseconds: 600));
    final button = tester.getCenter(
      find.descendant(
        of: find.byType(UiSettingPanel),
        matching: _text('Delete Save'),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: button);
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.down(button);
    await tester.pump(const Duration(milliseconds: 50));
    await shootAgain(tester, 'row_actions_panel_pressed');
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.asking?.header, 'save b1');
    await mouse.removePointer();
    expect(h.ran.where((r) => r.startsWith('load')), isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('the actions that delete take Delete, the others F and G', () {
    void none() {}
    final mixed = [
      UiRowAction('Continue', none),
      UiRowAction('Delete Save', none, deletes: true),
      UiRowAction('Show Log', none),
      UiRowAction('Delete Playthrough', none, deletes: true),
    ];
    expect(uiRowActionKeys(mixed, 0), [LogicalKeyboardKey.keyF]);
    expect(uiRowActionKeys(mixed, 1), [LogicalKeyboardKey.delete]);
    expect(uiRowActionKeys(mixed, 2), [LogicalKeyboardKey.keyG]);
    expect(uiRowActionKeys(mixed, 3), [
      LogicalKeyboardKey.shift,
      LogicalKeyboardKey.delete,
    ]);
  });

  testWidgets('F and G run the actions that do not delete, Delete none', (
    tester,
  ) async {
    final ran = <String>[];
    addTearDown(tester.view.reset);
    await shoot(
      tester,
      UiKit.empty(),
      'row_actions_keys',
      UiView(
        background: const ColoredBox(color: Color(0xFF203040)),
        child: UiSettingsScreen(
          UiSettingsPage(
            path: const ['Game Setup'],
            tab: 0,
            onTab: (_) {},
            onBack: () {},
            tabs: [
              UiSettingsTab('conversion', 'Conversion', [
                UiSettingButton(
                  'ep201',
                  'Episode 1',
                  action: 'Stopped',
                  plain: true,
                  onPressed: () => ran.add('press'),
                  actions: [
                    UiRowAction('Continue', () => ran.add('continue')),
                    UiRowAction('Show Log', () => ran.add('log')),
                  ],
                ),
              ]),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    for (final k in [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyG,
    ]) {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ran, ['continue', 'log']);
  });
}
