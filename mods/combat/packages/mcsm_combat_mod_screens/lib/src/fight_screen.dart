// The screen of a fight: the aim with the cooldown in the middle and the signs
// of attacks and hits. The game draws the hearts, the stamina and the weapon.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// The bar of the stamina where the game has none: the share that is `left`, the
/// share up to which it shows the last use, whether all of it was used and the
/// seconds since then.
typedef StaminaBar = ({double left, double spent, bool tired, double beat});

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
    this.critical,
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
    signs: c.number('signs', 'strength', 1),
    draws: [
      for (final d in const ['draw1', 'draw2'])
        if (c.value(d, 'right') case final double right)
          (right: right, up: c.number(d, 'up'), close: c.number(d, 'close')),
    ],
    warnings: [
      for (final w in const ['warn1', 'warn2'])
        if (c.value(w, 'way') case final double way)
          (way: way, age: c.number(w, 'age')),
    ],
  );

  /// The share of the cooldown that has passed.
  final double ready;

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

  /// The place of the last critical hit in the same shares and its age, or null.
  final ({double right, double up, double age})? critical;
}

/// The widget of the screen `fight`.
class FightScreen extends StatelessWidget {
  const FightScreen(this.context, {super.key});
  final UiScreenContext context;

  @override
  Widget build(BuildContext context) {
    final facts = FightFacts.of(this.context);
    return CustomPaint(
      size: Size.infinite,
      painter: FightPainter(
        facts,
        bar: facts.bar == null
            ? const []
            : _textures(UiTheme.of(context).assets),
      ),
    );
  }

  /// The textures of the bar that are there by now. The screen is built again in
  /// each frame of a fight, and one that is on its way comes with a later one.
  static List<ui.Image?> _textures(UiAssets assets) => [
    for (final t in barTextures) _texture(assets, t),
  ];

  static ui.Image? _texture(UiAssets assets, String name) {
    final image = assets.image(name);
    if (image == null) assets.loadImage(name);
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
/// [bar], in the order of [barTextures].
class FightPainter extends CustomPainter {
  FightPainter(this.facts, {this.bar = const []});
  final FightFacts facts;
  final List<ui.Image?> bar;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (facts.bar case final b?) _bar(canvas, size, b);
    final k = size.height / 1080;
    canvas
      ..save()
      ..scale(k);
    final w = size.width / k;
    _draws(canvas, w);
    _critical(canvas, w);
    _aim(canvas, w);
    _warnings(canvas, w);
    canvas.restore();
  }

  /// The bar of Season Two at its place there [LOCAL S2 ui_combat.scene and the
  /// ui_combat_staminaBar meshes]. The part that is left gets red with its last
  /// half and blinks while the player is tired.
  void _bar(Canvas canvas, Size size, StaminaBar b) {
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

  /// The length of a way of 1 for each metre of depth, by the view of 45
  /// degrees from top to bottom.
  static const _lens = 540 / 0.41421356;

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

  @override
  bool shouldRepaint(FightPainter old) =>
      !identical(old.facts, facts) || !identical(old.bar, bar);
}
