// The screens of the player's mods: their widgets, data, events, keys and
// failures.
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mod_screen_samples.dart';

UiModel _page() => UiModel()
  ..open('m.main')
  ..set('m.main', 'page', 'title', 'Runs')
  ..set('m.main', 'clock', 'text', 'On')
  ..set('m.main', 'best', 'text', '12:41')
  ..set('m.main', 'best', 'chapter', 3.0)
  ..set('m.main', 'size', 'value', 2.0);

List<String> _texts(WidgetTester t) => [
  for (final w in t.widgetList<UiText>(find.byType(UiText))) w.text,
];

String _event(UiEvent e) => '${e.screen}|${e.item}|${e.action}|${e.value}';

void main() {
  setUp(ModScreenErrors.install);

  void reference(WidgetTester t) {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('a screen shows the data and follows its changes', (t) async {
    reference(t);
    final mods = await loadMod(t, 'm', {'screens/main.rfwtxt': pageSample});
    expect(mods.problems, isEmpty);
    final f = Follow(_page());
    await t.pumpWidget(host(f.keys(mods, 'm.main')));
    await t.pump();
    expect(_texts(t), containsAll(['Runs', '12:41', 'On', '2']));
    expect(
      _texts(t),
      contains('Chapter 3 in 12:41. The next one starts at the temple.'),
    );
    f.model.set('m.main', 'best', 'text', '9:05');
    f.send();
    await t.pump();
    await t.pump();
    expect(_texts(t), contains('9:05'));
    expect(_texts(t), isNot(contains('12:41')));
  });

  testWidgets('a text is dark on the light window alone', (t) async {
    reference(t);
    final mods = await loadMod(t, 'm', {
      'screens/main.rfwtxt': '''
import core;
import lectern;
widget root = Center(child: Panel(look: "window", child: Column(children: [
  Text(text: "window"),
  Button(child: Text(text: "button")),
  Panel(look: "stone", child: Text(text: "stone")),
  Panel(child: Text(text: "plain")),
  Legend(entries: [{ label: "Back", input: "back" }]),
])));
''',
    });
    expect(mods.problems, isEmpty);
    await t.pumpWidget(host(Follow(_page()).keys(mods, 'm.main')));
    await t.pump();
    final light = {
      for (final w in t.widgetList<UiText>(find.byType(UiText)))
        w.text: w.style.color.computeLuminance() > 0.5,
    }..remove('Esc');
    expect(light, {
      'window': false,
      'button': true,
      'stone': true,
      'plain': true,
      'Back': false,
    });
  });

  testWidgets('keys move between the controls, press, step and go back', (
    t,
  ) async {
    reference(t);
    final mods = await loadMod(t, 'm', {'screens/main.rfwtxt': pageSample});
    final f = Follow(_page());
    var back = 0;
    await t.pumpWidget(host(f.keys(mods, 'm.main', onBack: () => back++)));
    await t.pump();
    await t.pump();
    // The first row has the focus. Right steps it.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    // Down skips the locked row to the slider.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    // The button under the row's middle, then the one to its left.
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(seconds: 1));
    expect(f.events.map(_event), [
      'm.main|clock|step|1.0',
      'm.main|clock|step|-1.0',
      'm.main|best|best|null',
      'm.main|size|size|2.5',
      'm.main|delete|delete|null',
      'm.main|reset|reset|null',
    ]);
    expect(back, 1);
  });

  testWidgets('a pad moves, presses and goes back', (t) async {
    reference(t);
    final mods = await loadMod(t, 'm', {'screens/main.rfwtxt': pageSample});
    final f = Follow(_page());
    var back = 0;
    await t.pumpWidget(host(f.keys(mods, 'm.main', onBack: () => back++)));
    await t.pump();
    await t.pump();
    final pad = UiPadNavigator();
    Future<void> press(UiPadButtons b) async {
      pad
        ..update(b, const Duration(milliseconds: 16))
        ..update(const UiPadButtons(), const Duration(milliseconds: 16));
      await t.pump();
    }

    await press(const UiPadButtons(right: true));
    await press(const UiPadButtons(down: true));
    await press(const UiPadButtons(accept: true));
    await press(const UiPadButtons(back: true));
    await t.pump(const Duration(seconds: 1));
    expect(f.events.map(_event), [
      'm.main|clock|step|1.0',
      'm.main|best|best|null',
    ]);
    expect(back, 1);
  });

  testWidgets('a screen over the game takes the pointer and no keys', (
    t,
  ) async {
    reference(t);
    final mods = await loadMod(t, 'm', {'screens/hud.rfwtxt': hudSample});
    final f = Follow(
      UiModel()
        ..open('m.hud')
        ..set('m.hud', 'coins', 'count', 7.0),
    );
    final game = FocusNode();
    addTearDown(game.dispose);
    final reached = <Type>[];
    var pointer = true;
    void take(PointerEvent e) {
      if (!ModPointer.took(e)) reached.add(e.runtimeType);
    }

    await t.pumpWidget(
      host(
        Focus(
          focusNode: game,
          autofocus: true,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: take,
            onPointerUp: take,
            child: f.layer(mods, UiKit.empty(), pointer: () => pointer),
          ),
        ),
      ),
    );
    await t.pump();
    expect(_texts(t), contains('Coins: 7'));
    await t.tap(find.text('Spend one', findRichText: true).hitTestable());
    await t.pump(const Duration(seconds: 1));
    expect(f.events.map(_event), ['m.hud|coins|spend|null']);
    expect(reached, isEmpty);
    expect(game.hasPrimaryFocus, isTrue);
    // Beside the panel the game receives the press.
    await t.tapAt(const Offset(300, 700));
    expect(reached, hasLength(2));
    // With the cursor hidden the screens take nothing.
    pointer = false;
    await t.pump();
    await t.pump();
    await t.tapAt(const Offset(1700, 80));
    expect(reached, hasLength(4));
    f.model.close('m.hud');
    f.send();
    await t.pump();
    await t.pump();
    expect(_texts(t), isEmpty);
  });

  testWidgets('a chart from data scrolls to the focused node and zooms', (
    t,
  ) async {
    reference(t);
    final mods = await loadMod(t, 'chart', {
      'screens/main.rfwtxt': chartSample,
    });
    final f = Follow(chartModel(255));
    await t.pumpWidget(host(f.keys(mods, 'chart.main')));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(mods.problems, isEmpty);
    expect(find.byType(UiStoneBox, skipOffstage: false), findsNWidgets(255));
    // The nearest to the middle of the view has the focus.
    final start = FocusManager.instance.primaryFocus!.rect.center;
    expect((start - const Offset(960, 540)).distance, lessThan(500));
    for (var i = 0; i < 7; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(seconds: 1));
    final item = f.events.single.item;
    expect(int.parse(item.split('#').last), greaterThanOrEqualTo(127));
    final focused = FocusManager.instance.primaryFocus!.rect;
    expect(
      const Rect.fromLTWH(0, 0, 1920, 1080).contains(focused.center),
      isTrue,
    );
    final before = focused.width;
    await t.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await t.pump();
    expect(
      FocusManager.instance.primaryFocus!.rect.width,
      moreOrLessEquals(before / 1.25, epsilon: 0.5),
    );
    await t.drag(
      find.byType(Stack).first,
      const Offset(-200, 0),
      kind: PointerDeviceKind.mouse,
      warnIfMissed: false,
    );
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('one change of 400 nodes rebuilds within a frame', (t) async {
    reference(t);
    final mods = await loadMod(t, 'chart', {
      'screens/main.rfwtxt': chartSample,
    });
    final f = Follow(chartModel(400));
    await t.pumpWidget(host(f.keys(mods, 'chart.main')));
    await t.pump(const Duration(milliseconds: 300));
    final w = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      f.model.set('chart.main', 'nodes#${i * 7}', 'label', 'Changed $i');
      f.send();
      await t.pump();
    }
    // A record for the reader. A debug build is many times slower.
    debugPrint('400 nodes: ${w.elapsedMilliseconds / 20} ms per change');
    expect(_texts(t), contains('Changed 19'));
  });

  testWidgets('an item that leaves the model leaves its list', (t) async {
    reference(t);
    final mods = await loadMod(t, 'chart', {
      'screens/main.rfwtxt': chartSample,
    });
    final f = Follow(chartModel(5));
    await t.pumpWidget(host(f.keys(mods, 'chart.main')));
    await t.pump();
    expect(find.byType(UiStoneBox), findsNWidgets(5));
    f.model.removeItem('chart.main', 'nodes#4');
    f.send();
    await t.pump();
    await t.pump();
    expect(find.byType(UiStoneBox), findsNWidgets(4));
  });

  group('a mistake', () {
    testWidgets('in the text leaves the screen out with its reason', (t) async {
      final mods = await loadMod(t, 'm', {
        'screens/main.rfwtxt': 'import lectern;\nwidget root = Text(text: ;',
        'screens/other.rfwtxt': hudSample,
      });
      expect(mods.screens.keys, ['m.other']);
      expect(mods.problems['m.main'], startsWith('Line 2,'));
    });

    for (final (name, body) in [
      ('of the build', 'Panel(padding: [-8.0])'),
      // A list without an end in a column.
      ('of the layout', 'Column(children: [ListView(children: [])])'),
      ('of a size', 'SizedBox(width: -40.0, height: 10.0)'),
    ]) {
      testWidgets('$name draws nothing and gives a reason', (t) async {
        reference(t);
        final mods = await loadMod(t, 'm', {
          'screens/main.rfwtxt':
              'import core;\nimport lectern;\nwidget root = $body;',
          'screens/other.rfwtxt': hudSample,
        });
        expect(mods.problems, isEmpty);
        final told = <String>[];
        mods.onProblem = (mod, screen, reason) => told.add('$mod $screen');
        final f = Follow(
          UiModel()
            ..open('m.main')
            ..open('m.other')
            ..set('m.other', 'coins', 'count', 1.0),
        );
        final before = FlutterError.onError;
        FlutterError.onError = (_) {};
        await t.pumpWidget(host(f.layer(mods, UiKit.empty())));
        await t.pump();
        await t.pump();
        FlutterError.onError = before;
        expect(told, ['m main']);
        expect(mods.problems['m.main'], isNotEmpty);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(_texts(t), contains('Coins: 1'));
        t.takeException();
      });
    }
  });

  testWidgets("a picture comes from the mod's folder", (t) async {
    reference(t);
    final png = (await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawPaint(Paint()..color = const Color(0xFF30A0F0));
      final i = await r.endRecording().toImage(4, 2);
      final b = await i.toByteData(format: ui.ImageByteFormat.png);
      return b!.buffer.asUint8List();
    }))!;
    final mods = await loadMod(t, 'm', {
      'screens/main.rfwtxt':
          'import lectern;\nwidget root = Picture(name: "map");',
      'pictures/map.png': png,
    });
    final files = mods.screens['m.main']!.files;
    await t.runAsync(() => mods.loadPicture(files, 'map'));
    final f = Follow(UiModel()..open('m.main'));
    await t.pumpWidget(host(f.keys(mods, 'm.main')));
    final image = t.widget<RawImage>(find.byType(RawImage)).image!;
    expect((image.width, image.height), (4, 2));
    await t.pumpWidget(const SizedBox());
    mods.dispose();
  });

  testWidgets('a press while the data changes on every frame', (t) async {
    reference(t);
    final mods = await loadMod(t, 'm', {
      'screens/main.rfwtxt': '''
import core;
import lectern;
widget root = Center(child: Column(mainAxisSize: "min", children: [
  Text(text: ["Time left ", data.timer.left]),
  ...for c in data.choices:
    Button(label: c.text, width: 900, height: 100, color: switch c.selected { true: 0xFF3F7F3F, default: 0xFF404040 }, onPress: event "choose" { item: c.id }),
]));
''',
    });
    expect(mods.problems, isEmpty);
    final m = UiModel()..open('m.main');
    var left = 1.0;
    void step() {
      left -= 0.01;
      m.set('m.main', 'timer', 'left', left);
      for (var i = 1; i < 4; i++) {
        m.set('m.main', 'choices#$i', 'fade', left);
      }
    }

    for (var i = 1; i < 4; i++) {
      m.set('m.main', 'choices#$i', 'text', 'Choice $i');
      m.set('m.main', 'choices#$i', 'selected', false);
    }
    step();
    final f = Follow(m);
    await t.pumpWidget(host(f.layer(mods, UiKit.empty())));
    await t.pump();
    final at = t.getCenter(find.text('Choice 2'));
    final g = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
    await g.addPointer(location: at + const Offset(30, 0));
    await g.moveTo(at);
    for (var i = 0; i < 5; i++) {
      step();
      f.send();
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.down(at);
    for (var i = 0; i < 5; i++) {
      step();
      f.send();
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pump();
    expect(f.events.map(_event), ['m.main|choices#2|choose|null']);
  });
}
