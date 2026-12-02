// The glyphs of the device in use. The hint line, the tab bar and the
// panel follow UiActiveInput as it changes, a pad's buttons take the pad's
// style and the episode select's More Options is reached by a pad.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

/// The textures of the glyphs drawn now, in their order on screen.
List<String> _glyphs(WidgetTester tester) => [
  for (final e in find.byType(UiGlyph).evaluate())
    (e.widget as UiGlyph).texture,
];

UiSettingsPage _settings() => UiSettingsPage(
  path: const ['Main Menu', 'Settings'],
  tab: 0,
  onTab: (_) {},
  onBack: () {},
  tabs: [
    UiSettingsTab('audio', 'Audio', [
      UiSettingSlider('music', 'Music', value: 0.5, onChanged: (_) {}),
    ]),
    const UiSettingsTab('about', 'About', []),
  ],
);

UiCarouselPage _episodes(List<String> opened) => UiCarouselPage(
  id: 'episodes',
  cards: [
    for (var i = 1; i <= 3; i++)
      UiCarouselCard(
        id: 'ep$i',
        label: 'Episode $i',
        tag: 'SEASON TWO',
        action: UiMenuButton('play$i', 'Play', () {}),
        legend: [
          UiLegendEntry(
            'More Options',
            icon: 'ui_legend_moreIcon',
            onPressed: () => opened.add('ep$i'),
          ),
        ],
      ),
  ],
);

void main() {
  tearDown(() {
    UiActiveInput.bound.value = UiBoundInputs.none;
    UiActiveInput.prompts = null;
    UiActiveInput.padType = UiPadStyle.xbox;
    UiActiveInput.use(pad: false);
  });

  testWidgets('a hint shows the input that the player bound in play', (
    tester,
  ) async {
    UiActiveInput.bound.value = UiBoundInputs(
      {
        UiInput.key(LogicalKeyboardKey.keyQ.keyId): [
          UiInput.key(LogicalKeyboardKey.keyF.keyId),
          null,
        ],
      },
      [for (var i = 0; i < 16; i++) i == 4 ? 5 : (i == 5 ? 4 : i)],
    );
    await tester.pumpWidget(
      UiTheme(
        kit: UiKit.empty(),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              UiHintGlyph(UiInput.key(0x00000000071)),
              UiHintGlyph(UiInput.pad(4)),
            ],
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate((w) => w is UiKeyCap && w.label == 'F'),
      findsOneWidget,
    );
    expect(_glyphs(tester), ['ui_legend_shoulderButtonRight']);
  });

  testWidgets('the hint line, the tab bar and the panel switch between the '
      'keys and a pad as the device in use changes, in the pad\'s style', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    const size = Size(1920, 1080);
    await shoot(
      tester,
      kit,
      'hints_keys',
      UiView(child: UiSettingsScreen(_settings())),
      size: size,
    );
    // The slider row's Change takes the left and right keys.
    expect(find.byType(UiKeyCap), findsWidgets);
    expect(_glyphs(tester), isNot(contains('ui_legend_faceButtonRight')));

    UiActiveInput.use(pad: true);
    await tester.pump();
    await shootAgain(tester, 'hints_xbox');
    final xbox = _glyphs(tester);
    // The tab bar's ends and the Tabs hint give the shoulder buttons, Back
    // gives B and Change one d-pad of left and right.
    expect(
      xbox.where((t) => t == 'ui_legend_shoulderButtonLeft'),
      hasLength(2),
    );
    expect(xbox, contains('ui_legend_faceButtonRight'));
    expect(
      xbox.where((t) => t == 'ui_notification_controllerDPad'),
      hasLength(1),
    );
    expect(find.byType(UiKeyCap), findsNothing);

    UiActiveInput.padType = UiPadStyle.playStation;
    UiActiveInput.use(pad: true);
    await tester.pump();
    await shootAgain(tester, 'hints_playstation');
    expect(_glyphs(tester), containsAll(['pad_ps_circle', 'pad_ps_l1']));

    // The player's choice beats the pad's own style.
    UiActiveInput.prompts = UiPadStyle.nintendo;
    UiActiveInput.use(pad: true);
    await tester.pump();
    await shootAgain(tester, 'hints_nintendo');
    expect(_glyphs(tester), containsAll(['pad_switch_a', 'pad_switch_l']));

    UiActiveInput.use(pad: false);
    await tester.pump();
    expect(_glyphs(tester), isNot(contains('pad_switch_a')));
    expect(find.byType(UiKeyCap), findsWidgets);
  });

  testWidgets('a pad reaches the episode select\'s More Options by down from '
      'the cards and opens it by its top button', (tester) async {
    final opened = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'episodes_more',
      UiView(child: UiCarousel(_episodes(opened))),
      size: const Size(1920, 1080),
    );
    final pad = UiPadNavigator();
    Future<void> press(UiPadButtons b) async {
      pad.update(b, const Duration(milliseconds: 16));
      await tester.pump();
      pad.update(const UiPadButtons(), const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
    }

    bool moreFocused() {
      final f = primaryFocus?.context;
      return f != null &&
          f.findAncestorWidgetOfExactType<UiLegendButton>()?.entry.label ==
              'More Options';
    }

    await press(const UiPadButtons(right: true));
    expect(tester.state<UiCarouselState>(find.byType(UiCarousel)).index, 1);
    await press(const UiPadButtons(down: true));
    expect(moreFocused(), isTrue);
    await press(const UiPadButtons(accept: true));
    expect(opened, ['ep2']);
    // Up goes back to the selected card, and the top button opens its More
    // Options from there.
    await press(const UiPadButtons(up: true));
    expect(moreFocused(), isFalse);
    await press(const UiPadButtons(raw: 1 << UiPadNavigator.padY));
    expect(opened, ['ep2', 'ep2']);
    // The keys reach it the same way.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(moreFocused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, ['ep2', 'ep2', 'ep2']);
  });

  test('a pad\'s style comes from its maker, else its name', () {
    expect(uiPadStyleOf('Wireless Controller', 0x054c), UiPadStyle.playStation);
    expect(uiPadStyleOf('PS5 Controller', 0), UiPadStyle.playStation);
    expect(uiPadStyleOf('DualSense Edge', 0), UiPadStyle.playStation);
    expect(uiPadStyleOf('Pro Controller', 0x057e), UiPadStyle.nintendo);
    expect(
      uiPadStyleOf('Nintendo Switch Pro Controller', 0),
      UiPadStyle.nintendo,
    );
    expect(uiPadStyleOf('Xbox Series X Controller', 0x045e), UiPadStyle.xbox);
    expect(uiPadStyleOf('8BitDo SN30 Pro', 0x2dc8), UiPadStyle.xbox);
    expect(
      uiPadStyleFor('Wireless Controller', 0x054c).by,
      UiPadStyleBy.vendor,
    );
    expect(uiPadStyleFor('PS4 Controller', 0x0f0d).by, UiPadStyleBy.name);
    expect(uiPadStyleFor('8BitDo SN30 Pro', 0x2dc8).by, UiPadStyleBy.other);
    expect(uiPadLabel(0, UiPadStyle.playStation), 'Cross');
    expect(uiPadLabel(0, UiPadStyle.nintendo), 'B');
    expect(uiPadLabel(UiInput.padLeftTrigger, UiPadStyle.nintendo), 'ZL');
  });
}
