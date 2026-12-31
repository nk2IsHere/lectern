// The screen of a fight: the aim with the cooldown in the middle and the signs
// of attacks and hits. The game draws the hearts, the stamina and the weapon.
import 'dart:math' as math;

import 'package:lectern_mod/lectern_mod.dart';

import 'fight_bar.dart';
import 'fight_hint.dart';
import 'fight_slots.dart';

/// The name of the screen, which the mod's part of the game fills. The table at
/// `FightHud` has its items and keys.
const fightScreen = 'fight';

/// The mod's part beside the game.
final class FightPlayer extends Player {
  final _fight = FightDrawing();

  @override
  List<String> get screens => const [fightScreen];

  @override
  List<String> get pictures => slotTextures;

  @override
  void drawScreen(String name, ScreenValues values, Drawing to) =>
      _fight.draw(values, to);
}

/// Draws the facts of a fight in lengths of a view of 1080 lines. The ages are in
/// seconds and 1 for a sign that is over.
final class FightDrawing {
  final _hint = FightHint();

  void draw(ScreenValues v, Drawing to) {
    if (v.has('bar', 'left')) drawBar(v, to);
    final w = to.width, signs = v.number('signs', 'strength', 1);
    _trail(v, to, w, signs);
    _friends(v, to, w);
    _block(v, to, w);
    _draws(v, to, w, signs);
    _critical(v, to, w);
    _splinters(v, to, w);
    _dust(v, to, w);
    _aim(v, to, w);
    _warnings(v, to, w, signs);
    _mark(v, to, w);
    drawSlots(v, to);
    _hint.draw(v, to);
  }

  /// The length of a way of 1 for each metre of depth, by the view of 45
  /// degrees from top to bottom.
  static const _lens = 540 / 0.41421356;

  /// The place in a view [w] wide for a share of the way to the right, and that
  /// for one of the way up.
  static double _x(double w, double right) => w / 2 + right * _lens;
  static double _y(double up) => 540 - up * _lens;

  // The names of the places along the trail and of the corners of a block, made
  // once.
  static final _ox = <String>[], _oy = <String>[], _v = <String>[];
  static final _ix = <String>[], _iy = <String>[];
  static final _e = [for (var i = 0; i < 12; i++) 'e$i'];
  static final _r = [for (var i = 0; i < 8; i++) 'r$i'];
  static final _u = [for (var i = 0; i < 8; i++) 'u$i'];

  /// The count of the places along the trail.
  static int _places(ScreenValues v) {
    for (var i = 0; ; i++) {
      if (_ox.length == i) {
        // alloc: a longer trail than before
        _ox.add('ox$i');
        _oy.add('oy$i');
        _ix.add('ix$i');
        _iy.add('iy$i');
        _v.add('v$i');
      }
      if (!v.has('sweep', _ox[i])) return i;
    }
  }

  /// A pale sickle along the way of the blade, bright where the blade is and thin
  /// at its ends.
  void _trail(ScreenValues v, Drawing to, double w, double signs) {
    if (!v.has('sweep', 'head')) return;
    // The share of its way that the blade has done, which goes on past 1 while
    // the trail goes out.
    final head = v.number('sweep', 'head'), count = _places(v);
    for (var i = 0; i + 1 < count; i++) {
      // The body of the player hides a part of it.
      if (v.number('sweep', _v[i], 1) <= 0) continue;
      if (v.number('sweep', _v[i + 1], 1) <= 0) continue;
      // The blade came by here this share of its way ago.
      final ago = head - (i + 0.5) / (count - 1);
      if (ago <= 0 || ago >= 0.8) continue;
      final shown = (1 - ago / 0.8) * signs;
      final outerX = _x(w, v.number('sweep', _ox[i]));
      final outerY = _y(v.number('sweep', _oy[i]));
      final nextX = _x(w, v.number('sweep', _ox[i + 1]));
      final nextY = _y(v.number('sweep', _oy[i + 1]));
      to
        ..begin()
        ..moveTo(outerX, outerY)
        ..lineTo(nextX, nextY)
        ..lineTo(
          _x(w, v.number('sweep', _ix[i + 1])),
          _y(v.number('sweep', _iy[i + 1])),
        )
        ..lineTo(
          _x(w, v.number('sweep', _ix[i])),
          _y(v.number('sweep', _iy[i])),
        )
        ..close()
        ..shade(0xf0f6ff, 0.24 * shown)
        ..fill(smooth: false)
        ..shade(0xffffff, 0.35 * shown)
        ..line(outerX, outerY, nextX, nextY, 2.5);
    }
  }

