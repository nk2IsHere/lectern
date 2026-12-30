// The enemies of a fight. They come into it and leave it, and in each frame they
// get their turns, their places in the crowd and their blows from here.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'arrivals.dart';
import 'bomb.dart';
import 'bridge.dart';
import 'dice.dart';
import 'director.dart';
import 'fight.dart';
import 'float_key.dart';
import 'foe.dart';
import 'gait.dart' show rootOf;
import 'ground.dart';
import 'guests.dart';
import 'leap.dart';
import 'pretend.dart' show Act;
import 'target.dart';
import 'values_fight.dart' show Manner;
import 'waves.dart';

final _health = symbolOfLua('Health - Current');
final _size = symbolOfLua('Render Global Scale');

/// The enemies of [fight].
final class Enemies {
  Enemies(this.fight, int seed) : view = FoeView(OpenGround(), Dice(seed)) {
    final k = fight.setting;
    view
      ..foes = all
      ..pause = k.pause
      ..windup = k.windup
      ..apart = fight.values.bodies.apart
      ..arc.free = _free;
  }
  final Fight fight;
  final all = <Foe>[];

  /// The fight as the enemies of the player see it.
  final FoeView view;

  /// Those beside the player whom enemies fight.
  final targets = <Target>[];

  /// The one of [targets] whose ways go on in this frame.
  int _leads = 0;

  /// The view of [o] on the one whom it fights.
  FoeView viewOf(Foe o) => o.target?.view ?? view;

  /// Sends [o] to fight [t], or the player without one.
  void turnTo(Foe o, Target? t) {
    if (identical(o.target, t)) return;
    if (o.turn && o.striking < 0) o.yields(viewOf(o));
    o
      ..target = t
      ..row = 0;
  }

  /// The seconds for which a push of the crowd still lasts.
  double rush = 0;

  // alloc-cold: once per fight
  /// The enemies [add] come at once, and for some seconds one more attacks at the
  /// same time.
  void rushes(Map<String, int> add) {
    waves.rushes(add);
    rush = 12;
  }

  // alloc-cold: once per ground
  /// Takes the ground of the fight for all of them.
  set ground(Ground g) {
    view.ground = g;
    for (final t in targets) {
      t.takeGround(g);
    }
  }

  /// Whether one of a crowd can stand at [x], [z].
  late final bool Function(double x, double z) _free = _isFree;
  bool _isFree(double x, double z) {
    final f = fight, k = f.values.place.limits;
    if (!k.isEmpty && !k.holds(x, z)) return false;
    return f.ground.nearest(x, f.y, z, view.at) < 0.6;
  }

  late final waves = Waves(
    fight.values.more[fight.name] ?? const [],
    fight.setting.more,
    most: fight.values.place.most,
  );
  late final guests = Guests([
    for (final g in fight.values.guests)
      if (g.fights.isEmpty || g.fights.contains(fight.name)) g,
  ], fight.setting.more);
  late final _arrivals = Arrivals(fight);
  late final director = Director(fight);

  // alloc-cold: once per enemy and fight
  /// Adds the enemy [a] of the kind [kind], whose attacks a hit can stop with
  /// [canStop]. False for a kind without values.
  bool join(
    GameSession s,
    Agent a,
    String kind, {
    bool canStop = true,
    bool added = false,
  }) {
    final f = fight, v = f.values.foes[kind], place = f.values.place;
    if (v == null) return false;
    all.removeWhere((o) => identical(o.agent, a));
    f.others.joined(s, a);
    final own = f.starts && !added ? place.at[a.name.toLowerCase()] : null;
    if (own case [final px, final pz]) {
      final half = libm.atan2(f.x - px, f.z - pz) / 2;
      a.placeWorld(px, f.y, pz, 0, libm.sin(half), 0, libm.cos(half));
    }
    final o = Foe(a, v, canStop: canStop, added: added)..begin(s, view);
    // Those who are there from the start stand on the ground.
    if (v.drops > 0 && (added || waves.hasBegun)) {
      o.feet.y += v.drops;
      o.body.says = v.crawl.comes;
    }
    all.add(o);
    if (v.size != 1) {
      s.runtime
          .agentTransientSet(a.name, entry: a.data)
          .setLocal(_size, 'float', v.size);
    }
    f.veils.take(a);
    return true;
  }

