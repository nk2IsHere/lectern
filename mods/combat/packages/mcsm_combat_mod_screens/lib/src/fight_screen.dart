// The screen of a fight: hearts, stamina and slots at the bottom, the aim with
// the cooldown in the middle and the warnings around it.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'pixels.dart';

/// The facts that the screen draws, from the UI model's screen `fight`. The ages
/// are in seconds and 1 for a sign that is over.
@immutable
final class FightFacts {
  const FightFacts({
    this.hearts = 10,
    this.most = 10,
    this.lost = 1,
    this.stamina = 1,
    this.spent = 1,
    this.tired = false,
    this.beat = 0,
    this.ready = 1,
    this.near = false,
    this.hit = 1,
    this.slot = 0,
    this.shield = false,
    this.bow = false,
    this.up = 0,
    this.draw = 0,
    this.signs = 1,
    this.warnings = const [],
    this.draws = const [],
    this.critical,
  });

  factory FightFacts.of(UiScreenContext c) => FightFacts(
    hearts: c.number('player', 'hearts', 10),
    most: c.number('player', 'most', 10),
    lost: c.number('player', 'lost', 1),
    stamina: c.number('player', 'stamina', 1),
    spent: c.number('player', 'spent'),
    tired: c.flag('player', 'tired'),
    beat: c.number('player', 'beat'),
    ready: c.number('aim', 'ready', 1),
    near: c.flag('aim', 'near'),
    hit: c.number('aim', 'hit', 1),
    slot: c.number('hand', 'slot').round(),
    shield: c.flag('hand', 'shield'),
    bow: c.flag('hand', 'bow'),
    up: c.number('hand', 'up'),
    draw: c.number('hand', 'draw'),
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

  /// The hearts, the most of them and the age of the last loss.
  final double hearts, most, lost;

  /// The share of the stamina that is left, the share up to which the bar shows
  /// the last use, whether all of it was used and the seconds since then.
  final double stamina, spent;
  final bool tired;
  final double beat;

  /// The share of the cooldown that has passed.
  final double ready;

  /// Whether a swing would hit an enemy, and the age of the last hit.
  final bool near;
  final double hit;

  /// The slot in the hand, 0 for the sword and 1 for the bow, and whether the
  /// player has a shield and a bow.
  final int slot;
  final bool shield, bow;

  /// How far the shield is up and the power of the draw, 0 to 1.
  final double up, draw;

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
  Widget build(BuildContext _) => CustomPaint(
    size: Size.infinite,
    painter: FightPainter(FightFacts.of(context)),
  );
}

/// Draws [facts] in lengths of a view of 1080 lines.
class FightPainter extends CustomPainter {
  FightPainter(this.facts);
  final FightFacts facts;

  static const _slot = 92.0, _pixel = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final k = size.height / 1080;
    canvas
      ..save()
      ..scale(k);
    final w = size.width / k;
    _bottom(canvas, w);
    _draws(canvas, w);
    _critical(canvas, w);
    _aim(canvas, w);
    _warnings(canvas, w);
    canvas.restore();
  }

  void _bottom(Canvas canvas, double w) {
    const top = 1080 - 120.0, inset = (_slot - 16 * _pixel) / 2;
    void slot(double left, PixelArt art, {bool on = false, double lift = 0}) {
      final r = Rect.fromLTWH(left, top - lift, _slot, _slot);
      canvas
        ..drawRect(r, Paint()..color = const Color(0x96141418))
        ..drawRect(
          r.inflate(on ? 2 : 0),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = on ? 6 : 4
            ..color = on ? const Color(0xffffffff) : const Color(0xa0707078),
        );
      art.paint(canvas, r.topLeft + const Offset(inset, inset), _pixel);
    }

    // The sword and the bow beside each other, the shield on the left as in the
    // other hand.
    final f = facts, count = f.bow ? 2 : 1;
    final x = w / 2 - count * _slot / 2;
    if (f.shield) {
      slot(x - _slot - 26, shieldArt, on: f.up > 0.5, lift: 8 * f.up);
    }
    if (f.bow && f.slot == 0) slot(x + _slot, bowArt);
    slot(x, swordArt, on: f.slot == 0);
    if (f.bow && f.slot == 1) slot(x + _slot, bowArt, on: true);
    final n = math.max(1, facts.most.ceil());
    const step = 7 * _pixel + 1;
    final x0 = w / 2 - n * step / 2, since = facts.lost;
    for (var i = 0; i < n; i++) {
      final left = facts.hearts - i;
      var at = Offset(x0 + i * step, top - 64);
      // The hearts shake after a loss.
      if (since < 0.4) {
        at += Offset(0, math.sin((since * 9 + i * 0.37) * 2 * math.pi) * 4);
      }
      heartArt.paint(canvas, at, _pixel, dark: const Color(0xff3c2828));
      if (left <= 0) continue;
      canvas.save();
      if (left < 1) {
        canvas.clipRect(at & const Size(3.5 * _pixel, 7 * _pixel));
      }
      heartArt.paint(canvas, at, _pixel);
      canvas.restore();
    }
    _stamina(canvas, Rect.fromLTWH(x0, top - 28, n * step - 1, 12));
  }

  /// The bar of the stamina. It gets red with the last half, the part of the
  /// last use goes out of it slowly, and it shakes while Jesse is tired.
  void _stamina(Canvas canvas, Rect bar) {
    final t = facts.beat;
    var at = bar;
    if (facts.tired) at = at.translate(math.sin(t * 40) * 2, 0);
    final low = math.min(1.0, facts.stamina * 2);
    final blinks = facts.tired && t * 3 % 1 < 0.5;
    canvas
      ..drawRect(
        at.inflate(3),
        Paint()
          ..color = blinks ? const Color(0xffff2814) : const Color(0xc8101010),
      )
      ..drawRect(at, Paint()..color = const Color(0xff1c1a20));
    void part(double share, Color c) => canvas.drawRect(
      Rect.fromLTWH(at.left, at.top, at.width * share, at.height),
      Paint()..color = c,
    );
    if (facts.spent > facts.stamina) part(facts.spent, const Color(0xff8a6a34));
    part(
      facts.stamina,
      Color.lerp(const Color(0xffe03018), const Color(0xffe8b828), low)!,
    );
    // Notches as in the row of hearts.
    final notch = Paint()..color = const Color(0x60101010);
    for (var i = 1; i < 10; i++) {
      canvas.drawRect(
        Rect.fromLTWH(at.left + at.width * i / 10 - 1, at.top, 2, at.height),
        notch,
      );
    }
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
    final bow = facts.slot == 1, share = bow ? facts.draw : facts.ready;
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
  bool shouldRepaint(FightPainter old) => !identical(old.facts, facts);
}