  /// Little crosses fly from the place of a critical hit, as in Minecraft.
  void _critical(ScreenValues v, Drawing to, double w) {
    final since = v.number('crit', 'age', 1);
    if (since > 0.35) return;
    final mx = _x(w, v.number('crit', 'right'));
    final my = _y(v.number('crit', 'up'));
    final t = since / 0.35, size = 3.5 * (1 - t * 0.5);
    for (var i = 0; i < 7; i++) {
      // The directions and the speeds of a fixed row of numbers.
      final a = i * 2.39996, far = 26 + 34 * ((i * 0.618) % 1);
      final x = mx + math.cos(a) * far * (1 - (1 - t) * (1 - t));
      final y = my + (math.sin(a) * far * (1 - (1 - t) * (1 - t)) + 24 * t * t);
      to.shade(0x281e0a, 0.35 * (1 - t));
      _cross(to, x, y, size * 3 + 2.0, size + 2.0);
      to.shade(0xfff8d7, 0.8 * (1 - t));
      _cross(to, x, y, size * 3 + 0.0, size + 0.0);
    }
  }

  /// A cross of a box, [wide] and [high], and of the same one on its side.
  static void _cross(Drawing to, double x, double y, double wide, double high) {
    _box(to, x, y, wide, high);
    _box(to, x, y, high, wide);
  }

  static void _box(Drawing to, double x, double y, double wide, double high) =>
      to.rect(x - wide / 2, y - high / 2, x + wide / 2, y + high / 2);

  /// Sparks fly from a parry, and a short star is in their middle.
  void _sparks(Drawing to, double mx, double my, double since) {
    final t = since / 0.4, light = 1 - t;
    for (var i = 0; i < 9; i++) {
      final a = i * 2.39996 + 0.4, fast = 260 + 260 * ((i * 0.618) % 1);
      // They slow down on their way.
      final far = fast * 0.4 * (1 - light * light * light);
      final dx = math.cos(a), dy = math.sin(a) * 0.8;
      final x = mx + dx * far + 0, y = my + dy * far + 60 * t * t;
      final long = 16 * light + 2;
      if (i.isEven) {
        to.shade(0xfffae4, 0.85 * light);
      } else {
        to.shade(0xffd480, 0.8 * light);
      }
      to.line(x, y, x + dx * long, y + dy * long, 3);
    }
    if (since > 0.12) return;
    final star = 1 - since / 0.12;
    to
      ..shade(0xfffdf0, 0.7 * star)
      ..line(mx - 34 * star, my, mx + 34 * star, my, 5 * star)
      ..line(mx, my - 34 * star, mx, my + 34 * star, 5 * star);
  }

  /// Some dust goes up where the foot comes down after a dodge.
  void _dust(ScreenValues v, Drawing to, double w) {
    final since = v.number('dust', 'age', 1);
    if (since > 0.4) return;
    final mx = _x(w, v.number('dust', 'right'));
    final my = _y(v.number('dust', 'up'));
    final t = since / 0.4, out = 1 - (1 - t) * (1 - t);
    to.shade(0xb0a696, 0.5 * (1 - t));
    for (var i = 0; i < 8; i++) {
      final a = i * 2.39996, far = 18 + 34 * ((i * 0.618) % 1);
      final size = (5.0 + i % 3 * 2) * (1 - 0.4 * t);
      _box(
        to,
        mx + math.cos(a) * far * out,
        my + (math.sin(a) * 9 * out - 16 * out),
        size,
        size,
      );
    }
  }

