// The moment in which an enemy leaves the player for one who stays beside the
// fight. That one backs to a tree and cries. A hit on the enemy ends it, and the
// one runs to the player. Without help it bolts, and the enemy turns to the
// player. Nothing ever happens to it.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'beside.dart';
import 'bridge.dart';
import 'fight.dart';
import 'foe.dart';
import 'gait.dart' show rootOf, wrapAngle;
import 'impact.dart' show SoundPick;
import 'target.dart';
import 'values.dart';
import 'values_fight.dart' show Manner;

final _health = symbolOfLua('Health - Current');

/// The values of a hunt.
final class HuntValues {
  HuntValues(ValueMap v)
    : who = v.text('who'),
      tree = v.numbers('tree', const [0, 0]),
      after = v.number('after', 0.4),
      waits = v.number('waits', 6),
      time = v.number('time', 9),
      every = v.number('every', 2.2),
      stays = v.number('stays', 6),
      hint = v.text('hint'),
      cries = SoundPick.list(v, 'cries'),
      glad = SoundPick.list(v, 'glad') {
    v.check();
  }

  /// The one beside the fight for whom the enemy goes, or empty for none.
  final String who;

  /// The x and the z of the tree to which it backs.
  final List<double> tree;

  /// The share of the fight's goal after which the hunt can begin, and the
  /// seconds for which it waits until the player looks there.
  final double after, waits;

  /// The seconds that the player has, those between two blows of the enemy and
  /// those for which it stays with the player after that.
  final double time, every, stays;

  /// The hint as it begins.
  final String hint;

  /// Its cries, and its sounds as it is saved.
  final List<SoundPick> cries, glad;
}

/// How far a hunt is.
enum HuntPhase { waits, runs, saved, bolts, over }

/// The hunt of [prey].
final class Hunt extends Target {
  Hunt(this.prey, this.values) : super(prey.fight.eyes);
  final Beside prey;
  final HuntValues values;
  Fight get fight => prey.fight;

  HuntPhase phase = HuntPhase.waits;

  /// The seconds of the phase.
  double time = 0;

  /// The enemy that hunts, and its health before.
  Foe? hunter;
  double _had = 0, _least = 0;

  /// The place at the tree.
  double _treeX = 0, _treeZ = 0;

  /// The seconds until the next cry, and whether the blow that comes now had its
  /// hop.
  double _cry = 0;
  bool _hopped = false;

  bool get isOn => phase == HuntPhase.runs;

  @override
  bool get mayBeHit => isOn && time > 1.5;

  @override
  double get every => values.every;

  @override
  void reached(Foe o) {}

  /// The place where it wants to be, as [wants] found it last.
  double goalX = 0, goalZ = 0;

  /// Finds the place where it wants to be. False for its own.
  bool wants() {
    final f = fight;
    switch (phase) {
      case HuntPhase.runs:
        goalX = _treeX;
        goalZ = _treeZ;
        return true;
      case HuntPhase.saved:
        // Beside the player, on the side away from the nearest enemy.
        Foe? near;
        for (var i = 0; i < f.foes.length; i++) {
          final o = f.foes[i];
          if (o.alive && (near == null || o.away < near.away)) near = o;
        }
        final to = near == null
            ? f.follow.yaw + math.pi / 2
            : libm.atan2(f.x - near.x, f.z - near.z);
        goalX = f.x + libm.sin(to) * 1.7;
        goalZ = f.z + libm.cos(to) * 1.7;
        return true;
      case HuntPhase.waits || HuntPhase.bolts || HuntPhase.over:
        return false;
    }
  }

  /// Whether it runs in this phase.
  bool get hurries => phase != HuntPhase.waits && phase != HuntPhase.over;

  /// Goes on by [dt] seconds.
  void update(GameSession s, double dt) {
    final f = fight, k = values;
    view
      ..x = prey.x
      ..y = prey.feet.y
      ..z = prey.z;
    if (phase == HuntPhase.over) return;
    time += dt;
    switch (phase) {
      case HuntPhase.waits:
        _look(s);
      case HuntPhase.runs:
        final o = hunter!;
        if (!o.alive || o.health < _least - 1e-6) return _ends(saved: true);
        if (time > k.time || f.stage.isOver) {
          // alloc: once per hunt
          s.propsOf(o.agent.live).set(_health, _had);
          return _ends(saved: false);
        }
        _hops(o);
        _cry -= dt;
        if (_cry > 0) return;
        _cry = 1.7;
        _says(k.cries, 1);
      case HuntPhase.saved || HuntPhase.bolts:
        final long = phase == HuntPhase.saved ? k.stays : 2.5;
        if (time > long) phase = HuntPhase.over;
      case HuntPhase.over:
    }
  }

