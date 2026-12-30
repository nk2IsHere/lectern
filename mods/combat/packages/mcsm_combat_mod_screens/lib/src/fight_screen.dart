// The screen of a fight: the aim with the cooldown in the middle and the signs
// of attacks and hits. The game draws the hearts, the stamina and the weapon.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'fight_hint.dart';
import 'fight_slots.dart';

/// The bar of the stamina where the game has none: the share that is `left`, the
/// share up to which it shows the last use, whether all of it was used and the
/// seconds since then.
typedef StaminaBar = ({double left, double spent, bool tired, double beat});

/// A place along the trail of a sweep. The outer and the inner edge are shares of
/// the way to them to the right and up, and [clear] is false where the body of
/// the player hides it.
typedef TrailPlace = ({double ox, double oy, double ix, double iy, bool clear});

/// The outline of a block: for each edge a bit for each eighth of it that one sees,
/// and the shares of the way to the right and up to the corners.
typedef BlockOutline = ({
  List<int> edges,
  List<({double right, double up})> corners,
});

/// The way to a friend in need: the shares of the way to the right and up to the
/// place over the head, or the angle to one outside of the frame, clockwise from
/// ahead, and how much of the mark shows.
typedef FriendMark = ({double right, double up, double? way, double shown});

/// The facts that the screen draws, from the UI model's screen `fight`. The ages
/// are in seconds and 1 for a sign that is over.
@immutable
final class FightFacts {
  const FightFacts({
    this.ready = 1,
    this.near = false,
    this.hit = 1,
    this.bow = false,
    this.draw = 0,
    this.bar,
    this.signs = 1,
    this.warnings = const [],
    this.draws = const [],
    this.friends = const [],
    this.block,
    this.critical,
    this.splinters,
    this.parry = false,
    this.dust,
    this.mark,
    this.head = 0,
    this.trail = const [],
  });

  factory FightFacts.of(UiScreenContext c) => FightFacts(
    ready: c.number('aim', 'ready', 1),
    near: c.flag('aim', 'near'),
    hit: c.number('aim', 'hit', 1),
    bow: c.flag('hand', 'bow'),
    draw: c.number('hand', 'draw'),
    bar: switch (c.value('bar', 'left')) {
      final double left => (
        left: left,
        spent: c.number('bar', 'spent'),
        tired: c.flag('bar', 'tired'),
        beat: c.number('bar', 'beat'),
      ),
      _ => null,
    },
    critical: switch (c.value('crit', 'age')) {
      final double age => (
        right: c.number('crit', 'right'),
        up: c.number('crit', 'up'),
        age: age,
      ),
      _ => null,
    },
    splinters: switch (c.value('splinters', 'age')) {
      final double age => (
        right: c.number('splinters', 'right'),
        up: c.number('splinters', 'up'),
        age: age,
      ),
      _ => null,
    },
    parry: c.flag('splinters', 'parry'),
    dust: switch (c.value('dust', 'age')) {
      final double age => (
        right: c.number('dust', 'right'),
        up: c.number('dust', 'up'),
        age: age,
      ),
      _ => null,
    },
    signs: c.number('signs', 'strength', 1),
    head: c.number('sweep', 'head'),
    trail: c.value('sweep', 'head') == null ? const [] : _trailOf(c),
    draws: [
      for (final d in const ['draw1', 'draw2'])
        if (c.value(d, 'right') case final double right)
          (right: right, up: c.number(d, 'up'), close: c.number(d, 'close')),
    ],
    friends: [
      for (final f in const ['friend1', 'friend2', 'friend3'])
        if (c.value(f, 'shown') case final double shown)
          (
            right: c.number(f, 'right'),
            up: c.number(f, 'up'),
            way: c.value(f, 'way') as double?,
            shown: shown,
          ),
    ],
    block: switch (c.value('block', 'e0')) {
      double() => (
        edges: [for (var i = 0; i < 12; i++) c.number('block', 'e$i').toInt()],
        corners: [
          for (var i = 0; i < 8; i++)
            (right: c.number('block', 'r$i'), up: c.number('block', 'u$i')),
        ],
      ),
      _ => null,
    },
    mark: switch (c.value('mark', 'age')) {
      final double age => (
        seen: c.flag('mark', 'seen'),
        right: c.number('mark', 'right'),
        up: c.number('mark', 'up'),
        way: c.number('mark', 'way'),
        age: age,
      ),
      _ => null,
    },
    warnings: [
      for (final w in const ['warn1', 'warn2'])
        if (c.value(w, 'way') case final double way)
          (way: way, age: c.number(w, 'age')),
    ],
  );