  /// A few splinters of wood fly from a hit on the shield and fall.
  void _splinters(ScreenValues v, Drawing to, double w) {
    final since = v.number('splinters', 'age', 1);
    if (since > 0.4) return;
    final mx = _x(w, v.number('splinters', 'right'));
    final my = _y(v.number('splinters', 'up'));
    if (v.flag('splinters', 'parry')) return _sparks(to, mx, my, since);
    for (var i = 0; i < 6; i++) {
      final a = i * 2.39996 + 0.7, fast = 190 + 150 * ((i * 0.618) % 1);
      final x = mx + math.cos(a) * fast * since;
      final y =
          my +
          (math.sin(a) * fast * 0.7 * since - 60 * since + 520 * since * since);
      final turn = a + since * (i.isEven ? 11 : -14), long = 6.0 + i % 3 * 3;
      final dx = math.cos(turn) * long, dy = math.sin(turn) * long;
      to
        ..shade(i.isEven ? 0x866038 : 0x624628, 0.9 * (1 - since / 0.4))
        ..line(x - dx, y - dy, x + dx, y + dy, 3.5);
    }
  }

  /// The two corners of each edge of a cube, as the mod counts them.
  static const _edges = [
    (0, 1), (2, 3), (4, 5), (6, 7), //
    (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7),
  ];

  /// A thin outline of the place of the next block, dark as in Minecraft with a
  /// pale line in it that one sees at night. An edge has a bit for each eighth
  /// of it that one sees.
  void _block(ScreenValues v, Drawing to, double w) {
    if (!v.has('block', 'e0')) return;
    to.begin();
    for (var i = 0; i < _edges.length; i++) {
      final (from, last) = _edges[i];
      final seen = v.number('block', _e[i]).toInt();
      if (seen == 0) continue;
      final pr = v.number('block', _r[from]), pu = v.number('block', _u[from]);
      final qr = v.number('block', _r[last]), qu = v.number('block', _u[last]);
      for (var n = 0; n < 8; n++) {
        if (seen >> n & 1 == 0) continue;
        to.moveTo(
          _x(w, pr + (qr - pr) * (n / 8)),
          _y(pu + (qu - pu) * (n / 8)),
        );
        while (n < 7 && seen >> (n + 1) & 1 == 1) {
          n++;
        }
        to.lineTo(
          _x(w, pr + (qr - pr) * ((n + 1) / 8)),
          _y(pu + (qu - pu) * ((n + 1) / 8)),
        );
      }
    }
    to
      ..colour(0x59000000)
      ..stroke(6, roundEnds: true)
      ..colour(0xb3ffffff)
      ..stroke(2.2, roundEnds: true);
  }

  /// A small white arrow over each friend in need, or a larger one at the edge of
  /// the frame on the way to one outside of it.
  void _friends(ScreenValues v, Drawing to, double w) {
    for (final f in const ['friend1', 'friend2', 'friend3']) {
      if (!v.has(f, 'shown')) continue;
      final shown = v.number(f, 'shown'), outside = v.has(f, 'way');
      final way = v.number(f, 'way');
      final (x, y) = outside
          ? edgeOf(way, w)
          : _clear(_x(w, v.number(f, 'right')), _y(v.number(f, 'up')));
      to
        ..push()
        ..shift(x, y)
        ..turn(outside ? way + math.pi : 0)
        ..resize(outside ? 1.3 : 1)
        ..shade(0x140e0a, 0.85 * shown)
        ..shape(_arrowEdge)
        ..shade(0xffffff, 0.85 * shown)
        ..shape(_arrow)
        ..pop();
    }
  }

