import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

const _style = UiTextStyle(font: 'GameplayBodySmall');

UiCredits _episode(String label, int names) => UiCredits(
  label: label,
  title: 'TITLE OF $label',
  blocks: [
    for (var i = 0; i < 40; i++)
      'ROLE $i\n${[for (var n = 0; n < names; n++) 'Name $n'].join('\n')}',
  ],
  gaps: List.filled(40, 2),
  style: _style,
  titleStyle: _style,
);

void main() {
  testWidgets('a credits tab shows its roll, which the keys move and whose '
      'episode left and right pick', (tester) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    var tab = 0;
    await shoot(
      tester,
      kit,
      'credits_roll',
      StatefulBuilder(
        builder: (context, setState) => UiView(
          background: const ColoredBox(color: Color(0xFF203040)),
          child: UiSettingsScreen(
            UiSettingsPage(
              path: const ['Main Menu', 'Credits'],
              tab: tab,
              onTab: (i) => setState(() => tab = i),
              onBack: () {},
              tabs: [
                UiSettingsTab(
                  'roll',
                  'Season Two',
                  const [],
                  body: (_) => UiCreditsRoll([
                    _episode('Episode 1', 3),
                    _episode('Episode 2', 2),
                  ], initial: 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      // The first frame starts the roll's motion and the second ends it.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    bool shows(String t) => find
        .byWidgetPredicate((w) => w is UiText && w.text == t)
        .evaluate()
        .isNotEmpty;
    expect(shows('Episode 2'), isTrue);
    expect(find.byType(UiSettingPanel), findsNothing);
    final list = find.byType(Scrollable).last;
    double offset() => tester.state<ScrollableState>(list).position.pixels;
    expect(offset(), 0);
    await key(LogicalKeyboardKey.arrowDown);
    expect(offset(), greaterThan(0));
    await key(LogicalKeyboardKey.arrowLeft);
    expect(shows('Episode 1'), isTrue);
    expect(shows('TITLE OF Episode 1'), isTrue);
    // A new episode starts at the top of its roll.
    expect(offset(), 0);
  });
}
