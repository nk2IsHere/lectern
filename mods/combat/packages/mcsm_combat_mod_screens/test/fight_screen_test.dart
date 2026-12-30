import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_combat_mod_screens/mcsm_combat_mod_screens.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

void main() {
  /// The pixels of [facts] in a view of 960 by 540.
  Future<int Function(int x, int y)> draw(
    FightFacts facts, {
    List<ui.Image?> bar = const [],
  }) async {
    final r = ui.PictureRecorder();
    FightPainter(facts, bar: bar).paint(Canvas(r), const Size(960, 540));
    final image = await r.endRecording().toImage(960, 540);
    final bytes = (await image.toByteData())!;
    return (x, y) => bytes.getUint32((y * 960 + x) * 4);
  }

  test('the aim is in the middle and nothing else of its own', () async {
    final at = await draw(const FightFacts(ready: 0.5));
    // The middle of the cross, and nothing beside it.
    expect(at(480, 270) & 0xff, greaterThan(150));
    expect(at(480, 220), 0);
    // The bar of the cooldown is half full.
    expect(at(480 - 14, 270 + 19) & 0xff, greaterThan(200));
    expect(at(480 + 14, 270 + 19) & 0xff, lessThan(180));
    // The hearts, the stamina and the weapon are the game's.
    for (var x = 0; x < 960; x += 5) {
      expect(at(x, 503), 0);
      expect(at(x, 102), 0);
    }
  });

  test('a full cooldown has no bar', () async {
    final at = await draw(const FightFacts());
    expect(at(480 - 14, 270 + 19), 0);
  });

  test('without the textures the bar has shapes of its own', () async {
    const facts = FightFacts(
      bar: (left: 0.5, spent: 0.75, tired: false, beat: 0),
    );
    Future<int Function(int, int)> bar(FightFacts f) async {
      final r = ui.PictureRecorder();
      FightPainter(f, ownBar: true).paint(Canvas(r), const Size(960, 540));
      final image = await r.endRecording().toImage(960, 540);
      final bytes = (await image.toByteData())!;
      return (x, y) => bytes.getUint32((y * 960 + x) * 4);
    }

    // In the units of the game's screen, as the textures lie.
    const units = UiUnits(Rect.fromLTWH(0, 0, 960, 540));
    int colour(int Function(int, int) at, double share) {
      final p = units.at(-7.78 + 4.96 * share, 3.38);
      return at(p.dx.round(), p.dy.round()) >> 8;
    }

    final at = await bar(facts);
    expect(colour(at, 0.25), 0xf6e47c);
    expect(colour(at, 0.6), 0x766606);
    expect(colour(at, 0.9), 0x000000);
    // Red with the last half.
    final low = await bar(
      const FightFacts(bar: (left: 0.1, spent: 0.1, tired: false, beat: 0)),
    );
    expect(colour(low, 0.05) >> 8 & 0xff, lessThan(0x40));
    // No textures and no word that they are missing draws none.
    expect(colour(await draw(facts), 0.25), 0);
  });

  testWidgets('a look without the textures gets the shapes', (tester) async {
    final model = UiModel()
      ..open('fight')
      ..set('fight', 'bar', 'left', 0.5)
      ..set('fight', 'bar', 'spent', 0.5);
    final assets = UiAssets.empty();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: UiTheme(
          kit: UiKit(assets),
          child: FightScreen(UiScreenContext(model.screens['fight']!, (_) {})),
        ),
      ),
    );
    FightPainter painter() =>
        tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!
            as FightPainter;
    expect(painter().ownBar, isFalse);
    // The values of the fight stay the same meanwhile.
    await tester.pump();
    expect(painter().ownBar, isTrue);
  });

  test('a warning is a pale thin arc on the side of the attack', () async {
    final at = await draw(
      const FightFacts(warnings: [(way: math.pi / 2, age: 0.5)]),
    );
    var left = 0, right = 0, most = 0;
    for (var y = 230; y < 310; y++) {
      for (var x = 500; x < 560; x++) {
        final a = at(x, y) & 0xff;
        most = math.max(most, a);
        if (a > 40) right++;
        if (at(959 - x, y) & 0xff > 40) left++;
      }
    }
    expect(left, 0);
    expect(right, inInclusiveRange(10, 60));
    expect(most, lessThan(0.4 * 255));
  });

  test('without the signs an attack shows nothing', () async {
    final at = await draw(
      const FightFacts(
        signs: 0,
        warnings: [(way: math.pi / 2, age: 0.5)],
        draws: [(right: 0.2, up: 0.1, close: 1)],
      ),
    );
    expect(at(480 + 54, 270), 0);
    expect(at((480 + 0.2 * 651.8).round(), (270 - 0.1 * 651.8).round()), 0);
  });

  test('a bar of its own is as long as what is left', () async {
    Future<ui.Image> plain(Color c) {
      final r = ui.PictureRecorder();
      Canvas(r).drawPaint(Paint()..color = c);
      return r.endRecording().toImage(64, 64);
    }

    final textures = [
      for (final c in const [0xff000040, 0xffffff00, 0xff404000, 0xff00ff00])
        await plain(Color(c)),
    ];
    final at = await draw(
      const FightFacts(bar: (left: 0.6, spent: 0.8, tired: false, beat: 0)),
      bar: textures,
    );
    // The bar begins 7.84 units left of the middle and is 5.12 units long, on
    // a view of 10.795 units.
    int bar(double share) =>
        at((480 + (-7.838 + 5.12 * share) * 540 / 10.795).round(), 103);
    expect(bar(0.3), 0xffff00ff);
    expect(bar(0.7), 0x404000ff);
    expect(bar(0.9), 0x000040ff);
  });

  test('the trail of a sweep is pale and follows the blade', () async {
    final trail = [
      for (var i = 0; i < 11; i++)
        (
          ox: (i - 5) * 0.05, oy: 0.05, ix: (i - 5) * 0.05, iy: 0.1, //
          clear: i != 5,
        ),
    ];
    final at = await draw(FightFacts(head: 0.75, trail: trail));
    int shown(int i) =>
        at((480 + (i - 4.5) * 0.05 * 651.8).round(), (270 - 49).round()) & 0xff;
    expect(shown(6), inInclusiveRange(20, 90));
    expect(shown(1), lessThan(shown(6)));
    expect(shown(9), 0, reason: 'the blade is not there yet');
    expect(shown(5), 0, reason: 'behind the player');
    final over = await draw(FightFacts(head: 1.8, trail: trail));
    expect(over((480 + 1.5 * 0.05 * 651.8).round(), 221), 0);
  });

  test('a bow that is about to shoot has a glint at its place', () async {
    final at = await draw(
      const FightFacts(draws: [(right: 0.2, up: 0.1, close: 1)]),
    );
    final x = (480 + 0.2 * 651.8).round(), y = (270 - 0.1 * 651.8).round();
    expect(at(x, y) & 0xff, inInclusiveRange(90, 140));
    expect(at(960 - x, y), 0);
  });

  test(
    'a friend in need has a small arrow, also outside of the frame',
    () async {
      final at = await draw(
        const FightFacts(
          friends: [
            (right: 0.2, up: 0.1, way: null, shown: 1),
            (right: 0, up: 0, way: math.pi / 2, shown: 0.5),
          ],
        ),
      );
      final x = (480 + 0.2 * 651.8).round(), y = (270 - 0.1 * 651.8).round();
      // Its point is over the head, and it is small.
      expect(at(x, y - 3), greaterThan(0xd0d0d0d0));
      expect(at(x, y - 3) & 0xff, inInclusiveRange(205, 230));
      expect(at(x + 12, y - 3), 0);
      expect(at(x, y + 4), 0);
      // The one at the edge comes half and points out of the frame.
      expect(at(960 - 32 - 4, 270) & 0xff, inInclusiveRange(90, 130));
      expect(at(32, 270), 0);
    },
  );

  test('a mark at the edge leaves the game its corners', () {
    for (final w in const [1440.0, 1920.0, 2560.0]) {
      for (var i = 0; i < 360; i++) {
        final p = FightPainter.edgeOf((i - 180) * math.pi / 180, w);
        expect(p.dx, inInclusiveRange(60, w - 60));
        expect(p.dy, inInclusiveRange(60, 930));
        // The hearts, the bar and a long hint, and the cells.
        expect(p.dx < 780 && p.dy < 350, isFalse, reason: '$i $p');
        expect(p.dx > w - 600 && p.dy > 810, isFalse, reason: '$i $p');
      }
    }
  });

  test('each hint of the rules has a text with its keys', () {
    const keys = {
      'small': 'sprint',
      'armour': '',
      'sweep': '',
      'attack': 'attack',
      'dodge': 'sprint',
      'guard': 'guard',
      'parry': 'guard',
      'jump': 'jump',
      'blocks': 'blocks',
      'build': 'guard',
      'bow': 'bow',
    };
    for (final MapEntry(:key, :value) in keys.entries) {
      final text = hintText(key, (a) => '<$a>');
      expect(text, isNotNull, reason: key);
      if (value.isNotEmpty) expect(text, contains('<$value>'));
      expect(hintText(key, (_) => 'Right Click')!.length, lessThan(57));
    }
    expect(hintText('other', (_) => ''), isNull);
  });

  test('the place of the next block has an outline', () async {
    // A square of a cube whose corner 7 has no edge that one sees.
    final at = await draw(
      FightFacts(
        block: (
          // The first one is behind something in its second half.
          edges: [0x0f, 0xff, 0, 0, 0xff, 0xff, 0, 0, 0, 0, 0, 0],
          corners: [
            for (var i = 0; i < 8; i++)
              (right: i & 1 == 0 ? -0.1 : 0.1, up: i & 2 == 0 ? -0.1 : 0.1),
          ],
        ),
      ),
    );
    const off = 0.1 * 651.8;
    expect(at(480 - 30, (270 + off).round()) & 0xff, greaterThan(110));
    expect(at(480 + 30, (270 + off).round()), 0);
    expect(at((480 - off).round(), 270) & 0xff, greaterThan(110));
    expect(at(480 + 30, 270 + 30), 0);
  });

  testWidgets('each thing has a cell, the last one at the same place', (
    tester,
  ) async {
    final model = UiModel()
      ..open('fight')
      ..set('fight', 'slot1', 'icon', 'ui_combat_weaponIcon')
      ..set('fight', 'slot1', 'chosen', true);
    Future<List<Rect>> cells() async {
      final c = UiScreenContext(model.screens['fight']!, (_) {});
      await tester.pumpWidget(
        Directionality(textDirection: TextDirection.ltr, child: FightScreen(c)),
      );
      return [
        for (final n in const ['slot1', 'slot2', 'slot3'])
          if (find.byKey(ValueKey(n)).evaluate().isNotEmpty)
            tester.getRect(find.byKey(ValueKey(n))),
      ];
    }

    final alone = await cells();
    expect(alone.length, 1);
    model
      ..set('fight', 'slot1', 'chosen', false)
      ..set('fight', 'slot2', 'icon', 'ui_icon_bow')
      ..set('fight', 'slot2', 'chosen', false)
      ..set('fight', 'slot3', 'icon', 'ui_icon_dirt')
      ..set('fight', 'slot3', 'chosen', true)
      ..set('fight', 'slot3', 'left', 7.0);
    final three = await cells();
    expect(find.text('7'), findsOneWidget);
    expect(three.length, 3);
    expect(three.last, alone.single);
    expect(three[0].right, lessThan(three[1].left));
    expect(three[1].right, lessThan(three[2].left));
    // The button is at the one in the hands alone.
    final button = find.byType(UiInputGlyph);
    expect(button, findsOneWidget);
    expect(tester.getRect(button).left, greaterThan(three[2].left));
  });

  testWidgets('the screen reads the facts of the model', (tester) async {
    final model = UiModel()
      ..open('fight')
      ..set('fight', 'hand', 'bow', true)
      ..set('fight', 'aim', 'ready', 0.25)
      ..set('fight', 'aim', 'hit', 0.1)
      ..set('fight', 'crit', 'right', 0.1)
      ..set('fight', 'crit', 'age', 0.2)
      ..set('fight', 'warn1', 'way', 2.0)
      ..set('fight', 'friend1', 'way', -1.0)
      ..set('fight', 'friend1', 'shown', 1.0)
      ..set('fight', 'friend2', 'right', 0.1)
      ..set('fight', 'friend2', 'shown', 0.5);
    final c = UiScreenContext(model.screens['fight']!, (_) {});
    final facts = FightFacts.of(c);
    expect((facts.ready, facts.warnings.length), (0.25, 1));
    expect((facts.bow, facts.bar), (true, null));
    expect(
      [for (final f in facts.friends) (f.way, f.right, f.shown)],
      [(-1.0, 0.0, 1.0), (null, 0.1, 0.5)],
    );
    expect((facts.hit, facts.critical?.age), (0.1, 0.2));
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: FightScreen(c)),
    );
    expect(find.byType(CustomPaint), findsOneWidget);
  });
}