  /// The arrow of a friend in cells, which points down to the origin.
  static const _arrowCells = [
    '##.......##', '###.....###', '.###...###.', '..###.###..', //
    '...#####...', '....###....', '.....#.....',
  ];
  static final _arrow = _cellsOf(0);
  static final _arrowEdge = Shape.without(_cellsOf(1), _arrow);

  // alloc-setup: the arrow is made once
  /// The cells of the arrow, each [grow] cells wider to all sides.
  static Shape _cellsOf(int grow) {
    const cell = 3.0, high = 7, middle = 5.5;
    final shape = Shape();
    for (var y = 0; y < high; y++) {
      for (final m in RegExp('#+').allMatches(_arrowCells[y])) {
        shape.rect(
          (m.start - middle - grow) * cell,
          (y - high - grow) * cell,
          (m.end - middle + grow) * cell,
          (y + 1 - high + grow) * cell,
        );
      }
    }
    return shape;
  }

  /// The lines of the edge on which the marks lie. The lowest one is over the
  /// subtitles.
  static const _side = 64.0, _top = 64.0, _low = 930.0;

  /// The room of the hearts, the bar and the hint at the upper left, and that of
  /// three cells at the lower right, from its corner of the frame.
  static const _heartsX = 820.0, _heartsY = 380.0;
  static const _weaponX = 620.0, _weaponY = 310.0;

  /// The place of the mark at the edge for one outside of the frame on [way],
  /// the next one along the edge where the game's own signs are.
  static (double x, double y) edgeOf(double way, double w) {
    final sin = math.sin(way), cos = math.cos(way), half = w / 2 - _side;
    final up = cos > 0 ? 540 - _top : _low - 540;
    final k = math.min(
      sin == 0 ? double.infinity : half / sin.abs(),
      cos == 0 ? double.infinity : up / cos.abs(),
    );
    final x = w / 2 + sin * k, y = 540 - cos * k;
    if (x < _heartsX && y < _heartsY) {
      // The way along the edge from the corner tells which end is the next one.
      final far = (x - _side) - (y - _top);
      return far * 2 > (_heartsX - _side) - (_heartsY - _top)
          ? (_heartsX, _top)
          : (_side, _heartsY);
    }
    final right = w - _weaponX, low = 1080 - _weaponY;
    if (x > right && y > low) {
      final far = (w - _side - x) - (_low - y);
      return far * 2 > (w - _side - right) - (_low - low)
          ? (right, _low)
          : (w - _side, low);
    }
    return (x, y);
  }

  /// A place over a head, moved out of the room of the game's own signs.
  static (double x, double y) _clear(double x, double y) =>
      x < _heartsX && y < _heartsY
      ? _heartsX - x < _heartsY - y
            ? (_heartsX, y)
            : (x, _heartsY)
      : (x, y);

  /// A small glint at each bow that is about to shoot.
  void _draws(ScreenValues v, Drawing to, double w, double signs) {
    for (final d in const ['draw1', 'draw2']) {
      if (!v.has(d, 'right')) continue;
      final c = v.number(d, 'close'), long = 4 + 8 * c, thin = long * 0.2;
      to
        ..push()
        ..shift(_x(w, v.number(d, 'right')), _y(v.number(d, 'up')))
        ..turn(c * math.pi / 4)
        ..begin()
        ..moveTo(0, -long)
        ..lineTo(thin, -thin)
        ..lineTo(long, 0)
        ..lineTo(thin, thin)
        ..lineTo(0, long)
        ..lineTo(-thin, thin)
        ..lineTo(-long, 0)
        ..lineTo(-thin, -thin)
        ..close()
        ..shade(0xfff6dc, 0.5 * c * signs)
        ..fill()
        ..pop();
    }
  }

