// The lists of a mod's screen under the keys and a pad, and the size of a
// text in a layout that asks for it.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mod_screen_samples.dart';
import 'shots.dart';

/// A list of [rows] 100 pixels high, or higher for every third one with
/// [uneven], in a view 500 high.
UiModel _rows(int rows, {bool uneven = false}) {
  final m = UiModel()..open('m.main');
  for (var i = 1; i <= rows; i++) {
    m
      ..set('m.main', 'rows#$i', 'text', 'Row $i')
      ..set(
        'm.main',
        'rows#$i',
        'height',
        uneven && i % 3 == 0 ? 260.0 : 100.0,
      );
  }
  return m;
}

String _list(String arguments, {String row = 'Text(text: r.text)'}) =>
    '''
import core;
import lectern;
widget root = Align(alignment: { x: -1.0, y: -1.0 }, child: SizedBox(height: 500, child: ListView(
  $arguments
  children: [...for r in data.rows: SizedBox(height: r.height, child: $row)],
)));
''';

void main() {
  void reference(WidgetTester t) {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<Follow> show(
    WidgetTester t,
    String screen,
    UiModel model, {
    UiKit? kit,
  }) async {
    reference(t);
    final mods = await loadMod(t, 'm', {'screens/main.rfwtxt': screen});
    expect(mods.problems, isEmpty);
    final f = Follow(model);
    await t.pumpWidget(host(f.keys(mods, 'm.main'), kit: kit));
    await t.pump();
    await t.pump();
    return f;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await settle(t);
  }

  ScrollPosition position(WidgetTester t) =>
      t.state<ScrollableState>(find.byType(Scrollable).first).position;

  testWidgets('the arrows and a pad scroll a list without buttons', (t) async {
    await show(t, _list(''), _rows(40));
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(position(t).pixels, 0);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(position(t).pixels, 100);
    // Presses during a glide add up.
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 16));
    }
    await settle(t);
    expect(position(t).pixels, 400);
    final pad = UiPadNavigator();
    const frame = Duration(milliseconds: 16);
    pad
      ..update(const UiPadButtons(up: true), frame)
      ..update(const UiPadButtons(), frame);
    await settle(t);
    expect(position(t).pixels, 300);
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(position(t).pixels, 300);
  });

  testWidgets('a list from the bottom scrolls the way of the arrow', (t) async {
    await show(t, _list('reverse: true,'), _rows(40));
    expect(find.text('Row 1'), findsOne);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(position(t).pixels, 0);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(position(t).pixels, 100);
  });

  testWidgets('a scroll view of one child scrolls too', (t) async {
    await show(t, '''
import core;
import lectern;
widget root = Center(child: SizedBox(height: 500, child: SingleChildScrollView(child:
  Column(children: [...for r in data.rows: SizedBox(height: 100, child: Text(text: r.text))]))));
''', _rows(40));
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(position(t).pixels, 100);
  });

  testWidgets('a list scrolls on where it has no more buttons', (t) async {
    await show(
      t,
      _list(
        '',
        row:
            'switch r.text { "Row 2": Button(label: "Two"), '
            '"Row 3": Button(label: "Three"), default: Text(text: r.text) }',
      ),
      _rows(40),
    );
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(position(t).pixels, 0);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(position(t).pixels, 100);
  });

  /// The middle of the row [n] in the view.
  double middle(WidgetTester t, int n) => t.getCenter(find.text('Row $n')).dy;

  for (final reversed in [false, true]) {
    final way = reversed ? 'from the bottom' : 'from the top';
    testWidgets('left and right go from stop to stop $way', (t) async {
      final m = _rows(200, uneven: true);
      for (final (i, n) in const [2, 40, 42, 160].indexed) {
        m.set('m.main', 'stops#${i + 1}', 'at', n.toDouble());
      }
      await show(
        t,
        _list(
          '${reversed ? 'reverse: true, ' : ''}'
          'stops: [...for s in data.stops: s.at],',
        ),
        m,
      );
      // Row 1 is at the bottom of a list from the bottom, and left goes up.
      final (on, back) = reversed
          ? (LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight)
          : (LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft);
      // Row 2 shows and cannot come nearer to the middle.
      for (final n in [40, 42, 160]) {
        await press(t, on);
        expect(find.text('Row $n'), findsOne);
        expect(position(t).pixels, greaterThan(0));
        expect(middle(t, n), inInclusiveRange(0, 500));
      }
      final last = position(t).pixels;
      await press(t, on);
      expect(position(t).pixels, last);
      await press(t, back);
      expect(find.text('Row 42'), findsOne);
      // The next stop counts from the view, wherever the arrows moved it.
      final up = reversed
          ? LogicalKeyboardKey.arrowUp
          : LogicalKeyboardKey.arrowDown;
      for (var i = 0; i < 20; i++) {
        await press(t, up);
      }
      expect(find.text('Row 42'), findsNothing);
      await press(t, back);
      expect(find.text('Row 42'), findsOne);
    });
  }

  testWidgets('a new number brings its row into view', (t) async {
    final m = _rows(200, uneven: true)..set('m.main', 'list', 'show', 150.0);
    final f = await show(t, _list('show: data.list.show,'), m);
    await settle(t);
    expect(middle(t, 150), inInclusiveRange(0, 500));
    f.model.set('m.main', 'list', 'show', 3.0);
    f.send();
    await settle(t);
    expect(middle(t, 3), inInclusiveRange(0, 500));
  });

  final root = switch (seasonTwo()) {
    final s? => s,
    null => () {
      try {
        return '${gameDir()}/s2';
      } on StateError {
        return null;
      }
    }(),
  };
  testWidgets('a text has its size in a row as high as its content', (t) async {
    final kit = await loadKit(t, root!);
    await show(
      t,
      '''
import core;
import lectern;
widget root = Center(child: IntrinsicWidth(child: IntrinsicHeight(child: Row(crossAxisAlignment: "stretch", children: [
  Panel(width: 10, padding: [0]),
  Text(text: "One line of a game and another one", style: "body", width: 200),
]))));
''',
      UiModel()..open('m.main'),
      kit: kit,
    );
    final text = t.getSize(find.byType(UiText));
    expect(text.width, 200);
    expect(text.height, greaterThan(50));
    expect(t.getSize(find.byType(ColoredBox).last).height, text.height);
    expect(t.getSize(find.byType(IntrinsicHeight)).width, 210);
  }, skip: root == null);
}
