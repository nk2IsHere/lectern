// The screen of a fight: hearts, stamina and slots at the bottom, the aim with
// the cooldown in the middle and the warnings around it.
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'pixels.dart';

/// The facts that the screen draws, from the UI model's screen `fight`.
@immutable
final class FightFacts {
  const FightFacts({
    this.hearts = 10,
    this.most = 10,
    this.stamina = 1,
    this.tired = false,
    this.ready = 1,
    this.near = false,
    this.warnings = const [],
    this.draws = const [],
    this.critical,
  });

  factory FightFacts.of(UiScreenContext c) => FightFacts(
    hearts: c.number('player', 'hearts', 10),
    most: c.number('player', 'most', 10),
    stamina: c.number('player', 'stamina', 1),
    tired: c.flag('player', 'tired'),
    ready: c.number('aim', 'ready', 1),
    near: c.flag('aim', 'near'),
    critical: switch (c.value('crit', 'right')) {
      final double right => (right: right, up: c.number('crit', 'up')),
      _ => null,
    },
    draws: [
      for (final d in const ['draw1', 'draw2', 'draw3', 'draw4'])
        if (c.value(d, 'right') case final double right)
          (right: right, up: c.number(d, 'up'), close: c.number(d, 'close')),
    ],
    warnings: [
      for (final w in const ['warn1', 'warn2', 'warn3', 'warn4'])
        if (c.value(w, 'way') case final double way)
          (way: way, close: c.number(w, 'close')),
    ],
  );

  final double hearts, most;

  /// The share of the stamina that is left, and whether all of it was used.
  final double stamina;
  final bool tired;

  /// The share of the cooldown that has passed.
  final double ready;

  /// Whether a swing would hit an enemy.
  final bool near;

  /// The attacks from outside the frame, each by its angle clockwise from ahead
  /// and by the share of its time.
  final List<({double way, double close})> warnings;

  /// The bows that are drawn in the frame, each by the shares of the way to it
  /// to the right and up and by the share of its time.
  final List<({double right, double up, double close})> draws;

  /// The place of the last critical hit in the same shares, or null.
  final ({double right, double up})? critical;
}

/// The widget of the screen `fight`.
class FightScreen extends StatefulWidget {
  const FightScreen(this.context, {super.key});
  final UiScreenContext context;

  @override
  State<FightScreen> createState() => _FightScreenState();
}

