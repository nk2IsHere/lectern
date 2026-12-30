import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_combat_mod_screens/mcsm_combat_mod_screens.dart';
import 'package:mcsm_combat_mod_screens/src/fight_bar.dart' show barTextures;
import 'package:mcsm_ui/mcsm_ui.dart' show DrawingBrush;

/// The values of the screen `fight` by item and key, as `FightHud` gives them.
typedef Facts = Map<String, Map<String, Object>>;

final class _Orders implements PlayerOrders {
  @override
  void noSuchMethod(Invocation invocation) {}
}

final class _Source implements ScreenSource {
  _Source(this.facts);
  final Facts facts;

  @override
  void write(ValuesWriter to, int version) {
    to.whole();
    for (final MapEntry(key: item, value: values) in facts.entries) {
      to.item(item);
      for (final MapEntry(:key, :value) in values.entries) {
        switch (value) {
          case final num n:
            to.number(key, n.toDouble());
          case final bool b:
            to.flag(key, value: b);
          default:
            to.text(key, '$value');
        }
      }
    }
  }
}

/// The drawing of [facts] in a view of 960 by 540, in which a pad is in use with
/// [pad] and the look has no textures of the bar with [ownBar].
(DrawnList, DrawnNames) drawingOf(
  Facts facts, {
  bool pad = false,
  bool ownBar = false,
}) {
  final host = PlayerHost.direct(
    FightPlayer.new,
    _Orders(),
    folders: const ModFolders(own: '', data: '', cache: ''),
    log: fail,
  );
  addTearDown(host.leave);
  if (ownBar) barTextures.forEach(host.missing);
  final list = DrawnList();
  host.draw(
    0,
    list,
    _Source(facts),
    width: 960,
    height: 540,
    pad: pad,
    time: 0,
  );
  return (list, host.names);
}

/// The orders of the kind [order] in [list] with their values.
List<List<double>> ordersOf(DrawnList list, int order) => [
  for (var at = 1; at < list.length; at = DrawnList.after(list.words, at))
    if (list.words[at].toInt() == order)
      list.words.sublist(at + 1, at + 1 + DrawOp.counts[order]),
];

