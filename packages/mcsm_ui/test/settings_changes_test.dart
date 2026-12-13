import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// Values that the tracked rows set, a check and a choice with defaults.
final class _Values {
  bool on = true;
  int size = 0;

  UiSettingsTab tab(UiSettingsChanges c) => c.track(
    UiSettingsTab('display', 'Display', [
      UiSettingCheck(
        'subtitles',
        'Subtitles',
        value: on,
        defaultValue: true,
        onChanged: (v) => on = v,
      ),
      UiSettingChoice(
        'size',
        'Subtitle Size',
        values: const ['Small', 'Medium', 'Large'],
        index: size,
        defaultIndex: 0,
        onChanged: (i) => size = i,
      ),
    ]),
  );
}

void main() {
  test('Restore sets back every change since the last Apply', () {
    final c = UiSettingsChanges(), v = _Values();
    (v.tab(c).rows[0] as UiSettingCheck).onChanged(false);
    (v.tab(c).rows[1] as UiSettingChoice).onChanged(2);
    (v.tab(c).rows[1] as UiSettingChoice).onChanged(1);
    expect(c.count, 2);
    v.tab(c);
    expect(c.lines, ['Subtitles: On to Off', 'Subtitle Size: Small to Medium']);
    c.restore();
    expect((v.on, v.size, c.count), (true, 0, 0));
    (v.tab(c).rows[1] as UiSettingChoice).onChanged(2);
    c.apply();
    expect(c.count, 0);
    c.restore();
    expect(v.size, 2);
  });

  test('a value set back to its first value is no change', () {
    final c = UiSettingsChanges(), v = _Values();
    (v.tab(c).rows[1] as UiSettingChoice).onChanged(2);
    (v.tab(c).rows[1] as UiSettingChoice).onChanged(0);
    expect(c.count, 0);
  });

  test('Reset to Defaults is the last row and Restore undoes it', () {
    final c = UiSettingsChanges(),
        v = _Values()
          ..on = false
          ..size = 2;
    final reset = v.tab(c).rows.last as UiSettingButton;
    expect(reset.id, uiResetRowId);
    expect(reset.enabled, isTrue);
    reset.onPressed();
    expect((v.on, v.size, c.count), (true, 0, 2));
    expect((v.tab(c).rows.last as UiSettingButton).enabled, isFalse);
    c.restore();
    expect((v.on, v.size), (false, 2));
  });

  testWidgets('Escape with changes asks, and Restore goes back', (
    tester,
  ) async {
    final c = UiSettingsChanges(), v = _Values();
    var backs = 0;
    late StateSetter set;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiActiveInputScope(
          child: UiTheme(
            kit: UiKit.empty(),
            child: UiView(
              child: StatefulBuilder(
                builder: (context, s) {
                  set = s;
                  return UiSettingsScreen(
                    UiSettingsPage(
                      path: const ['Main Menu', 'Settings'],
                      tabs: [v.tab(c)],
                      tab: 0,
                      onTab: (_) {},
                      onBack: () => backs++,
                      changes: c,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect((backs, find.byType(UiPopup).evaluate().length), (1, 0));
    set(() => (v.tab(c).rows[0] as UiSettingCheck).onChanged(false));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect((backs, find.byType(UiPopup).evaluate().length), (1, 1));
    // Escape on the popup stays on the page.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect((backs, find.byType(UiPopup).evaluate().length, c.count), (1, 0, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.tap(
      find.byWidgetPredicate((w) => w is UiText && w.text == 'Restore').last,
    );
    await tester.pump();
    expect((backs, v.on, c.count), (2, true, 0));
  });

  testWidgets('a pad answers the popup, and a still pointer keeps no focus', (
    tester,
  ) async {
    final c = UiSettingsChanges(), v = _Values();
    var backs = 0;
    late StateSetter set;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiActiveInputScope(
          child: UiTheme(
            kit: UiKit.empty(),
            child: UiView(
              child: StatefulBuilder(
                builder: (context, s) {
                  set = s;
                  return UiSettingsScreen(
                    UiSettingsPage(
                      path: const ['Main Menu', 'Settings'],
                      tabs: [v.tab(c)],
                      tab: 0,
                      onTab: (_) {},
                      onBack: () => backs++,
                      changes: c,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    set(() => (v.tab(c).rows[0] as UiSettingCheck).onChanged(false));
    await tester.pump();
    final pad = UiPadNavigator();
    Future<void> press(UiPadButtons b) async {
      pad.update(b, const Duration(milliseconds: 16));
      await tester.pump();
      pad.update(const UiPadButtons(), const Duration(milliseconds: 16));
      await tester.pump();
    }

    await press(const UiPadButtons(back: true));
    expect(find.byType(UiPopup), findsOneWidget);
    await press(const UiPadButtons(down: true));
    // The pointer at rest over Apply, as a hover without travel.
    final apply = tester.getCenter(
      find.byWidgetPredicate((w) => w is UiText && w.text == 'Apply').last,
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: apply);
    await tester.pump();
    await mouse.moveTo(apply);
    await tester.pump();
    await press(const UiPadButtons(accept: true));
    expect((backs, v.on, c.count), (1, true, 0));
    expect(find.byType(UiPopup), findsNothing);
    await mouse.removePointer();
  });
}