  void _aim(ScreenValues v, Drawing to, double w) {
    final x = w / 2, since = v.number('aim', 'hit', 1);
    const y = 540.0, shade = 0x90101010;
    to.colour(shade);
    _cross(to, x, y, 5 + 3.0, 33 + 3.0);
    // White while a swing would hit an enemy.
    to.colour(v.flag('aim', 'near') ? 0xffffffff : 0xb4ffffff);
    _cross(to, x, y, 5 + 0.0, 33 + 0.0);
    // Four short thin lines at the corners show a hit.
    if (since < 0.1) {
      to.shade(0xffffff, 0.8 * (1 - since / 0.1));
      for (var i = 0; i < 4; i++) {
        final dx = i < 2 ? 1.0 : -1.0, dy = i.isEven ? 1.0 : -1.0;
        to.line(x + dx * 18, y + dy * 18, x + dx * 24, y + dy * 24, 2);
      }
    }
    // With the bow the bar shows the power of the draw, else the share of the
    // cooldown that has passed.
    final bow = v.flag('hand', 'bow');
    final share = bow ? v.number('hand', 'draw') : v.number('aim', 'ready', 1);
    if (bow ? share <= 0 : share >= 1) return;
    final left = x - 34;
    const top = y + 34;
    to
      ..colour(shade)
      ..rect(left - 2, top - 2, left + 68 + 2, top + 10 + 2)
      ..colour(bow && share >= 1 ? 0xffffd060 : 0xebffffff)
      ..rect(left, top, left + 68 * share, top + 10);
  }

  /// A thin arc around the aim, on the side of each attack from outside the
  /// frame, by its angle clockwise from ahead.
  void _warnings(ScreenValues v, Drawing to, double w, double signs) {
    const half = 0.2;
    for (final a in const ['warn1', 'warn2']) {
      if (!v.has(a, 'way')) continue;
      final shown = math.min(1.0, v.number(a, 'age') / 0.15) * 0.35 * signs;
      if (shown <= 0) continue;
      final from = v.number(a, 'way') - math.pi / 2 - half;
      to
        ..shade(0xffffff, shown)
        ..arc(w / 2, 540, 108, from, 2 * half, 2.5);
    }
  }

  /// A small golden arrow points down at the enemy that the player shall hit. For
  /// one outside of the frame it is on a circle around the middle and points
  /// there.
  void _mark(ScreenValues v, Drawing to, double w) {
    if (!v.has('mark', 'age')) return;
    final age = v.number('mark', 'age'), shown = math.min(1.0, age / 0.25);
    // It comes from above and rests there.
    final late = 1 - easeOut(math.min(1, age / 0.35));
    to.push();
    if (v.flag('mark', 'seen')) {
      final x = _x(w, v.number('mark', 'right'));
      final y = _y(v.number('mark', 'up'));
      to.shift(
        math.min(math.max(x, 40), w - 40),
        math.min(math.max(y, 60), 1020) - 26 * late,
      );
    } else {
      to
        ..shift(w / 2, 540)
        ..turn(v.number('mark', 'way'))
        ..shift(0, -190 - 26 * late)
        ..turn(math.pi);
    }
    to
      ..begin()
      ..moveTo(-15, -20)
      ..lineTo(0, -9)
      ..lineTo(15, -20)
      ..lineTo(15, -11)
      ..lineTo(0, 0)
      ..lineTo(-15, -11)
      ..close()
      ..shade(0x140e00, 0.55 * shown)
      ..stroke(5, roundCorners: true)
      ..shade(0xffcd46, 0.95 * shown)
      ..fill()
      ..pop();
  }

  /// The curve of Flutter's `Curves.easeOutCubic`, with its steps, for [t] of 0
  /// to 1.
  static double easeOut(double t) {
    if (t == 0 || t == 1) return t;
    double at(double a, double b, double m) =>
        3 * a * (1 - m) * (1 - m) * m + 3 * b * (1 - m) * m * m + m * m * m;
    var start = 0.0, end = 1.0;
    while (true) {
      final middle = (start + end) / 2, guess = at(0.215, 0.355, middle);
      if ((t - guess).abs() < 0.001) return at(0.61, 1, middle);
      if (guess < t) {
        start = middle;
      } else {
        end = middle;
      }
    }
  }
}