  /// The share of the cooldown that has passed.
  final double ready;

  static List<TrailPlace> _trailOf(UiScreenContext c) => [
    for (var i = 0; c.value('sweep', 'ox$i') != null; i++)
      (
        ox: c.number('sweep', 'ox$i'),
        oy: c.number('sweep', 'oy$i'),
        ix: c.number('sweep', 'ix$i'),
        iy: c.number('sweep', 'iy$i'),
        clear: c.number('sweep', 'v$i', 1) > 0,
      ),
  ];

  /// The trail of a sweep and the share of its way that the blade has done,
  /// which goes on past 1 while the trail goes out.
  final double head;
  final List<TrailPlace> trail;

  /// Whether a swing would hit an enemy, and the age of the last hit.
  final bool near;
  final double hit;

  /// Whether the bow is in the hand, and the power of its draw, 0 to 1.
  final bool bow;
  final double draw;
  final StaminaBar? bar;

  /// The strength of the signs of an attack, 0 to 2.
  final double signs;

  /// The attacks from outside the frame, each by its angle clockwise from ahead
  /// and by its age.
  final List<({double way, double age})> warnings;

  /// The bows in the frame that are about to shoot, each by the shares of the way
  /// to it to the right and up and by the share of the last moment.
  final List<({double right, double up, double close})> draws;

  /// The outline of the place of the next block.
  final BlockOutline? block;

  /// The friends in need whom the player has still to find.
  final List<FriendMark> friends;

  /// The places of the last critical hit and of the last hit on the shield in the
  /// same shares and their ages, or null.
  final ({double right, double up, double age})? critical, splinters, dust;

  /// The enemy that the player shall hit: the place over it, or its angle
  /// clockwise from ahead where it is not [seen], and the seconds of the mark.
  final ({bool seen, double right, double up, double way, double age})? mark;

  /// Whether the last hit on the guard was a parry.
  final bool parry;
}

/// The widget of the screen `fight`.
class FightScreen extends StatelessWidget {
  const FightScreen(this.context, {super.key});
  final UiScreenContext context;

  @override
  Widget build(BuildContext context) {
    final facts = FightFacts.of(this.context);
    final assets = UiTheme.of(context).assets;
    final view = ValueListenableBuilder(
      valueListenable: _loaded,
      builder: (_, _, _) => CustomPaint(
        size: Size.infinite,
        painter: FightPainter(
          facts,
          bar: facts.bar == null ? const [] : _textures(assets),
          ownBar: _lacks[assets] ?? false,
        ),
      ),
    );
    final hint = fightHint(this.context), cells = slotCells(this.context);
    if (hint == null && cells.isEmpty) return view;
    return IgnorePointer(child: Stack(children: [view, ...cells, ?hint]));
  }

  /// Counts the textures of the bar that came. The screen is built again only as
  /// a value of the fight changes, and a player who waits changes none.
  static final _loaded = ValueNotifier(0);

  /// True for a look that does not have a texture of the bar, as that of a
  /// player who has no Season Two.
  static final _lacks = Expando<bool>();

  /// The textures of the bar that are there by now.
  static List<ui.Image?> _textures(UiAssets assets) => [
    for (final t in barTextures) _texture(assets, t),
  ];

  static ui.Image? _texture(UiAssets assets, String name) {
    final image = assets.image(name);
    if (image == null && _lacks[assets] == null) {
      assets.loadImage(name).then((i) {
        if (i == null) _lacks[assets] = true;
        _loaded.value++;
      });
    }
    return image;
  }
}

/// The textures of the bar: its frame, the part that is left, the last use and
/// the sign beside it.
const barTextures = [
  'ui_combat_staminaBarBackground',
  'ui_combat_staminaBarFill',
  'ui_combat_staminaBarFillSpent',
  'ui_combat_staminaBarIcon',
];

