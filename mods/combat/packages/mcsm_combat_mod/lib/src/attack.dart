// The player's attack with the sword. The blade decides what it hits, and the
// aim helps it to get there.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'fight.dart';
import 'foe.dart';
import 'gait.dart';
import 'reach.dart';
import 'sweep.dart';
import 'sword.dart';
import 'values_fight.dart';

/// A hit of the player on [foe] for the game's scripts.
typedef FoeHit = ({
  Foe foe,
  double harm,
  int swing,
  bool weak,
  bool stops,
  bool critical,
  bool arrow,
});

/// The attack of a fight's player.
final class Attack {
  Attack(this.fight)
    : sword = Sword(fight.values.sword),
      sweep = Sweep(fight.values.sword.sweep);
  final Fight fight;
  final Sword sword;
  final Sweep sweep;
  SwordValues get values => fight.values.sword;

  /// The way of the blade.
  final blade = MovingEdge();

  /// The enemy that the last swing means, or null for a swing in the air.
  Foe? aimed;
  final _touched = <Foe>[];

  /// The chore of the last swing and the agent with the blade.
  Controller? _chore;
  GameAgent? _weapon;

  /// The turn of the trunk to the enemy that is meant.
  double help = 0;
  double _helpTo = 0;

  /// The step to it. Its direction, its length and its share that is done.
  double _dx = 0, _dz = 0, _way = 0, _done = 0;

  /// The step of this frame.
  double stepX = 0, stepZ = 0;

  /// Whether the swing began in a sprint.
  bool _run = false;
  final _at = Float64List(7);

  SwingClip get _clip =>
      sword.swing < 0 ? values.tired.swing : values.swings[sword.swing];

  /// Whether a swing plays.
  bool get plays => switch (_chore) {
    final c? => c.active && !c.finished,
    null => false,
  };

  /// Whether a blow is on its way.
  bool get strikes => plays && _chore!.time < _clip.to + 0.05;

  /// How far the body bends down for a blow from above, in radians.
  double get bends =>
      strikes && fight.feet.inAir ? math.min(0.6, fight.feet.height * 0.55) : 0;

  /// The enemy that the player is busy with, or null.
  Foe? get busyWith => plays && _chore!.time < _clip.to + 0.1 ? aimed : null;

  /// Goes on by [dt] seconds. The view looks along [aim].
  void update(GameSession s, double dt, double aim) {
    final f = fight;
    if (plays) {
      _reach();
      if (f.impact.held > 0) {
        _chore!.timeScale = 0;
      } else {
        if (_chore!.timeScale == 0) _chore!.timeScale = _rate;
        _pace();
      }
    }
    sweep.fade(
      f.impact.held > 0 ? 0 : dt,
      (_clip.to - _clip.from) / _clip.rate,
    );
    if (sword.update(dt, tired: fight.stamina.tired)) _begin(s, aim);
    final playing = plays;
    if (!playing || _chore!.time > _clip.to) _helpTo = 0;
    help += (_helpTo - help) * easeShare(dt, _helpTo == 0 ? 0.12 : 0.04);
    if (help.abs() < 1e-4) help = 0;
    _step(f.impact.held > 0 ? 0 : dt);
    playing
        ? fight.body.swing(_clip, _chore!.time, _chore!.ownContribution)
        : fight.body.swing(null, 0, 0);
  }

