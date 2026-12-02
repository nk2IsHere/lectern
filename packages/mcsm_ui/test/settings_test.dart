import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

/// A settings screen over plain values, each change kept in [values].
class _Harness extends StatefulWidget {
  const _Harness({required this.back});

  final VoidCallback back;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int tab = 0;
  final values = <String, Object>{
    'master': 0.7,
    'subtitles': true,
    'size': 1,
    'scale': 0,
    'invert': false,
  };

  @override
  Widget build(BuildContext context) => UiView(
    background: const ColoredBox(color: Color(0xFF203040)),
    child: UiSettingsScreen(
      UiSettingsPage(
        path: const ['Main Menu', 'Settings'],
        tab: tab,
        onTab: (i) => setState(() => tab = i),
        onBack: widget.back,
        tabs: [
          UiSettingsTab('audio', 'Audio', [
            UiSettingSlider(
              'master',
              'Master Volume',
              value: values['master']! as double,
              onChanged: (v) => setState(() => values['master'] = v),
              description: 'The volume of every sound of the game.',
            ),
            UiSettingCheck(
              'subtitles',
              'Subtitles',
              value: values['subtitles']! as bool,
              onChanged: (v) => setState(() => values['subtitles'] = v),
              description: 'Shows the spoken lines as text.',
            ),
            UiSettingChoice(
              'size',
              'Subtitle Size',
              values: const ['Small', 'Medium', 'Large'],
              index: values['size']! as int,
              onChanged: (i) => setState(() => values['size'] = i),
              example: (_) => const ColoredBox(color: Color(0xFF335533)),
            ),
            UiSettingChoice(
              'scale',
              'Render Scale',
              values: const ['100 %', '85 %', '75 %', '67 %', '50 %'],
              index: values['scale']! as int,
              onChanged: (i) => setState(() => values['scale'] = i),
            ),
            UiSettingButton(
              'locked',
              'Adjust Brightness',
              action: 'Open',
              onPressed: () {},
              disabled: 'The game greys this out on a PC.',
            ),
            for (var i = 0; i < 12; i++)
              UiSettingCheck(
                'more$i',
                'More $i',
                value: i.isEven,
                onChanged: (_) {},
              ),
          ]),
          UiSettingsTab('gameplay', 'Gameplay', [
            UiSettingCheck(
              'invert',
              'Invert Y Axis',
              value: values['invert']! as bool,
              onChanged: (v) => setState(() => values['invert'] = v),
            ),
          ]),
          const UiSettingsTab('graphics', 'Graphics', []),
        ],
      ),
    ),
  );
}

Finder _text(String t) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == t);

String? _panel(WidgetTester tester) =>
    tester.widget<UiSettingPanel>(find.byType(UiSettingPanel)).setting?.id;