  // alloc-cold: once per enemy and fight
  /// Takes the enemy [a] out. A dead one still falls to the ground.
  void leave(GameSession s, Agent a) {
    for (final o in all) {
      if (!identical(o.agent, a)) continue;
      o.look(s, fight.values.names);
      if (o.died) _counts(o);
      if (o.dying < 0) o.end();
    }
    _forget();
  }

  // alloc-cold: once per enemy and fight
  void _forget() => all.removeWhere((o) => !o.alive && o.dying < 0);

  // alloc-cold: once per fight
  void end() {
    for (final o in all) {
      o.end();
    }
    all.clear();
  }

  // alloc-cold: once per restore
  void restored(GameSession s) {
    for (final o in all) {
      o.restored(s);
    }
  }

  /// The enemy [a], or null.
  Foe? of(Agent? a) {
    for (var i = 0; i < all.length; i++) {
      if (identical(all[i].agent, a)) return all[i];
    }
    return null;
  }

  /// Whether the agent [name] is an enemy of the fight.
  bool has(String name) {
    for (var i = 0; i < all.length; i++) {
      if (all[i].agent.name == name) return true;
    }
    return false;
  }

  /// Whether an agent fights as an enemy, as a kept function.
  late final bool Function(Agent a) fights = _isOne;
  bool _isOne(Agent a) => of(a) != null;

  void _counts(Foe o) {
    fight.stage.dead++;
    if (o.armour != null) fight.blocks.gains(fight.values.blocks.byArmour);
  }

  /// Reads which of them live, and counts the dead.
  void look(GameSession s) {
    for (var i = 0; i < all.length; i++) {
      final o = all[i]..look(s, fight.values.names);
      if (o.died) _counts(o);
    }
  }