  // alloc-cold: once per swing
  void _begin(GameSession s, double aim) {
    final f = fight, clip = _clip, k = values;
    const whole = SwingKind.whole;
    switch (sword.kind) {
      case SwingKind.whole:
        f.stamina.use(f.values.stamina.swing);
      case SwingKind.weak:
        f.stamina.use(f.values.stamina.weak);
      case SwingKind.tired:
        f.stamina.hold();
    }
    aimed = find(aim);
    _touched.clear();
    blade.forget();
    _run = f.sprinting && sword.kind == whole;
    _helpTo = _way = _done = 0;
    if (aimed case final o?) {
      final dx = o.x - f.x, dz = o.z - f.z, d = math.sqrt(dx * dx + dz * dz);
      final off = wrapAngle(libm.atan2(dx, dz) - aim);
      _helpTo = clampDouble(off, -k.help, k.help);
      if (d > 1e-3) {
        _dx = dx / d;
        _dz = dz / d;
        _way = clampDouble(d - k.stepTo, 0, k.step);
        if (sword.kind != whole) _way /= 2;
        // The keys may point away, and then the player wants no step.
        if (f.goesTo(_dx, _dz) < -0.3) _way = 0;
      }
    }
    sword.kind == whole && !_run ? sweep.begin(aim + _helpTo) : sweep.stop();
    _chore?.fadeOut(0.08);
    _weapon = swordOf(s);
    final c = _chore = s.playChore(
      clip.chore,
      priority: 9800,
      remap: {
        'default': f.player.name,
        'defaultCamera': f.view.name,
        // A pull of the lens in the swing is for a camera that stands.
        'defaultCam': '__skip',
        'defaultWeapon': ?_weapon?.name,
      },
    );
    if (c == null) return;
    final weak = sword.kind == SwingKind.weak;
    c
      ..timeScale = _rate
      ..ownSoundVolume = f.values.impact.swing * (weak ? k.weak.volume : 1);
    if (weak) c.ownContribution = k.weak.part;
    if (clip.begin > 0) {
      final part = c.ownContribution;
      c
        ..time = clip.begin
        ..ownContribution = 0
        ..fadeTo(part, clip.full);
    }
    f
      ..playOnUpper(s, c)
      ..impact.swings(
        weak ? k.weak.volume : 1,
        wide: sweep.head < 1 && !f.feet.inAir,
      );
  }

  /// The speed of the chore of the swing until the blow is over.
  double get _rate =>
      sword.kind == SwingKind.weak ? values.weak.rate : _clip.rate;

  /// The blade met an enemy, and its swish ends.
  void meets(GameSession s) {
    final c = _chore, k = fight.values.impact;
    if (c != null) c.ownSoundVolume = math.min(c.ownSoundVolume, k.met);
  }

  // alloc-cold: once per swing
  /// The sword in the player's hand.
  GameAgent? swordOf(GameSession s) {
    final names = s
        .propsOf(fight.player)
        .get(fight.values.names.weapons)
        ?.value;
    // The game has a list of weapons or the name of one.
    return switch (names) {
      final String n when n.isNotEmpty => s.scenes.findAgent(n),
      [final n, ...] => s.scenes.findAgent('$n'),
      _ => null,
    };
  }

  /// After the blow the arm comes back to the ready pose as the cooldown ends.
  void _pace() {
    final c = _chore!;
    if (c.time <= _clip.to) return;
    final left = sword.cooldown - sword.since;
    if (left > 0.02) {
      c.timeScale = clampDouble((c.length - c.time) / left, 0.4, 2.5);
    }
  }

  void _step(double dt) {
    stepX = stepZ = 0;
    if (_done >= 1 || _way <= 0) return;
    final length = (_clip.to - _clip.begin) / _clip.rate;
    double share(double u) => u * u * (3 - 2 * u);
    final from = share(_done);
    _done = math.min(1, _done + dt / length);
    var way = _way * (share(_done) - from);
    if (aimed case final o? when o.alive) {
      final dx = o.x - fight.x, dz = o.z - fight.z;
      way = clampDouble(math.sqrt(dx * dx + dz * dz) - values.stepTo, 0, way);
    }
    stepX = _dx * way;
    stepZ = _dz * way;
  }