void main() {
  /// The pixels of [facts], without the texts, buttons and pictures.
  Future<int Function(int x, int y)> draw(
    Facts facts, {
    bool ownBar = false,
  }) async {
    final (list, names) = drawingOf(facts, ownBar: ownBar);
    final r = ui.PictureRecorder(), canvas = Canvas(r);
    final brush = DrawingBrush(names, arrived: () {}, missing: (_) {});
    for (var i = 0; i < list.count; i++) {
      if (!list[i].isWidget) brush.draw(canvas, list, list[i], 0.5);
    }
    final image = await r.endRecording().toImage(960, 540);
    final bytes = (await image.toByteData())!;
    return (x, y) => bytes.getUint32((y * 960 + x) * 4);
  }

  test('the aim is in the middle and nothing else of its own', () async {
    final at = await draw({
      'aim': {'ready': 0.5},
    });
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
    final at = await draw({});
    expect(at(480 - 14, 270 + 19), 0);
  });

  test('without the textures the bar has shapes of its own', () async {
    const facts = {
      'bar': {'left': 0.5, 'spent': 0.75, 'tired': false, 'beat': 0},
    };
    // In the units of the game's screen, as the textures lie.
    int colour(int Function(int, int) at, double share) =>
        at(
          (480 + (-7.78 + 4.96 * share) * 540 / 10.795).round(),
          (270 - 3.38 * 540 / 10.795).round(),
        ) >>
        8;

    final at = await draw(facts, ownBar: true);
    expect(colour(at, 0.25), 0xf6e47c);
    expect(colour(at, 0.6), 0x766606);
    expect(colour(at, 0.9), 0x000000);
    // Red with the last half.
    final low = await draw({
      'bar': {'left': 0.1, 'spent': 0.1, 'tired': false, 'beat': 0},
    }, ownBar: true);
    expect(colour(low, 0.05) >> 8 & 0xff, lessThan(0x40));
    // No textures and no word that they are missing draws none.
    expect(colour(await draw(facts), 0.25), 0);
  });

  test('the bar of the textures is as long as what is left', () {
    final (list, names) = drawingOf({
      'bar': {'left': 0.6, 'spent': 0.8, 'tired': false, 'beat': 0},
    });
    final parts = {
      for (final p in ordersOf(list, DrawOp.picture))
        names.texts[p[0].toInt()]: p,
    };
    expect(parts.keys, unorderedEquals(barTextures));
    // The bar begins 7.84 units left of the middle and is 5.12 units long, on
    // a view of 10.795 units.
    for (final (name, share) in [
      (barTextures[1], 0.6),
      (barTextures[2], 0.8),
    ]) {
      final p = parts[name]!;
      expect(p[7], share, reason: 'the share of the texture');
      expect(p[3] - p[1], closeTo(5.12 * share * 540 / 10.795, 1e-9));
    }
  });

  test('a warning is a pale thin arc on the side of the attack', () async {
    final at = await draw({
      'warn1': {'way': math.pi / 2, 'age': 0.5},
    });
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
    final at = await draw({
      'signs': {'strength': 0},
      'warn1': {'way': math.pi / 2, 'age': 0.5},
      'draw1': {'right': 0.2, 'up': 0.1, 'close': 1},
    });
    expect(at(480 + 54, 270), 0);
    expect(at((480 + 0.2 * 651.8).round(), (270 - 0.1 * 651.8).round()), 0);
  });

  test('the trail of a sweep is pale and follows the blade', () async {
    Facts sweep(double head) => {
      'sweep': {
        'head': head,
        for (var i = 0; i < 11; i++) ...{
          'ox$i': (i - 5) * 0.05,
          'oy$i': 0.05,
          'ix$i': (i - 5) * 0.05,
          'iy$i': 0.1,
          'v$i': i == 5 ? 0 : 1,
        },
      },
    };
    final at = await draw(sweep(0.75));
    int shown(int i) =>
        at((480 + (i - 4.5) * 0.05 * 651.8).round(), (270 - 49).round()) & 0xff;
    expect(shown(6), inInclusiveRange(20, 90));
    expect(shown(1), lessThan(shown(6)));
    expect(shown(9), 0, reason: 'the blade is not there yet');
    expect(shown(5), 0, reason: 'behind the player');
    final over = await draw(sweep(1.8));
    expect(over((480 + 1.5 * 0.05 * 651.8).round(), 221), 0);
  });

  test('a bow that is about to shoot has a glint at its place', () async {
    final at = await draw({
      'draw1': {'right': 0.2, 'up': 0.1, 'close': 1},
    });
    final x = (480 + 0.2 * 651.8).round(), y = (270 - 0.1 * 651.8).round();
    expect(at(x, y) & 0xff, inInclusiveRange(90, 140));
    expect(at(960 - x, y), 0);
  });

  test(
    'a friend in need has a small arrow, also outside of the frame',
    () async {
      final at = await draw({
        'friend1': {'right': 0.2, 'up': 0.1, 'shown': 1},
        'friend2': {'way': math.pi / 2, 'shown': 0.5},
      });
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
        final (x, y) = FightDrawing.edgeOf((i - 180) * math.pi / 180, w);
        expect(x, inInclusiveRange(60, w - 60));
        expect(y, inInclusiveRange(60, 930));
        // The hearts, the bar and a long hint, and the cells.
        expect(x < 780 && y < 350, isFalse, reason: '$i $x $y');
        expect(x > w - 600 && y > 810, isFalse, reason: '$i $x $y');
      }
    }
  });

  test('the curve of the mark is the one of Flutter', () {
    for (var i = 0; i <= 1000; i++) {
      final t = i / 1000;
      expect(FightDrawing.easeOut(t), Curves.easeOutCubic.transform(t));
    }
  });

  test('each hint of the rules has a text with its keys', () {
    const keys = {
      'small': 'sprint',
      'spider': 'sprint',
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

  test('a hint is a note with the input in use or with words of its own', () {
    String? note(Facts facts, {bool pad = false}) {
      final (list, names) = drawingOf(facts, pad: pad);
      final notes = ordersOf(list, DrawOp.note);
      return notes.isEmpty ? null : names.texts[notes.single[0].toInt()];
    }

    final keys = note({
      'hint': {'name': 'jump', 'age': 1, 'left': 2},
    })!;
    expect(keys, startsWith(Drawing.label(InputDevice.key, 32, fight: true)));
    final pad = note({
      'hint': {'name': 'jump', 'age': 1, 'left': 2},
    }, pad: true);
    expect(pad, startsWith(Drawing.label(InputDevice.pad, 0, fight: true)));
    expect(
      note({
        'hint': {'name': 'friends', 'text': 'Help them.', 'age': 1, 'left': 2},
      }),
      'Help them.',
    );
    expect(
      note({
        'hint': {'name': 'other', 'age': 1, 'left': 2},
      }),
      isNull,
    );
  });

  test('the place of the next block has an outline', () async {
    // A square of a cube whose corner 7 has no edge that one sees. The first
    // edge is behind something in its second half.
    const edges = [0x0f, 0xff, 0, 0, 0xff, 0xff, 0, 0, 0, 0, 0, 0];
    final at = await draw({
      'block': {
        for (final (i, e) in edges.indexed) 'e$i': e,
        for (var i = 0; i < 8; i++) ...{
          'r$i': i & 1 == 0 ? -0.1 : 0.1,
          'u$i': i & 2 == 0 ? -0.1 : 0.1,
        },
      },
    });
    const off = 0.1 * 651.8;
    expect(at(480 - 30, (270 + off).round()) & 0xff, greaterThan(110));
    expect(at(480 + 30, (270 + off).round()), 0);
    expect(at((480 - off).round(), 270) & 0xff, greaterThan(110));
    expect(at(480 + 30, 270 + 30), 0);
  });

  test('each thing has a cell, the last one at the same place', () {
    /// The cells from left to right, the texts and the buttons.
    (List<Rect>, List<String>, List<List<double>>) cells(Facts facts) {
      final (list, names) = drawingOf(facts);
      return (
        {
          for (final p in ordersOf(list, DrawOp.picture))
            if (p[3] - p[1] > 60) Rect.fromLTRB(p[1], p[2], p[3], p[4]),
        }.toList(),
        [
          for (final t in ordersOf(list, DrawOp.words))
            names.texts[t[0].toInt()],
        ],
        ordersOf(list, DrawOp.button),
      );
    }

    final (alone, _, _) = cells({
      'slot1': {'icon': 'ui_combat_weaponIcon', 'chosen': true},
    });
    expect(alone.length, 1);
    final (three, texts, buttons) = cells({
      'slot1': {'icon': 'ui_combat_weaponIcon', 'chosen': false},
      'slot2': {'icon': 'ui_icon_bow', 'chosen': false},
      'slot3': {'icon': 'ui_icon_dirt', 'chosen': true, 'left': 7},
    });
    expect(texts, ['7']);
    expect(three.length, 3);
    expect(three.last, alone.single);
    expect(three[0].right, lessThan(three[1].left));
    expect(three[1].right, lessThan(three[2].left));
    // The button is at the one in the hands alone.
    expect(buttons.single[3], greaterThan(three[2].left));
  });
}