void main() {
  _hintsAndEmptyPanel();
  testWidgets('the settings screen takes keys, the mouse and a pad', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    var backs = 0;
    await shoot(tester, kit, 'settings_audio', _Harness(back: () => backs++));
    final h = tester.state<_HarnessState>(find.byType(_Harness));
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 200));
    }

    // The first row has the focus: right raises the slider a step.
    await key(LogicalKeyboardKey.arrowRight);
    expect(h.values['master'], closeTo(0.8, 1e-9));
    // Down to the checkbox, Enter toggles it.
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(h.values['subtitles'], false);
    // Down to the segments: left steps, and left again at the first value
    // stays.
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowLeft);
    await key(LogicalKeyboardKey.arrowLeft);
    expect(h.values['size'], 0);
    // The dropdown opens on Enter, Down and Enter pick the next value.
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    await shootAgain(tester, 'settings_dropdown');
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    // The list folds back before the pick takes effect.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(h.values['scale'], 1);
    // The disabled row takes the focus and gives its reason.
    await key(LogicalKeyboardKey.arrowDown);
    expect(_panel(tester), 'locked');
    expect(
      Focus.of(tester.element(_text('Adjust Brightness').first)).hasFocus,
      isTrue,
    );
    await shootAgain(tester, 'settings_disabled');
    // Down past the room scrolls the list.
    for (var i = 0; i < 12; i++) {
      await key(LogicalKeyboardKey.arrowDown);
    }
    await shootAgain(tester, 'settings_scrolled');
    // E and Q switch tabs, Escape goes back.
    await key(LogicalKeyboardKey.keyE);
    expect(h.tab, 1);
    await shootAgain(tester, 'settings_tab2');
    expect(
      Focus.of(tester.element(_text('Invert Y Axis').first)).hasFocus,
      isTrue,
    );
    await key(LogicalKeyboardKey.enter);
    expect(h.values['invert'], true);
    await key(LogicalKeyboardKey.keyQ);
    expect(h.tab, 0);
    await key(LogicalKeyboardKey.escape);
    expect(backs, 1);

    // The mouse: a click on a segment sets it, on a tab shows it, on the
    // breadcrumb goes back.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    Future<void> click(Finder f) async {
      await mouse.moveTo(tester.getCenter(f));
      await tester.pump(const Duration(milliseconds: 50));
      await mouse.down(tester.getCenter(f));
      await tester.pump(const Duration(milliseconds: 50));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 200));
    }

    await click(_text('Large'));
    expect(h.values['size'], 2);
    // The mouse over a row gives it the focus.
    await mouse.moveTo(tester.getCenter(_text('Subtitles')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_panel(tester), 'subtitles');
    await key(LogicalKeyboardKey.enter);
    expect(h.values['subtitles'], true);
    await click(_text('Graphics'));
    expect(h.tab, 2);
    await click(_text('Settings'));
    expect(backs, 2);
    await mouse.removePointer();

    // A pad's shoulder buttons switch tabs.
    final pad = UiPadNavigator();
    const frame = Duration(milliseconds: 16);
    pad
      ..update(const UiPadButtons(tabLeft: true), frame)
      ..update(const UiPadButtons(), frame);
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.tab, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a tab of headings alone draws its page under loose constraints',
    (tester) async {
      final root = seasonTwo();
      final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      // The menu's page switcher lays out its pages in a stack with loose
      // constraints.
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (_, _) => RepaintBoundary(
            key: key,
            child: UiTheme(
              kit: kit,
              child: UiView(
                background: const ColoredBox(color: Color(0xFF000000)),
                child: Center(
                  child: UiSettingsScreen(
                    UiSettingsPage(
                      path: const ['Main Menu', 'Your Choices'],
                      tab: 0,
                      onTab: (_) {},
                      onBack: () {},
                      tabs: const [
                        UiSettingsTab('choices', 'Season One', [
                          UiSettingHeading('none', 'No choice data offline'),
                        ]),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getSize(find.byType(UiSettingsScreen)),
        const Size(1280, 720),
      );
      if (root == null) return;
      // The breadcrumb and the tab bar draw at the top left.
      final lit = await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final px = (await image.toByteData())!;
        var n = 0;
        for (var y = 0; y < 120; y++) {
          for (var x = 0; x < 400; x++) {
            final o = (y * image.width + x) * 4;
            if (px.getUint8(o) + px.getUint8(o + 1) + px.getUint8(o + 2) >
                120) {
              n++;
            }
          }
        }
        image.dispose();
        return n;
      });
      expect(lit, greaterThan(200));
    },
  );

  testWidgets('a dropdown shows the focused value\'s example and skips the '
      'values that take no pick', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var value = 0;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiTheme(
          kit: UiKit.empty(),
          child: StatefulBuilder(
            builder: (context, setState) => UiView(
              background: const ColoredBox(color: Color(0xFF000000)),
              child: UiSettingsScreen(
                UiSettingsPage(
                  path: const ['Main Menu', 'Episode'],
                  tab: 0,
                  onTab: (_) {},
                  onBack: () {},
                  tabs: [
                    UiSettingsTab('more', 'More Options', [
                      UiSettingChoice(
                        'look',
                        'Look',
                        values: const ['A', 'B', 'C', 'D'],
                        index: value,
                        onChanged: (i) => setState(() => value = i),
                        valueExample: (_, i) =>
                            UiText('example $i', style: UiStyles.rowLabel),
                        valueDisabled: (i) => i == 1 ? 'Not here.' : null,
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(_text('example 0'), findsOneWidget);
    // Right on the row passes over the value that takes no pick.
    await key(LogicalKeyboardKey.arrowRight);
    expect(value, 2);
    await key(LogicalKeyboardKey.arrowLeft);
    expect(value, 0);
    // In the open list the panel follows the focus and gives the reason
    // of a value that takes no pick. Enter on it keeps the list open.
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.arrowDown);
    expect(_text('example 1'), findsOneWidget);
    expect(_text('Not here.'), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(find.byType(UiDropdownList), findsOneWidget);
    expect(value, 0);
    await key(LogicalKeyboardKey.arrowDown);
    expect(_text('example 2'), findsOneWidget);
    expect(_text('Not here.'), findsNothing);
    await key(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(value, 2);
    expect(find.byType(UiDropdownList), findsNothing);
    expect(_text('example 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dropdown longer than its room scrolls and keeps the '
      'focused value in view', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var value = 0;
    final values = [for (var i = 0; i < 20; i++) 'Value $i'];
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiTheme(
          kit: UiKit.empty(),
          child: StatefulBuilder(
            builder: (context, setState) => UiView(
              background: const ColoredBox(color: Color(0xFF000000)),
              child: UiSettingsScreen(
                UiSettingsPage(
                  path: const ['Main Menu', 'Episode'],
                  tab: 0,
                  onTab: (_) {},
                  onBack: () {},
                  tabs: [
                    UiSettingsTab('more', 'More Options', [
                      UiSettingChoice(
                        'long',
                        'Long',
                        values: values,
                        index: value,
                        onChanged: (i) => setState(() => value = i),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 300));
    }

    // The list opens past the view's bottom without its cap. With it, the
    // last value is out of view at first and in view once focused.
    await key(LogicalKeyboardKey.enter);
    expect(tester.getRect(_text('Value 19')).bottom, greaterThan(720));
    for (var i = 0; i < 19; i++) {
      await key(LogicalKeyboardKey.arrowDown);
    }
    expect(tester.getRect(_text('Value 19')).bottom, lessThanOrEqualTo(720));
    await key(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(value, 19);
    expect(tester.takeException(), isNull);
  });
}

void _hintsAndEmptyPanel() {
  testWidgets('the panel fades out for a row with nothing but its label, '
      'and the hint line follows the focused row', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (_, _) => UiView(
          child: UiSettingsScreen(
            UiSettingsPage(
              path: const ['Main Menu', 'Credits'],
              tab: 0,
              onTab: (_) {},
              onBack: () {},
              tabs: const [
                UiSettingsTab('about', 'About', [
                  UiSettingInfo('a', 'Build', description: 'The version.'),
                  UiSettingInfo('b', 'Telltale Games'),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byType(UiPanelBox),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(opacity(), 1);
    // One tab shows no tab keys, and an info row shows only the way back.
    expect(_text('Tabs'), findsNothing);
    expect(_text('Back'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 300));
    expect(_panel(tester), 'b');
    expect(opacity(), 0);
  });
}