  void _says(List<SoundPick> all, double part) {
    final f = fight, dx = prey.x - f.x, dz = prey.z - f.z;
    final away = rootOf(dx * dx + dz * dz);
    f.impact.says(all, part * math.max<double>(0.55, 1 - away / 25));
  }

  /// It hops out of the way of each blow.
  void _hops(Foe o) {
    final to = o.landsIn;
    if (to < 0) _hopped = false;
    if (to < 0 || to > 0.12 || _hopped) return;
    _hopped = true;
    prey.hops(o);
    _cry = 1.7;
    _says(values.cries, 1);
  }

  /// Begins the hunt once enough enemies are dead and the player sees both of
  /// them, or some seconds later in any case.
  void _look(GameSession s) {
    final f = fight, st = f.stage;
    if (st.isOver || st.dead < math.max(1, (st.goal * values.after).ceil())) {
      time = 0;
      return;
    }
    Foe? best;
    var least = double.infinity;
    for (final o in f.foes) {
      final free = o.target == null && !o.turn && o.striking < 0;
      if (!o.alive || !free || o.stagger > 0 || o.fromPlayer < 2.2) continue;
      if (o.values.manner != Manner.press || o.armour != null) continue;
      final dx = o.x - prey.x, dz = o.z - prey.z;
      final d = rootOf(dx * dx + dz * dz);
      if (d > 14 || d >= least) continue;
      least = d;
      best = o;
    }
    if (best == null) return;
    final sees = _isSeen(prey.x, prey.z) && _isSeen(best.x, best.z);
    if (sees || time > values.waits) _begin(s, best);
  }

  /// Whether the place [x], [z] is in the frame and not far away.
  bool _isSeen(double x, double z) {
    final c = fight.follow, dx = x - c.x, dz = z - c.z;
    if (dx * dx + dz * dz > 16 * 16) return false;
    final off = wrapAngle(libm.atan2(dx, dz) - c.yaw).abs();
    return off < fight.lens.side * 0.85;
  }

  // alloc-cold: once per hunt
  void _begin(GameSession s, Foe o) {
    final f = fight;
    final [tx, tz] = values.tree;
    phase = HuntPhase.runs;
    time = _cry = 0;
    hunter = o;
    _had = o.health;
    // One whole swing is enough.
    _least = math.min(_had, 1);
    s.propsOf(o.agent.live).set(_health, _least);
    // Before the tree, seen from the enemy and from the camera.
    double ux = 0, uz = 0;
    for (final (px, pz) in [(o.x, o.z), (f.follow.x, f.follow.z)]) {
      final dx = px - tx, dz = pz - tz;
      final d = math.max(0.1, rootOf(dx * dx + dz * dz));
      ux += dx / d;
      uz += dz / d;
    }
    final u = math.max(0.1, rootOf(ux * ux + uz * uz));
    _treeX = tx + ux / u;
    _treeZ = tz + uz / u;
    f.enemies.turnTo(o, this);
    f.hints.asks(values.hint, f.did);
  }

  // alloc-cold: once per hunt
  void _ends({required bool saved}) {
    final f = fight;
    phase = saved ? HuntPhase.saved : HuntPhase.bolts;
    time = 0;
    final o = hunter;
    if (o != null && o.alive) f.enemies.turnTo(o, null);
    hunter = null;
    if (values.hint.isNotEmpty) f.did.add(values.hint);
    _says(saved ? values.glad : values.cries, 1);
    if (saved) prey.jumps();
  }

  @override
  void snapWrite(SnapWriter w) {
    super.snapWrite(w);
    w
      ..uint(phase.index)
      ..doubles([time, _had, _least, _treeX, _treeZ, _cry])
      ..boolean(_hopped)
      ..int_(hunter == null ? -1 : fight.foes.indexOf(hunter!));
  }

  /// Reads after the enemies of the fight.
  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    phase = HuntPhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    _had = d[1];
    _least = d[2];
    _treeX = d[3];
    _treeZ = d[4];
    _cry = d[5];
    _hopped = r.boolean();
    final at = r.int_();
    hunter = at < 0 ? null : fight.foes[at];
  }
}