  /// Goes on by [dt] seconds, after the player has moved.
  void update(GameSession s, double dt) {
    final f = fight;
    view
      ..x = f.x
      ..y = f.y
      ..z = f.z
      ..look = f.gait.trunk
      ..view = f.follow.yaw
      ..busyWith = f.attack.busyWith
      ..isCovered = f.hands.raised > 0.9
      ..sinceAttack += dt
      ..sinceShot += dt
      ..built = f.blocks.all.isNotEmpty;
    f.ground.lead(f.x, f.y, f.z);
    f.blocks.siege.update(dt);
    _around(dt);
    view.lane.look(all);
    for (var i = 0; i < targets.length; i++) {
      final t = targets[i], v = t.view;
      if (!t.isThere) continue;
      v
        ..sinceAttack += dt
        ..sinceShot += dt
        ..arc.free = _free
        ..arc.update(dt, all, v.x, v.z, of: t);
      // The ways to a figure take most of the time, thus one has them in a frame.
      if (i == _leads) v.ground.lead(v.x, v.y, v.z);
    }
    for (var i = 0; i < targets.length; i++) {
      if (++_leads >= targets.length) _leads = 0;
      if (targets[_leads].isThere) break;
    }
    _wave(s, dt);
    rush = math.max(0.0, rush - dt);
    director.update(dt);
    var fell = false;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive) {
        o.hat?.place(s, o);
        if (o.archer?.bow != null) o.archer!.ends(s);
        if (o.dying < 0) continue;
        o.fall(dt, view, s);
        _hears(o);
        if (o.dying < 0) fell = true;
        continue;
      }
      if (o.pretence.begins) _pretends(o);
      o
        ..update(dt, viewOf(o))
        ..write()
        ..hat?.place(s, o);
      if (o.leap case final l? when l.missed) _dazes(o, l);
      _hears(o);
      o.fromPlayer = o.target == null ? o.away : _wayTo(o);
      if (o.begins) {
        f.tells.attacks(o);
        if (o.target == null) f.hints.asks(o.values.hint, f.did);
      }
      if (o.fuse case final u?) _burns(s, o, u);
      if (o.archer?.update(s, o.striking, o.values.strike) ?? false) shoots(o);
      if (!o.reaches) continue;
      final t = o.target;
      t == null ? _reached(o) : t.reached(o);
    }
    if (fell) _forget();
  }

  double _wayTo(Foe o) {
    final dx = o.x - fight.x, dz = o.z - fight.z;
    return rootOf(dx * dx + dz * dz);
  }

  void _around(double dt) {
    final f = fight, k = f.values.place.limits, x = f.x, z = f.z;
    if (k.isEmpty) return view.arc.update(dt, all, x, z);
    final dx = x - k.middle.$1, dz = z - k.middle.$2;
    view.arc.update(
      dt,
      all,
      x,
      z,
      out: libm.atan2(dx, dz),
      far: rootOf(dx * dx + dz * dz),
    );
  }

  /// Plays the sounds of the body of [o].
  void _hears(Foe o) {
    final b = o.body, all = b.says;
    if (all == null) return;
    b.says = null;
    fight.impact.says(
      all,
      b.loud * math.max<double>(0.1, 1 - o.fromPlayer / 16),
    );
  }

  /// A leap of [o] missed, and it stumbles where it landed.
  void _dazes(Foe o, Leap l) {
    final to = o.faces;
    fight.openings.open(o, l.values.dazed, libm.sin(to), libm.cos(to), 0.15);
  }

  /// Shows the fuse [u] of the bomb [o] and lets it go off.
  void _burns(GameSession s, Foe o, Fuse u) {
    if (u.lit) {
      u.lit = false;
      fight.tells.lights(o);
      fight.impact.says(
        o.values.bomb.hiss,
        math.max(0.4, 1 - o.fromPlayer / 20),
      );
    }
    final a = o.agent, size = u.size;
    if (size != 1 || u.isOver) {
      u.isOver
          ? s.runtime.agentTransientSet(a.name, entry: a.data).remove(_size)
          : setFloat(s, a, _size, size);
    }
    if (!u.bursts) return;
    burst(fight, o);
    fight.blocks.gains(fight.values.blocks.byBlast);
    final k = o.values.bomb;
    fight.blasts.start(
      s,
      k.blast,
      o.x,
      o.y,
      o.z,
      s.named(k.at),
      close: o.away < fight.values.thrown.staggers,
    );
  }

  // alloc-cold: once per act
  /// The enemy [o] begins to pretend something that one sees or hears.
  void _pretends(Foe o) {
    final p = o.pretence..begins = false;
    if (p.act == Act.feint) return fight.tells.feints(o);
    fight.impact.says(p.values.voices, math.max(0.15, 1 - o.fromPlayer / 12));
  }

  /// The blow of [o] got to the player or to the guard.
  void _reached(Foe o) {
    final f = fight, hands = f.hands;
    // A block between them gets the blow.
    if (view.built) {
      final b = f.blocks.between(
        o.x,
        o.y + math.min<double>(1.2, 0.65 * o.values.height),
        o.z,
        f.x,
        f.y + 1.1,
        f.z,
      );
      if (b != null) return f.blocks.struck.add(b);
    }
    if (f.isSafe) return;
    final dx = o.x - f.x, dz = o.z - f.z;
    if (f.parry.stops(dx, dz)) return f.parry.meets(o, -dx, -dz);
    hands.stops(dx, dz) ? hands.block(o, -dx, -dz) : f.tells.reached(o);
  }

  /// The enemy [o] lets an arrow fly from its bow.
  void shoots(Foe o) {
    final f = fight, k = f.values.arrows, arrows = f.hands.arrows;
    final to = o.faces;
    final ax = o.x + libm.sin(to) * 0.5, az = o.z + libm.cos(to) * 0.5;
    final ay = o.y + 1.35, dx = f.x - ax, dz = f.z - az;
    final flat = math.max(0.1, rootOf(dx * dx + dz * dz));
    final off = view.dice.between(-k.spread, k.spread);
    final sn = libm.sin(off), cs = libm.cos(off), v = k.speed / flat;
    arrows.shoot(
      ax,
      ay,
      az,
      (dx * cs + dz * sn) * v,
      arrows.risesTo(flat, f.y + 1.15 - ay, k.speed),
      (dz * cs - dx * sn) * v,
      from: o,
    );
  }

  /// The seconds since the last enemy died, while the story waits for it.
  double _clear = -1;

  /// Whether the story has to wait with the death of [o], its last enemy, for
  /// those who came beside its own.
  bool holds(GameSession s, Foe o) {
    if (o.added) return false;
    var others = waves.open;
    for (var i = 0; i < all.length; i++) {
      final e = all[i];
      // One swing can kill two in the same frame.
      final left = s.propsOf(e.agent.live).get(_health)?.value;
      if (identical(e, o) || left is num && left <= 0) continue;
      if (!e.added) return false;
      others = true;
    }
    if (others) _clear = 0;
    return others;
  }

  // alloc-cold: once per enemy that comes
  /// Whether one of [kind], or the one of the story whose name that is, falls into
  /// the fight.
  bool _drops(GameSession s, String kind) {
    Object? k = kind;
    if (kind.startsWith(Waves.own)) {
      final a = s.named(kind.substring(Waves.own.length));
      k = a == null
          ? null
          : s.propsOf(a.live).get(fight.values.names.kind)?.value;
    }
    return (fight.values.foes[k]?.drops ?? 0) > 0;
  }

  /// Lets the enemies of the next wave come.
  void _wave(GameSession s, double dt) {
    final f = fight, tells = f.tells;
    if (f.stage.isOver) return;
    var alive = 0;
    for (var i = 0; i < all.length; i++) {
      if (all[i].alive) alive++;
    }
    final guest = guests.update(dt, all, f.values.foes);
    // No bomb comes while a friend has a show on.
    final waits =
        view.quiet && f.values.foes[guest?.kind]?.manner == Manner.blast;
    var came = false;
    if (guest != null && !waits && _arrivals.find()) {
      came = true;
      guests.came(guest);
      final at = _arrivals.at;
      tells.comes(guest.kind, at[0], at[1], at[2], health: guest.health);
    }
    final kind = waves.update(dt, alive);
    f.stage.counts(dt, some: alive > 0 || waves.open);
    // The scripts make the guest after this step, thus its place looks free.
    if (kind != null && !came && _arrivals.find(falls: _drops(s, kind))) {
      waves.came(view.dice.between(0.3, 0.8));
      final at = _arrivals.at;
      tells.comes(kind, at[0], at[1], at[2]);
      return;
    }
    if (_clear < 0) return;
    _clear = alive > 0 || waves.open ? 0 : _clear + dt;
    if (_clear < 1.2) return;
    _clear = -1;
    tells.cleared();
  }

  /// An enemy whose death the story counts in its own way died. The story hears of
  /// it as everybody is dead.
  void tellsLater() => _clear = 0;

  void snapWrite(SnapWriter w) {
    final kinds = fight.values.foes;
    w
      ..f64(_clear)
      ..f64(rush)
      ..int_(_leads)
      ..list(all, (o) {
        w.str(kinds.keys.firstWhere((k) => kinds[k] == o.values));
        o.snapWrite(w);
        final t = o.target;
        w
          ..int_(t == null ? -1 : targets.indexOf(t))
          ..f64(o.fromPlayer);
      });
    view.crowd.snapWrite(w);
    view.snapWrite(w);
    view.dice.snapWrite(w);
    director.snapWrite(w);
    waves.snapWrite(w);
    guests.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    _clear = r.f64();
    rush = r.f64();
    _leads = r.int_();
    r.listInto(all, () {
      final o = Foe.snapMake(r, fight.values.foes[r.str()]!), t = r.int_();
      return o
        ..target = t < 0 ? null : targets[t]
        ..fromPlayer = r.f64();
    });
    view.crowd.snapRead(r);
    view.snapRead(r);
    view.dice.snapRead(r);
    director.snapRead(r);
    waves.snapRead(r);
    guests.snapRead(r);
  }
}
