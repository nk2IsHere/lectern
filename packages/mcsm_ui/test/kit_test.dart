import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

UiMenuPage _pause(void Function(String) pressed) => UiMenuPage(
  id: 'pause',
  header: 'Paused',
  items: [
    for (final (id, label) in const [
      ('resume', 'Resume Game'),
      ('settings', 'Settings'),
      ('main', 'Main Menu'),
      ('exit', 'Exit Game'),
    ])
      UiMenuButton(id, label, () => pressed(id)),
  ],
);

Widget _dirt(Widget child) => UiView(
  background: const ColoredBox(color: Color(0xFF000000)),
  child: Stack(
    children: [
      const Positioned.fill(child: UiDirt()),
      Positioned.fill(child: child),
    ],
  ),
);

void main() {
  testWidgets('a list menu moves its selection with the keys and presses '
      'the focused button', (tester) async {
    final pressed = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'empty',
      _dirt(UiListMenu(_pause(pressed.add))),
    );
    expect(find.text('Resume Game'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, ['settings']);
  });

  testWidgets('a list page without rows, such as the controls diagram, '
      'goes back on Escape', (tester) async {
    var back = 0;
    await shoot(
      tester,
      UiKit.empty(),
      'empty',
      _dirt(
        UiListMenu(
          UiMenuPage(
            id: 'diagram',
            header: 'Controls',
            items: const [],
            onBack: () => back++,
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(back, 1);
  });

  testWidgets('the mouse over a side menu\'s button selects it, also under '
      'the panel\'s shade', (tester) async {
    final pressed = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'hover',
      UiView(
        child: UiSideMenu(
          UiMenuPage(
            id: 'p',
            items: [
              for (final id in ['a', 'b', 'c'])
                UiMenuButton(
                  id,
                  id,
                  () => pressed.add(id),
                  info: UiItemInfo(title: id),
                ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(UiListButton).last));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, ['c']);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a locked button takes no selection, by the keys or the '
      'mouse', (tester) async {
    final pressed = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'locked',
      _dirt(
        UiListMenu(
          UiMenuPage(
            id: 'p',
            items: [
              const UiMenuText('s1', 'Season One'),
              UiMenuButton(
                'none',
                'No choice data offline',
                null,
                locked: true,
              ),
              const UiMenuText('s2', 'Season Two'),
              UiMenuButton('b', 'b', () => pressed.add('b')),
            ],
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, ['b']);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(UiListButton).first));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, ['b', 'b']);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a toggle steps with left and right, a slider by tenths', (
    tester,
  ) async {
    var index = 0;
    var value = 0.5;
    late StateSetter set;
    await shoot(
      tester,
      UiKit.empty(),
      'rows',
      StatefulBuilder(
        builder: (context, s) {
          set = s;
          return _dirt(
            UiListMenu(
              UiMenuPage(
                id: 'audio',
                header: 'Audio',
                focus: 'subtitles',
                items: [
                  UiMenuToggle(
                    'subtitles',
                    'Subtitles',
                    const ['Off', 'On'],
                    index,
                    (i) => set(() => index = i),
                  ),
                  UiMenuSlider(
                    'music',
                    'Music',
                    value,
                    (v) => set(() => value = v),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(index, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(value, closeTo(0.4, 1e-9));
  });

  testWidgets('a pad moves the selection, repeats a held direction and '
      'presses with A', (tester) async {
    final pressed = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'pad',
      _dirt(UiListMenu(_pause(pressed.add))),
    );
    final pad = UiPadNavigator();
    const frame = Duration(milliseconds: 16);
    pad.update(const UiPadButtons(down: true), frame);
    await tester.pump();
    // Held past the delay, the direction repeats once.
    for (var t = 0; t < 30; t++) {
      pad.update(const UiPadButtons(down: true), frame);
    }
    await tester.pump();
    pad.update(const UiPadButtons(), frame);
    pad.update(const UiPadButtons(accept: true), frame);
    await tester.pump();
    expect(pressed, ['main']);
  });

  final root = seasonTwo();
  testWidgets('the pause menu in the S2 look', (tester) async {
    final kit = await loadKit(tester, root!);
    await shoot(tester, kit, 'pause', _dirt(UiListMenu(_pause((_) {}))));
    await shoot(
      tester,
      kit,
      'settings_rows',
      _dirt(
        UiListMenu(
          UiMenuPage(
            id: 'audio',
            header: 'Audio/Display',
            items: [
              UiMenuSlider('master', 'Master Volume', 0.8, (_) {}),
              UiMenuSlider('music', 'Music Volume', 0.5, (_) {}),
              UiMenuToggle(
                'subtitles',
                'Subtitles',
                const ['Off', 'On'],
                1,
                (_) {},
              ),
              UiMenuToggle(
                'size',
                'Subtitle Size',
                const ['Small', 'Medium', 'Large'],
                1,
                (_) {},
              ),
            ],
            legend: [
              UiLegendEntry(
                'Previous Menu',
                icon: 'ui_legend_backIcon',
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await shoot(
      tester,
      kit,
      'popup',
      _dirt(
        UiPopup(
          header: 'Quit',
          message: 'Are you sure you want to quit?',
          buttons: [UiPopupButton('Yes', () {}), UiPopupButton('No', () {})],
        ),
      ),
    );
  }, skip: root == null);

  const question =
      'I knew it was one of you, and I tried my best to earn your friendship '
      'and to figure out who had it.';

  testWidgets('a text of two lines ends in dots', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: UiText(
            question,
            style: UiStyles.rowLabel,
            width: 300,
            maxLines: 2,
            ellipsis: true,
          ),
        ),
      ),
    );
    final shown = tester.widget<Text>(find.byType(Text)).data!;
    expect(shown, endsWith('...'));
    expect(question, startsWith(shown.substring(0, shown.length - 3)));
  });

  testWidgets("a text in the game's font ends at a whole word", (tester) async {
    final kit = await loadKit(tester, root!);
    const style = UiStyles.rowLabel;
    final font = kit.assets.font(style.font)!;
    final cut = fitText(question, font, style, 400, lines: 2);
    expect(cut, endsWith('…'));
    final words = cut.substring(0, cut.length - 1);
    expect(question, startsWith('$words '));
    expect(fitText(question, font, style, 400, lines: 20), question);
  }, skip: root == null);

  test('a read count is idle once every read ended', () async {
    final reads = ReadCount();
    await reads.idle();
    reads
      ..start()
      ..start();
    var idle = false;
    unawaited(reads.idle().then((_) => idle = true));
    reads.end();
    await Future<void>.delayed(Duration.zero);
    expect((reads.reading, idle), (true, false));
    reads.end();
    await Future<void>.delayed(Duration.zero);
    expect((reads.reading, idle), (false, true));
  });
}