class _FightScreenState extends State<FightScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _repaint = ValueNotifier(0);

  /// The seconds since the last hit and since the last loss of a heart.
  double _sinceHit = 9, _sinceLoss = 9;
  Duration _last = Duration.zero;
  double _hits = -1, _hearts = -1;

  /// The critical hits so far and the seconds since the last one.
  double _criticals = -1, _sinceCritical = 9;

  /// The share of the stamina that the bar still shows as spent, and the seconds
  /// since the last use.
  double _spent = 1, _sinceUse = 9, _stamina = 1, _clock = 0;
  bool _tired = false;

  @override
  void initState() {
    super.initState();
    _notice();
  }

  @override
  void didUpdateWidget(FightScreen old) {
    super.didUpdateWidget(old);
    _notice();
  }

  void _notice() {
    final hits = widget.context.number('aim', 'hit');
    final hearts = widget.context.number('player', 'hearts', 10);
    final criticals = widget.context.number('crit', 'count');
    if (_criticals >= 0 && criticals > _criticals) _sinceCritical = 0;
    _criticals = criticals;
    if (_hits >= 0 && hits > _hits) _sinceHit = 0;
    if (_hearts >= 0 && hearts < _hearts) _sinceLoss = 0;
    _hits = hits;
    _hearts = hearts;
    final stamina = widget.context.number('player', 'stamina', 1);
    if (stamina < _stamina) _sinceUse = 0;
    _stamina = stamina;
    if (stamina > _spent) _spent = stamina;
    _tired = widget.context.flag('player', 'tired');
    if (_moves && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  bool get _moves =>
      _sinceHit <= 1 ||
      _sinceLoss <= 1 ||
      _sinceCritical <= 1 ||
      _spent > _stamina ||
      _tired;

  void _tick(Duration t) {
    final dt = (t - _last).inMicroseconds / 1e6;
    _last = t;
    _sinceHit += dt;
    _sinceLoss += dt;
    _sinceUse += dt;
    _sinceCritical += dt;
    _clock += dt;
    // The spent part stays for a moment and then goes.
    if (_sinceUse > 0.35) _spent = math.max(_stamina, _spent - dt * 0.9);
    _repaint.value++;
    if (!_moves) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: FightPainter(
      FightFacts.of(widget.context),
      sinceHit: () => _sinceHit,
      sinceLoss: () => _sinceLoss,
      sinceCritical: () => _sinceCritical,
      spent: () => _spent,
      clock: () => _clock,
      repaint: _repaint,
    ),
  );
}

/// Draws [facts] in lengths of a view of 1080 lines.
class FightPainter extends CustomPainter {
  FightPainter(
    this.facts, {
    this.sinceHit = _never,
    this.sinceLoss = _never,
    this.sinceCritical = _never,
    this.spent = _nothing,
    this.clock = _nothing,
    super.repaint,
  });
  final FightFacts facts;

  /// The seconds since the last hit of the player, on the player and since the
  /// last critical one.
  final double Function() sinceHit, sinceLoss, sinceCritical;
  static double _never() => 9;

  /// The share of the stamina until which the bar shows it as spent, and the
  /// seconds of the screen.
  final double Function() spent, clock;
  static double _nothing() => 0;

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
    const top = 1080 - 120.0;
    final slot = Rect.fromLTWH(w / 2 - _slot / 2, top, _slot, _slot);
    canvas
      ..drawRect(slot, Paint()..color = const Color(0x96141418))
      ..drawRect(
        slot.inflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = const Color(0xffffffff),
      );
    const inset = (_slot - 16 * _pixel) / 2;
    swordArt.paint(canvas, slot.topLeft + const Offset(inset, inset), _pixel);
    final n = math.max(1, facts.most.ceil());
    const step = 7 * _pixel + 1;
    final x0 = w / 2 - n * step / 2, since = sinceLoss();
    for (var i = 0; i < n; i++) {
      final left = facts.hearts - i;
      var at = Offset(x0 + i * step, top - 64);
      // The hearts shake after a loss, and the last two at all times.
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
  /// last use stays in it for a moment, and it shakes while Jesse is tired.
  void _stamina(Canvas canvas, Rect bar) {
    final t = clock();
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
      ..drawRect(at, Paint()..color = const Color(0xff30281c));
    void part(double share, Color c) => canvas.drawRect(
      Rect.fromLTWH(at.left, at.top, at.width * share, at.height),
      Paint()..color = c,
    );
    final was = spent();
    if (was > facts.stamina) part(was, const Color(0xfffff4d0));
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
    final since = sinceCritical(), at = facts.critical;
    if (at == null || since > 0.55) return;
    final m = Offset(w / 2 + at.right * _lens, 540 - at.up * _lens);
    final t = since / 0.55, size = 7.0 * (1 - t * 0.6);
    final light = Paint()..color = Color.fromRGBO(255, 244, 190, 1 - t * t);
    final dark = Paint()..color = Color.fromRGBO(60, 40, 10, (1 - t) * 0.8);
    for (var i = 0; i < 14; i++) {
      // The directions and the speeds of a fixed row of numbers.
      final a = i * 2.39996, far = 60 + 95 * ((i * 0.618) % 1);
      final d = Offset(
        math.cos(a) * far * (1 - (1 - t) * (1 - t)),
        math.sin(a) * far * (1 - (1 - t) * (1 - t)) + 70 * t * t,
      );
      for (final (grow, p) in [(3.0, dark), (0.0, light)]) {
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

  /// A star at each drawn bow. It grows until the arrow leaves.
  void _draws(Canvas canvas, double w) {
    for (final d in facts.draws) {
      final at = Offset(w / 2 + d.right * _lens, 540 - d.up * _lens);
      final c = d.close, size = 10 + 26 * c * c;
      final light = Color.lerp(
        const Color(0x00ffe6a0),
        c > 0.85 ? const Color(0xffff5030) : const Color(0xffffe6a0),
        math.min(1, c * 2.5),
      )!;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(c * math.pi / 2);
      for (final (k, shade) in [
        (1.35, Color.fromRGBO(16, 8, 8, light.a * 0.6)),
        (1.0, light),
      ]) {
        final long = size * k, thin = size * 0.22 * k;
        final star = Path()..moveTo(0, -long);
        for (final (x, y) in [
          (thin, -thin), (long, 0.0), (thin, thin), (0.0, long), //
          (-thin, thin), (-long, 0.0), (-thin, -thin),
        ]) {
          star.lineTo(x, y);
        }
        canvas.drawPath(star..close(), Paint()..color = shade);
      }
      canvas.restore();
    }
  }

  void _aim(Canvas canvas, double w) {
    final m = Offset(w / 2, 540), since = sinceHit();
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
    // Four short lines at the corners show a hit.
    if (since < 0.22) {
      final p = Paint()
        ..color = Color.fromRGBO(255, 255, 255, 1 - since / 0.22)
        ..strokeWidth = 5;
      final from = 20 + since * 40;
      for (final (x, y) in const [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
        final d = Offset(x + 0.0, y + 0.0);
        canvas.drawLine(m + d * from, m + d * (from + 13), p);
      }
    }
    if (facts.ready >= 1) return;
    final bar = Rect.fromLTWH(m.dx - 34, m.dy + 34, 68, 10);
    canvas
      ..drawRect(bar.inflate(2), shade)
      ..drawRect(
        Rect.fromLTWH(bar.left, bar.top, bar.width * facts.ready, bar.height),
        Paint()..color = const Color(0xebffffff),
      );
  }

  void _warnings(Canvas canvas, double w) {
    for (final a in facts.warnings) {
      // On an ellipse near the edges of the frame, behind is at the bottom,
      // over the hearts.
      final dx = math.sin(a.way) * (w / 2 - 120), up = math.cos(a.way);
      final dy = -up * (up < 0 ? 290 : 400);
      final at = Offset(w / 2 + dx, 540 + dy);
      final size = 22 + 16 * a.close;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(math.atan2(dy, dx));
      final path = Path()
        ..moveTo(size, 0)
        ..lineTo(-size * 0.7, -size * 1.5)
        ..lineTo(-size * 0.1, 0)
        ..lineTo(-size * 0.7, size * 1.5)
        ..close();
      canvas
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..strokeJoin = StrokeJoin.miter
            ..color = const Color(0xa0100808),
        )
        ..drawPath(
          path,
          Paint()
            ..color = Color.lerp(
              const Color(0xffffb428),
              const Color(0xffff3020),
              a.close,
            )!,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(FightPainter old) => !identical(old.facts, facts);
}