  /// The enemy near the middle of the view along [aim] and within the reach.
  Foe? find(double aim) {
    final f = fight;
    Foe? best;
    var least = double.infinity;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (!o.alive) continue;
      final dx = o.x - f.x, dz = o.z - f.z, d = math.sqrt(dx * dx + dz * dz);
      if (d > values.reach) continue;
      final off = wrapAngle(libm.atan2(dx, dz) - aim).abs();
      if (off > values.cone && d > 0.9) continue;
      // One near the middle counts before one that is nearer.
      final score = d + off * 2;
      if (score >= least) continue;
      least = score;
      best = o;
    }
    return best;
  }

  /// Whether the swing goes through all who stand before the player. That of a
  /// jump, of a sprint or before the end of the cooldown is for one alone.
  bool get _wide => sword.kind == SwingKind.whole && !_run && !fight.feet.inAir;

  /// Whether the swing can still hit [o].
  bool _may(Foe o) {
    if (!o.alive || _touched.contains(o)) return false;
    if (_wide) return true;
    if (_touched.isNotEmpty) return false;
    // It goes to the one that is meant, if that is near enough.
    final a = aimed;
    return a == null ||
        identical(a, o) ||
        !a.alive ||
        a.away > values.sweep.reach;
  }

  /// Hits the enemies that the blade reached since the last frame, in the order
  /// in which it got to them.
  void _reach() {
    final w = _weapon, f = fight, clip = _clip;
    if (w == null || !w.alive) return;
    final a = _at..fillRange(0, 7, 0);
    w.worldInto(a, 0);
    final x = a[3], y = a[4], z = a[5], q = a[6];
    // The blade lies along the z of the sword.
    final dx = 2 * (x * z + q * y), dy = 2 * (y * z - q * x);
    final dz = 1 - 2 * (x * x + y * y);
    final from = values.bladeFrom, to = values.bladeTo;
    // In a jump the body bends down to the enemy, and the blade counts as from
    // the ground.
    final h = a[1] - f.feet.height;
    blade.move(
      _chore!.time,
      f.x,
      f.z,
      a[0] + dx * from,
      h + dy * from,
      a[2] + dz * from,
      a[0] + dx * to,
      h + dy * to,
      a[2] + dz * to,
    );
    if (blade.begin(clip.from, clip.to)) {
      while (blade.next()) {
        for (var i = 0; i < f.foes.length; i++) {
          final o = f.foes[i], k = o.values;
          if (!_may(o)) continue;
          if (blade.touches(o.x, o.y, o.z, k.body + values.wide, k.height)) {
            _hit(o);
          }
        }
      }
    }
    // The blade itself is short. A sweep hits as far as its trail goes.
    final done = (_chore!.time - clip.from) / (clip.to - clip.from);
    if (done < 0 || !_wide || !sweep.goes(done, blade.turned)) return;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (_may(o) && sweep.passed(o.x - f.x, o.z - f.z)) _hit(o);
    }
  }

  // alloc-cold: once per hit
  void _hit(Foe o) {
    final f = fight, k = values;
    _touched.add(o);
    if (o.noHarm > 0) return;
    final whole = sword.kind == SwingKind.whole;
    final critical = whole && !_run && f.feet.inAir && f.feet.rises < 0;
    final full = _touched.length <= k.sweep.most || identical(o, aimed);
    if (_wide) sweep.met = true;
    final dx = o.x - f.x, dz = o.z - f.z;
    final d = math.max(1e-3, math.sqrt(dx * dx + dz * dz));
    final way = whole ? (_run ? k.sprintPush : k.push) : k.weak.push;
    final stops = o.hit(
      dx / d,
      dz / d,
      way,
      k,
      stops: whole,
      flies: _run || critical,
    );
    if (critical) {
      f
        ..criticals += 1
        ..critX = o.x
        ..critY = o.y + 1.2
        ..critZ = o.z;
    }
    final harm = critical ? sword.harm * k.critical.harm : sword.harm;
    f.tells.hit((
      foe: o,
      harm: full ? harm : harm * k.sweep.share,
      swing: math.max(0, sword.swing),
      weak: !whole,
      stops: stops,
      critical: critical,
      arrow: false,
    ));
    f.hits++;
    if (_run) f.endSprint();
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(_chore)
      ..ref(_weapon)
      ..int_(aimed == null ? -1 : fight.foes.indexOf(aimed!))
      ..list(_touched, (o) => w.int_(fight.foes.indexOf(o)))
      ..doubles([help, _helpTo, _dx, _dz, _way, _done])
      ..boolean(_run);
    sword.snapWrite(w);
    sweep.snapWrite(w);
    blade.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    _chore = r.ref<Controller?>();
    _weapon = r.ref<GameAgent?>();
    final foes = fight.foes, at = r.int_();
    aimed = at < 0 ? null : foes[at];
    final touched = <int>[];
    r.listInto(touched, r.int_);
    _touched
      ..clear()
      ..addAll([
        for (final i in touched)
          if (i >= 0) foes[i],
      ]);
    final d = r.doubles();
    help = d[0];
    _helpTo = d[1];
    _dx = d[2];
    _dz = d[3];
    _way = d[4];
    _done = d[5];
    _run = r.boolean();
    sword.snapRead(r);
    sweep.snapRead(r);
    blade.snapRead(r);
  }
}
