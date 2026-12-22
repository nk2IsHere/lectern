import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// A check whose row opens a page, such as a mod's.
void main() {
  Future<void> pump(WidgetTester tester, List<UiSetting> rows) =>
      tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) => UiActiveInputScope(
            child: UiTheme(
              kit: UiKit.empty(),
              child: UiView(
                child: UiSettingsScreen(
                  UiSettingsPage(
                    path: const ['Settings'],
                    tabs: [UiSettingsTab('mods', 'Mods', rows)],
                    tab: 0,
                    onTab: (_) {},
                    onBack: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('a press opens, the sides and the box switch', (tester) async {
    final done = <String>[];
    UiSettingCheck row({bool switchable = true}) => UiSettingCheck(
      'mod',
      'A Mod',
      value: true,
      onChanged: (v) => done.add('$v'),
      onOpen: () => done.add('open'),
      switchable: switchable,
    );
    await pump(tester, [row()]);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.tap(find.byType(UiCheckBox));
    await tester.tap(
      find.byWidgetPredicate((w) => w is UiText && w.text == 'A Mod').first,
    );
    expect(done, ['open', 'false', 'false', 'open']);

    done.clear();
    await pump(tester, [row(switchable: false)]);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.tap(find.byType(UiCheckBox));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(done, ['open']);
  });

  testWidgets('a mouse on the box switches and opens no page', (tester) async {
    final done = <String>[];
    await pump(tester, [
      UiSettingButton('add', 'Add', action: 'Add', onPressed: () {}),
      UiSettingCheck(
        'mod',
        'A Mod',
        value: true,
        onChanged: (v) => done.add('$v'),
        onOpen: () => done.add('open'),
      ),
    ]);
    await tester.pump();
    final box = tester.getCenter(find.byType(UiCheckBox));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: box + const Offset(0, 200));
    await mouse.moveTo(box);
    await tester.pump(const Duration(milliseconds: 100));
    // The frames between the press and its end rebuild the row.
    await mouse.down(box);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await mouse.up();
    await tester.pump();
    expect(done, ['false']);
    await mouse.removePointer();
  });

  test('a removed row leaves no change', () {
    final c = UiSettingsChanges();
    var on = false;
    final t = c.track(
      UiSettingsTab('mods', 'Mods', [
        UiSettingCheck(
          'mod',
          'A Mod',
          value: on,
          onChanged: (v) => on = v,
          onOpen: () {},
        ),
      ]),
    );
    expect(t.rows, hasLength(1));
    final row = t.rows.single as UiSettingCheck;
    expect(row.onOpen, isNotNull);
    row.onChanged(true);
    expect(c.count, 1);
    c.forget('mods', 'other');
    expect(c.count, 1);
    c.forget('mods', 'mod');
    expect((c.count, on), (0, true));
  });

  test('a text of a mod keeps the characters of the markup', () {
    const text = r'call <nil> ^2 C:\x';
    expect(stripMarkup(text), isNot(text));
    expect(stripMarkup(plainMarkup(text)), text);
    expect(stripMarkup('^b^Hello^^ <key>'), 'Hello ');
  });
}
