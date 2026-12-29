import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_combat_mod_screens/mcsm_combat_mod_screens.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

void main() {
  /// The pixels of [facts] in a view of 960 by 540.
  Future<int Function(int x, int y)> draw(FightFacts facts) async {
    final r = ui.PictureRecorder();
    FightPainter(facts).paint(Canvas(r), const Size(960, 540));
    final image = await r.endRecording().toImage(960, 540);
    final bytes = (await image.toByteData())!;
    return (x, y) => bytes.getUint32((y * 960 + x) * 4);
  }

  test('the aim, the slot and the hearts are in their places', () async {
    final at = await draw(const FightFacts(hearts: 9.5, ready: 0.5));
    // The middle of the cross, and nothing beside it.
    expect(at(480, 270) & 0xff, greaterThan(150));
    expect(at(480, 220), 0);
    // The bar of the cooldown is half full.
    expect(at(480 - 14, 270 + 19) & 0xff, greaterThan(200));
    expect(at(480 + 14, 270 + 19) & 0xff, lessThan(180));
    // The frame of the slot is white.
    expect(at(480 - 23 - 2, 503), 0xffffffff);
    // The ninth heart is red and the right half of the tenth is dark.
    const step = 14.5, first = 480 - 72.5, row = 480 - 32 + 6;
    int heart(int i, double x) => at((first + i * step + x).round(), row);
    expect(heart(8, 9) >>> 24, greaterThan(180));
    expect(heart(9, 9) >>> 24, lessThan(90));
  });

  test('a full cooldown has no bar', () async {
    final at = await draw(const FightFacts());
    expect(at(480 - 14, 270 + 19), 0);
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

  test('the bar of the stamina is as long as what is left', () async {
    final at = await draw(const FightFacts(stamina: 0.55, spent: 0.55));
    const row = 480 - 14 + 3;
    int red(int x) => at(x, row) >>> 24;
    expect(red(480 - 60), greaterThan(150));
    expect(red(480 + 4), greaterThan(150));
    expect(red(480 + 20), lessThan(90));
  });

  test('a bow that is about to shoot has a glint at its place', () async {
    final at = await draw(
      const FightFacts(draws: [(right: 0.2, up: 0.1, close: 1)]),
    );
    final x = (480 + 0.2 * 651.8).round(), y = (270 - 0.1 * 651.8).round();
    expect(at(x, y) & 0xff, inInclusiveRange(90, 140));
    expect(at(960 - x, y), 0);
  });

  test('the last use of the stamina shows dark in the bar', () async {
    final at = await draw(const FightFacts(stamina: 0.3, spent: 0.7));
    const row = 480 - 14 + 3;
    final used = at(480 + 10, row) >>> 24, left = at(480 - 60, row) >>> 24;
    expect(used, inInclusiveRange(100, 170));
    expect(left, greaterThan(190));
  });

  test('each thing of the player has a slot', () async {
    final at = await draw(const FightFacts(shield: true, bow: true, slot: 1));
    // The sword and the bow from the middle, and the shield on the left.
    bool filled(int x) => at(x, 500) & 0xff > 0;
    expect([filled(457), filled(503), filled(398)], everyElement(isTrue));
    expect(at(480 + 46 + 1, 500), 0xffffffff);
  });

  testWidgets('the screen reads the facts of the model', (tester) async {
    final model = UiModel()
      ..open('fight')
      ..set('fight', 'player', 'hearts', 7.0)
      ..set('fight', 'player', 'stamina', 0.5)
      ..set('fight', 'aim', 'ready', 0.25)
      ..set('fight', 'aim', 'hit', 0.1)
      ..set('fight', 'hand', 'slot', 1.0)
      ..set('fight', 'crit', 'right', 0.1)
      ..set('fight', 'crit', 'age', 0.2)
      ..set('fight', 'warn1', 'way', 2.0);
    final c = UiScreenContext(model.screens['fight']!, (_) {});
    final facts = FightFacts.of(c);
    expect((facts.hearts, facts.ready, facts.warnings.length), (7, 0.25, 1));
    expect((facts.stamina, facts.tired, facts.slot), (0.5, false, 1));
    expect((facts.hit, facts.critical?.age), (0.1, 0.2));
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: FightScreen(c)),
    );
    expect(find.byType(CustomPaint), findsOneWidget);
  });
}
