// A real pointer over the menus' lists and the episode strip: the mouse
// moving over a control selects it, the wheel and a trackpad's pan scroll.
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

UiCarouselPage _strip(List<String> selected) => UiCarouselPage(
  id: 'e',
  onSelected: selected.add,
  cards: [
    for (var i = 1; i <= 12; i++)
      UiCarouselCard(
        id: 'c$i',
        label: 'Episode $i',
        tag: 'SEASON ONE',
        action: UiMenuButton('play$i', 'Play', () {}),
      ),
  ],
);

Finder _label(String text) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == text);

/// The middle of the picture of the card labelled [label].
Offset _card(WidgetTester tester, String label) =>
    tester.getCenter(_label(label)) - const Offset(0, 80);

Future<void> _wheel(WidgetTester tester, Offset at, Offset delta) async {
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: at,
      scrollDelta: delta,
      kind: PointerDeviceKind.mouse,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pan(WidgetTester tester, Offset at, Offset pan) async {
  final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await pad.panZoomStart(at);
  for (var i = 1; i <= 10; i++) {
    await pad.panZoomUpdate(at, pan: pan * (i / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await pad.panZoomEnd();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the episode strip: the mouse over a card shows the focus '
      'look and a click selects it and goes up to its button; the wheel and '
      'a trackpad\'s pan move the row a card at a time', (tester) async {
    final selected = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'strip_pointer',
      UiView(child: UiCarousel(_strip(selected))),
    );
    final carousel = tester.state<UiCarouselState>(find.byType(UiCarousel));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    // A click selects Episode 3 and goes up to its button.
    await mouse.moveTo(_card(tester, 'Episode 3'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(carousel.index, 0);
    expect(selected, isEmpty);
    await mouse.down(_card(tester, 'Episode 3'));
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(carousel.index, 2);
    expect(selected, ['c3']);

    // The wheel moves the row a card; the card under the still pointer is
    // not selected by the move.
    final first = tester.getTopLeft(_label('Episode 1')).dx;
    final pitch = tester.getTopLeft(_label('Episode 2')).dx - first;
    await _wheel(tester, _card(tester, 'Episode 3'), const Offset(0, 40));
    expect(
      tester.getTopLeft(_label('Episode 1')).dx,
      closeTo(first - pitch, 1),
    );
    expect(carousel.index, 2);
    await shootAgain(tester, 'strip_wheel');
    await _wheel(tester, _card(tester, 'Episode 3'), const Offset(0, -40));
    expect(tester.getTopLeft(_label('Episode 1')).dx, closeTo(first, 1));

    // Two fingers to the left move the row on, two cards for a pan of two
    // cards' width; to the right back.
    await _pan(tester, _card(tester, 'Episode 2'), Offset(-2 * pitch, 0));
    expect(
      tester.getTopLeft(_label('Episode 1')).dx,
      closeTo(first - 2 * pitch, 1),
    );
    await shootAgain(tester, 'strip_pan');
    await _pan(tester, _card(tester, 'Episode 4'), Offset(0, 2 * pitch));
    expect(tester.getTopLeft(_label('Episode 1')).dx, closeTo(first, 1));
    expect(carousel.index, 2);

    // The mouse over another card shows the focus look on it alone and
    // selects nothing; a click selects it and goes up to its button.
    await mouse.moveTo(_card(tester, 'Episode 2'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(carousel.index, 2);
    final frames = tester
        .widgetList<UiFocusFrame>(find.byType(UiFocusFrame))
        .where((f) => f.on)
        .toList();
    expect(frames, hasLength(1));
    expect(
      tester
          .getRect(find.byWidget(frames.single))
          .contains(_card(tester, 'Episode 2')),
      isTrue,
    );
    // The selected Episode 3 keeps its white frame and bright label beside
    // the hover's focus look.
    final white = tester
        .widgetList<UiSliceBox>(find.byType(UiSliceBox))
        .where((b) => b.tint == const Color(0xFFFFFFFF))
        .toList();
    expect(white, hasLength(1));
    expect(
      tester
          .getRect(find.byWidget(white.single))
          .contains(_card(tester, 'Episode 3')),
      isTrue,
    );
    Color labelColor(String t) => tester.widget<UiText>(_label(t)).style.color;
    expect(labelColor('Episode 3'), const Color(0xFFFFFFFF));
    expect(labelColor('Episode 2').a, greaterThan(0.8));
    expect(labelColor('Episode 1').a, lessThan(0.5));
    await shootAgain(tester, 'strip_hover');
    // On the selected card the pointer shows the hover's look alone.
    await mouse.moveTo(_card(tester, 'Episode 3'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester
          .widgetList<UiSliceBox>(find.byType(UiSliceBox))
          .where((b) => b.tint == const Color(0xFFFFFFFF)),
      isEmpty,
    );
    final onSelected = tester
        .widgetList<UiFocusFrame>(find.byType(UiFocusFrame))
        .where((f) => f.on)
        .single;
    expect(
      tester
          .getRect(find.byWidget(onSelected))
          .contains(_card(tester, 'Episode 3')),
      isTrue,
    );
    await mouse.moveTo(_card(tester, 'Episode 2'));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.down(_card(tester, 'Episode 2'));
    await tester.pump(const Duration(milliseconds: 50));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(carousel.index, 1);
    expect(Focus.of(tester.element(_label('Play'))).hasPrimaryFocus, isTrue);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a touch drag along the strip moves its row', (tester) async {
    await shoot(
      tester,
      UiKit.empty(),
      'strip_touch',
      UiView(child: UiCarousel(_strip([]))),
    );
    final first = tester.getTopLeft(_label('Episode 1')).dx;
    final pitch = tester.getTopLeft(_label('Episode 2')).dx - first;
    await tester.dragFrom(_card(tester, 'Episode 3'), Offset(-pitch, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.getTopLeft(_label('Episode 1')).dx,
      closeTo(first - pitch, 1),
    );
  });

  testWidgets('a long side menu: the mouse selects a row, the wheel and a '
      'trackpad\'s pan scroll it a row at a time', (tester) async {
    final pressed = <String>[];
    await shoot(
      tester,
      UiKit.empty(),
      'side_pointer',
      UiView(
        child: UiSideMenu(
          UiMenuPage(
            id: 'p',
            items: [
              for (var i = 0; i < 30; i++)
                UiMenuButton('b$i', 'Row $i', () => pressed.add('b$i')),
            ],
          ),
        ),
      ),
    );
    final top = tester.getTopLeft(_label('Row 0')).dy;
    final pitch = tester.getTopLeft(_label('Row 1')).dy - top;
    final at = tester.getCenter(_label('Row 2'));
    await _wheel(tester, at, const Offset(0, 40));
    expect(tester.getTopLeft(_label('Row 1')).dy, closeTo(top, 1));
    await _pan(tester, at, Offset(0, -2 * pitch));
    expect(tester.getTopLeft(_label('Row 3')).dy, closeTo(top, 1));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(_label('Row 5')));
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.down(tester.getCenter(_label('Row 5')));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(pressed, ['b5']);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a long settings list: the mouse moving over a row selects it, '
      'the wheel and a trackpad\'s pan scroll it', (tester) async {
    final values = List.filled(30, false);
    await shoot(
      tester,
      UiKit.empty(),
      'settings_pointer',
      UiView(
        child: StatefulBuilder(
          builder: (context, set) => UiSettingsScreen(
            UiSettingsPage(
              path: const ['Settings'],
              tab: 0,
              onTab: (_) {},
              onBack: () {},
              tabs: [
                UiSettingsTab('a', 'A', [
                  for (var i = 0; i < 30; i++)
                    UiSettingCheck(
                      'r$i',
                      'Row $i',
                      value: values[i],
                      onChanged: (v) => set(() => values[i] = v),
                      description: 'Row $i.',
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    double y(String t) => tester.getTopLeft(_label(t).first).dy;
    final top = y('Row 0');
    final at = tester.getCenter(_label('Row 3').first);
    await _wheel(tester, at, const Offset(0, 120));
    expect(y('Row 0'), lessThan(top - 60));
    final wheeled = y('Row 0');
    await _pan(tester, at, const Offset(0, -150));
    expect(y('Row 0'), lessThan(wheeled - 100));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final row = _label('Row 8').first;
    await mouse.moveTo(tester.getCenter(row));
    await tester.pump(const Duration(milliseconds: 200));
    expect(Focus.of(tester.element(row)).hasFocus, isTrue);
    await mouse.down(tester.getCenter(row));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(values[8], isTrue);
    await mouse.removePointer();
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