/// Draws [facts] in lengths of a view of 1080 lines. The bar takes the textures
/// [bar], in the order of [barTextures], or shapes of the same sizes with
/// [ownBar].
class FightPainter extends CustomPainter {
  FightPainter(this.facts, {this.bar = const [], this.ownBar = false});
  final FightFacts facts;
  final List<ui.Image?> bar;
  final bool ownBar;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (facts.bar case final b?) _bar(canvas, size, b);
    final k = size.height / 1080;
    canvas
      ..save()
      ..scale(k);
    final w = size.width / k;
    _trail(canvas, w);
    _friends(canvas, w);
    _block(canvas, w);
    _draws(canvas, w);
    _critical(canvas, w);
    _splinters(canvas, w);
    _dust(canvas, w);
    _aim(canvas, w);
    _warnings(canvas, w);
    _mark(canvas, w);
    canvas.restore();
  }

  /// The bar of Season Two at its place there [LOCAL S2 ui_combat.scene and the
  /// ui_combat_staminaBar meshes]. The part that is left gets red with its last
  /// half and blinks while the player is tired.
  void _bar(Canvas canvas, Size size, StaminaBar b) {
    if (ownBar) return _shapes(canvas, size, b);
    if (bar.length < barTextures.length) return;
    final units = UiUnits(Offset.zero & size);
    void part(
      ui.Image? image,
      Rect box,
      double low,
      double high, {
      double share = 1,
      Color tint = const Color(0xffffffff),
    }) {
      if (image == null || share <= 0) return;
      final w = image.width.toDouble(), h = image.height.toDouble();
      canvas.drawImageRect(
        image,
        Rect.fromLTRB(0, low * h, w * share, high * h),
        Rect.fromPoints(
          units.at(box.left, box.top),
          units.at(box.left + box.width * share, box.bottom),
        ),
        Paint()
          ..filterQuality = FilterQuality.none
          ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
      );
    }

    const white = Color(0xffffffff), red = Color(0xffff0000);
    final low = math.min(1.0, b.left * 2);
    final frame = b.tired && b.beat % 0.45 < 0.3 ? red : white;
    // Boxes in units of the screen, whose y goes up.
    part(
      bar[0],
      const Rect.fromLTRB(-7.86, 3.51, -2.74, 3.188),
      0.4688,
      0.5316,
      tint: frame,
    );
    part(
      bar[2],
      const Rect.fromLTRB(-7.85, 3.463, -2.73, 3.235),
      0.478,
      0.5225,
      share: b.spent,
    );
    part(
      bar[1],
      const Rect.fromLTRB(-7.838, 3.437, -2.718, 3.229),
      0.4816,
      0.5191,
      share: b.left,
      tint: Color.lerp(red, white, low)!,
    );
    part(
      bar[3],
      const Rect.fromLTRB(-9.04, 3.681, -7.76, 3.04),
      0.2363,
      0.7374,
      tint: frame,
    );
  }

  /// The same bar in shapes of our own: a frame of a light and a dark half
  /// around a black ground, the last use, the part that is left and a bolt.
  void _shapes(Canvas canvas, Size size, StaminaBar b) {
    final units = UiUnits(Offset.zero & size);
    const light = Color(0xfff6e47c), dark = Color(0xffb39a0a);
    const spentLight = Color(0xff766606), spentDark = Color(0xff5a4d06);
    final low = math.min(1.0, b.left * 2);
    final blinks = b.tired && b.beat % 0.45 < 0.3;
    // Red takes the green and the blue out of a colour.
    Color red(Color c, double share) => Color.from(
      alpha: 1,
      red: c.r,
      green: c.g * (1 - share),
      blue: c.b * (1 - share),
    );
    void halves(Rect box, Color top, Color bottom, [double share = 1]) {
      if (share <= 0) return;
      final right = box.left + box.width * share, y = box.center.dy;
      void half(double from, double to, Color c) => canvas.drawRect(
        Rect.fromPoints(units.at(box.left, from), units.at(right, to)),
        Paint()..color = c,
      );
      half(box.top, y, top);
      half(y, box.bottom, bottom);
    }

    final frame = blinks ? 1.0 : 0.0;
    const outer = Rect.fromLTRB(-7.86, 3.51, -2.74, 3.188);
    const inner = Rect.fromLTRB(-7.78, 3.43, -2.82, 3.268);
    const black = Color(0xff000000);
    halves(outer, red(light, frame), red(dark, frame));
    halves(inner, black, black);
    halves(inner, spentLight, spentDark, b.spent);
    halves(inner, red(light, 1 - low), red(dark, 1 - low), b.left);
    const cell = 0.075, x0 = -8.69, y0 = 3.71;
    for (final (y, row) in _bolt.indexed) {
      for (var x = 0; x < row.length; x++) {
        final c = switch (row[x]) {
          'l' => light,
          'm' => const Color(0xffeccb0c),
          'd' => dark,
          _ => null,
        };
        if (c == null) continue;
        canvas.drawRect(
          Rect.fromPoints(
            units.at(x0 + x * cell, y0 - y * cell),
            units.at(x0 + (x + 1) * cell, y0 - (y + 1) * cell),
          ),
          Paint()
            ..isAntiAlias = false
            ..color = red(c, frame),
        );
      }
    }
  }

  /// A bolt of our own, a letter for each pixel.
  static const _bolt = [
    '..lmmd.',
    '..lmd..',
    '.lmmd..',
    '.lmmmmd',
    'lmmmmd.',
    '..lmd..',
    '.lmd...',
    '.ld....',
    'ld.....',
  ];

  /// The length of a way of 1 for each metre of depth, by the view of 45
  /// degrees from top to bottom.
  static const _lens = 540 / 0.41421356;

  /// A pale sickle along the way of the blade, bright where the blade is and thin
  /// at its ends.
  void _trail(Canvas canvas, double w) {
    final t = facts.trail;
    Offset at(double x, double y) => Offset(w / 2 + x * _lens, 540 - y * _lens);
    for (var i = 0; i + 1 < t.length; i++) {
      final a = t[i], b = t[i + 1];
      if (!a.clear || !b.clear) continue;
      // The blade came by here this share of its way ago.
      final ago = facts.head - (i + 0.5) / (t.length - 1);
      if (ago <= 0 || ago >= 0.8) continue;
      final shown = (1 - ago / 0.8) * facts.signs;
      final outer = at(a.ox, a.oy), next = at(b.ox, b.oy);
      final inner = at(a.ix, a.iy), last = at(b.ix, b.iy);
      final piece = Path()
        ..moveTo(outer.dx, outer.dy)
        ..lineTo(next.dx, next.dy)
        ..lineTo(last.dx, last.dy)
        ..lineTo(inner.dx, inner.dy)
        ..close();
      canvas
        ..drawPath(
          piece,
          Paint()
            ..isAntiAlias = false
            ..color = Color.fromRGBO(240, 246, 255, 0.24 * shown),
        )
        ..drawLine(
          outer,
          next,
          Paint()
            ..strokeWidth = 2.5
            ..color = Color.fromRGBO(255, 255, 255, 0.35 * shown),
        );
    }
  }

  /// Little crosses fly from the place of a critical hit, as in Minecraft.
  void _critical(Canvas canvas, double w) {
    final at = facts.critical, since = at?.age ?? 1;
    if (at == null || since > 0.35) return;
    final m = Offset(w / 2 + at.right * _lens, 540 - at.up * _lens);
    final t = since / 0.35, size = 3.5 * (1 - t * 0.5);
    final light = Paint()..color = Color.fromRGBO(255, 248, 215, 0.8 * (1 - t));
    final dark = Paint()..color = Color.fromRGBO(40, 30, 10, 0.35 * (1 - t));
    for (var i = 0; i < 7; i++) {
      // The directions and the speeds of a fixed row of numbers.
      final a = i * 2.39996, far = 26 + 34 * ((i * 0.618) % 1);
      final d = Offset(
        math.cos(a) * far * (1 - (1 - t) * (1 - t)),
        math.sin(a) * far * (1 - (1 - t) * (1 - t)) + 24 * t * t,
      );
      for (final (grow, p) in [(2.0, dark), (0.0, light)]) {
        canvas
          ..drawRect(
            Rect.fromCenter(
              center: m + d,
              width: size * 3 + grow,
              height: size + grow,
            ),
            p,
          )
          ..drawRect(
            Rect.fromCenter(
              center: m + d,
              width: size + grow,
              height: size * 3 + grow,
            ),
            p,
          );
      }
    }
  }

  /// Sparks fly from a parry, and a short star is in their middle.
  void _sparks(Canvas canvas, Offset m, double since) {
    final t = since / 0.4, light = 1 - t;
    for (var i = 0; i < 9; i++) {
      final a = i * 2.39996 + 0.4, fast = 260 + 260 * ((i * 0.618) % 1);
      // They slow down on their way.
      final far = fast * 0.4 * (1 - light * light * light);
      final d = Offset(math.cos(a), math.sin(a) * 0.8);
      final p = m + d * far + Offset(0, 60 * t * t);
      canvas.drawLine(
        p,
        p + d * (16 * light + 2),
        Paint()
          ..strokeWidth = 3
          ..color = i.isEven
              ? Color.fromRGBO(255, 250, 228, 0.85 * light)
              : Color.fromRGBO(255, 212, 128, 0.8 * light),
      );
    }
    if (since > 0.12) return;
    final star = 1 - since / 0.12;
    for (final d in const [Offset(1, 0), Offset(0, 1)]) {
      canvas.drawLine(
        m - d * 34 * star,
        m + d * 34 * star,
        Paint()
          ..strokeWidth = 5 * star
          ..color = Color.fromRGBO(255, 253, 240, 0.7 * star),
      );
    }
  }

  /// Some dust goes up where the foot comes down after a dodge.
  void _dust(Canvas canvas, double w) {
    final at = facts.dust, since = at?.age ?? 1;
    if (at == null || since > 0.4) return;
    final m = Offset(w / 2 + at.right * _lens, 540 - at.up * _lens);
    final t = since / 0.4, out = 1 - (1 - t) * (1 - t);
    for (var i = 0; i < 8; i++) {
      final a = i * 2.39996, far = 18 + 34 * ((i * 0.618) % 1);
      final p =
          m + Offset(math.cos(a) * far * out, math.sin(a) * 9 * out - 16 * out);
      final size = (5.0 + i % 3 * 2) * (1 - 0.4 * t);
      canvas.drawRect(
        Rect.fromCenter(center: p, width: size, height: size),
        Paint()..color = Color.fromRGBO(176, 166, 150, 0.5 * (1 - t)),
      );
    }
  }

  /// A few splinters of wood fly from a hit on the shield and fall.
  void _splinters(Canvas canvas, double w) {
    final at = facts.splinters, since = at?.age ?? 1;
    if (at == null || since > 0.4) return;
    final m = Offset(w / 2 + at.right * _lens, 540 - at.up * _lens);
    if (facts.parry) return _sparks(canvas, m, since);
    for (var i = 0; i < 6; i++) {
      final a = i * 2.39996 + 0.7, fast = 190 + 150 * ((i * 0.618) % 1);
      final p = Offset(
        math.cos(a) * fast * since,
        math.sin(a) * fast * 0.7 * since - 60 * since + 520 * since * since,
      );
      final turn = a + since * (i.isEven ? 11 : -14), long = 6.0 + i % 3 * 3;
      final d = Offset(math.cos(turn), math.sin(turn)) * long;
      canvas.drawLine(
        m + p - d,
        m + p + d,
        Paint()
          ..strokeWidth = 3.5
          ..color = Color.fromRGBO(
            i.isEven ? 134 : 98,
            i.isEven ? 96 : 70,
            i.isEven ? 56 : 40,
            0.9 * (1 - since / 0.4),
          ),
      );
    }
  }

  /// The two corners of each edge of a cube, as the mod counts them.
  static const _edges = [
    (0, 1), (2, 3), (4, 5), (6, 7), //
    (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7),
  ];

  /// A thin outline of the place of the next block, dark as in Minecraft with a
  /// pale line in it that one sees at night.
  void _block(Canvas canvas, double w) {
    final b = facts.block;
    if (b == null) return;
    final path = Path();
    for (var i = 0; i < _edges.length; i++) {
      final (from, to) = _edges[i];
      final seen = b.edges[i];
      final p = b.corners[from], q = b.corners[to];
      Offset at(int part) {
        final u = part / 8;
        return Offset(
          w / 2 + (p.right + (q.right - p.right) * u) * _lens,
          540 - (p.up + (q.up - p.up) * u) * _lens,
        );
      }

      for (var n = 0; n < 8; n++) {
        if (seen >> n & 1 == 0) continue;
        final first = at(n);
        while (n < 7 && seen >> (n + 1) & 1 == 1) {
          n++;
        }
        final last = at(n + 1);
        path
          ..moveTo(first.dx, first.dy)
          ..lineTo(last.dx, last.dy);
      }
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPath(
        path,
        line
          ..strokeWidth = 6
          ..color = const Color(0x59000000),
      )
      ..drawPath(
        path,
        line
          ..strokeWidth = 2.2
          ..color = const Color(0xb3ffffff),
      );
  }

  /// A small white arrow over each friend in need, or a larger one at the edge of
  /// the frame on the way to one outside of it.
  void _friends(Canvas canvas, double w) {
    for (final f in facts.friends) {
      final way = f.way;
      final at = way == null
          ? _clear(Offset(w / 2 + f.right * _lens, 540 - f.up * _lens), w)
          : edgeOf(way, w);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(way == null ? 0 : way + math.pi)
        ..scale(way == null ? 1 : 1.3)
        ..drawPath(
          _arrowEdge,
          Paint()..color = Color.fromRGBO(20, 14, 10, 0.85 * f.shown),
        )
        ..drawPath(
          _arrow,
          Paint()..color = Color.fromRGBO(255, 255, 255, 0.85 * f.shown),
        )
        ..restore();
    }
  }

  /// The arrow of a friend in cells, which points down to the origin.
  static const _arrowCells = [
    '##.......##', '###.....###', '.###...###.', '..###.###..', //
    '...#####...', '....###....', '.....#.....',
  ];
  static final _arrow = _cellsOf(0);
  static final _arrowEdge = Path.combine(
    PathOperation.difference,
    _cellsOf(1),
    _arrow,
  );

  /// The cells of the arrow, each [grow] cells wider to all sides.
  static Path _cellsOf(int grow) {
    const cell = 3.0, high = 7, middle = 5.5;
    final path = Path();
    for (var y = 0; y < high; y++) {
      for (final m in RegExp('#+').allMatches(_arrowCells[y])) {
        path.addRect(
          Rect.fromLTRB(
            (m.start - middle - grow) * cell,
            (y - high - grow) * cell,
            (m.end - middle + grow) * cell,
            (y + 1 - high + grow) * cell,
          ),
        );
      }
    }
    return path;
  }

  /// The lines of the edge on which the marks lie. The lowest one is over the
  /// subtitles.
  static const _side = 64.0, _top = 64.0, _low = 930.0;

  /// The room of the hearts, the bar and the hint at the upper left, and that of
  /// three cells at the lower right, from its corner of the frame.
  static const _hearts = Offset(820, 380), _weapon = Offset(620, 310);

  /// The place of the mark at the edge for one outside of the frame on [way],
  /// the next one along the edge where the game's own signs are.
  static Offset edgeOf(double way, double w) {
    final sin = math.sin(way), cos = math.cos(way), half = w / 2 - _side;
    final up = cos > 0 ? 540 - _top : _low - 540;
    final k = math.min(
      sin == 0 ? double.infinity : half / sin.abs(),
      cos == 0 ? double.infinity : up / cos.abs(),
    );
    final x = w / 2 + sin * k, y = 540 - cos * k;
    if (x < _hearts.dx && y < _hearts.dy) {
      // The way along the edge from the corner tells which end is the next one.
      final far = (x - _side) - (y - _top);
      return far * 2 > (_hearts.dx - _side) - (_hearts.dy - _top)
          ? Offset(_hearts.dx, _top)
          : Offset(_side, _hearts.dy);
    }
    final right = w - _weapon.dx, low = 1080 - _weapon.dy;
    if (x > right && y > low) {
      final far = (w - _side - x) - (_low - y);
      return far * 2 > (w - _side - right) - (_low - low)
          ? Offset(right, _low)
          : Offset(w - _side, low);
    }
    return Offset(x, y);
  }

  /// The place [at] over a head, moved out of the room of the game's own signs.
  static Offset _clear(Offset at, double w) {
    if (at.dx < _hearts.dx && at.dy < _hearts.dy) {
      return _hearts.dx - at.dx < _hearts.dy - at.dy
          ? Offset(_hearts.dx, at.dy)
          : Offset(at.dx, _hearts.dy);
    }
    return at;
  }

  /// A small glint at each bow that is about to shoot.
  void _draws(Canvas canvas, double w) {
    for (final d in facts.draws) {
      final at = Offset(w / 2 + d.right * _lens, 540 - d.up * _lens);
      final c = d.close, long = 4 + 8 * c, thin = long * 0.2;
      final star = Path()..moveTo(0, -long);
      for (final (x, y) in [
        (thin, -thin), (long, 0.0), (thin, thin), (0.0, long), //
        (-thin, thin), (-long, 0.0), (-thin, -thin),
      ]) {
        star.lineTo(x, y);
      }
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(c * math.pi / 4)
        ..drawPath(
          star..close(),
          Paint()..color = Color.fromRGBO(255, 246, 220, 0.5 * c * facts.signs),
        )
        ..restore();
    }
  }

  void _aim(Canvas canvas, double w) {
    final m = Offset(w / 2, 540), since = facts.hit;
    final shade = Paint()..color = const Color(0x90101010);
    final light = Paint()
      ..color = facts.near ? const Color(0xffffffff) : const Color(0xb4ffffff);
    void cross(double grow, Paint p) => canvas
      ..drawRect(
        Rect.fromCenter(center: m, width: 5 + grow, height: 33 + grow),
        p,
      )
      ..drawRect(
        Rect.fromCenter(center: m, width: 33 + grow, height: 5 + grow),
        p,
      );
    cross(3, shade);
    cross(0, light);
    // Four short thin lines at the corners show a hit.
    if (since < 0.1) {
      final p = Paint()
        ..color = Color.fromRGBO(255, 255, 255, 0.8 * (1 - since / 0.1))
        ..strokeWidth = 2;
      for (final (x, y) in const [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
        final d = Offset(x + 0.0, y + 0.0);
        canvas.drawLine(m + d * 18, m + d * 24, p);
      }
    }
    // With the bow the bar shows the power of the draw.
    final bow = facts.bow, share = bow ? facts.draw : facts.ready;
    if (bow ? share <= 0 : share >= 1) return;
    final bar = Rect.fromLTWH(m.dx - 34, m.dy + 34, 68, 10);
    canvas
      ..drawRect(bar.inflate(2), shade)
      ..drawRect(
        Rect.fromLTWH(bar.left, bar.top, bar.width * share, bar.height),
        Paint()
          ..color = bow && share >= 1
              ? const Color(0xffffd060)
              : const Color(0xebffffff),
      );
  }

  /// A thin arc around the aim, on the side of each attack from outside the
  /// frame.
  void _warnings(Canvas canvas, double w) {
    const radius = 108.0, half = 0.2;
    for (final a in facts.warnings) {
      final shown = math.min(1.0, a.age / 0.15) * 0.35 * facts.signs;
      if (shown <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(w / 2, 540), radius: radius),
        a.way - math.pi / 2 - half,
        2 * half,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Color.fromRGBO(255, 255, 255, shown),
      );
    }
  }

  /// A small golden arrow points down at the enemy that the player shall hit. For
  /// one outside of the frame it is on a circle around the middle and points
  /// there.
  void _mark(Canvas canvas, double w) {
    final m = facts.mark;
    if (m == null) return;
    final shown = math.min(1.0, m.age / 0.25);
    // It comes from above and rests there.
    final late = 1 - Curves.easeOutCubic.transform(math.min(1, m.age / 0.35));
    canvas.save();
    if (m.seen) {
      final x = (w / 2 + m.right * _lens).clamp(40.0, w - 40);
      final y = (540 - m.up * _lens).clamp(60.0, 1020.0);
      canvas.translate(x, y - 26 * late);
    } else {
      canvas
        ..translate(w / 2, 540)
        ..rotate(m.way)
        ..translate(0, -190 - 26 * late)
        ..rotate(math.pi);
    }
    final arrow = Path()
      ..moveTo(-15, -20)
      ..lineTo(0, -9)
      ..lineTo(15, -20)
      ..lineTo(15, -11)
      ..lineTo(0, 0)
      ..lineTo(-15, -11)
      ..close();
    canvas
      ..drawPath(
        arrow,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 5
          ..color = Color.fromRGBO(20, 14, 0, 0.55 * shown),
      )
      ..drawPath(
        arrow,
        Paint()..color = Color.fromRGBO(255, 205, 70, 0.95 * shown),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(FightPainter old) =>
      !identical(old.facts, facts) || !identical(old.bar, bar);
}
