// A friend who fights with the player. One stands in a ring of enemies and calls
// for help. When nobody of the ring is left the friend is free and fights along.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/clamp.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bodies.dart';
import 'body.dart';
import 'bridge.dart';
import 'charge.dart';
import 'dice.dart';
import 'feet.dart';
import 'fight.dart';
import 'foe.dart';
import 'friend_values.dart';
import 'friends.dart';
import 'gait.dart';
import 'ground.dart';
import 'impact.dart' show SoundPick;
import 'machine.dart';
import 'reach.dart';
import 'show.dart';
import 'shown.dart';
import 'target.dart';
import 'values_fight.dart' show Manner;
import 'vault.dart';

/// What a friend is about.
enum FriendState { needs, thanks, fights, down }

/// One friend of [fight].
final class Friend extends Target implements Solid {
  Friend(this.fight, this.friends, this.values, this.way, int seed)
    : gait = Gait(way.steps),
      health = friends.values.health,
      _dice = Dice(seed),
      super(fight.enemies.view) {
    body = BodyLayers(
      gait,
      stances: [_stand],
      covers: [...way.covers, ...?stunt?.covers],
    );
    if (size == 0) state = FriendState.fights;
  }
  final Fight fight;
  final Friends friends;
  final FriendValues values;
  final FriendWay way;
  final Gait gait;
  final Dice _dice;
  late final BodyLayers body;
  late final _stand = Stance(way.stand);

  /// Its showy act, or null.
  late final Show? stunt = !values.machine.isEmpty
      ? Machine(this, values.machine)
      : !values.charge.isEmpty
      ? Charge(this, values.charge)
      : !values.vault.isEmpty
      ? Vault(this, values.vault)
      : null;

  /// Whether the show has it for itself.
  bool get _shows => stunt?.holds ?? false;

  /// Whether it is free for a show.
  bool get isFree => agent != null && state == FriendState.fights && !_shows;

  /// The agent, or null while it is not in the scene, the things that it holds, and
  /// those of them that the game hid.
  Agent? agent;
  final _things = <Agent>[], _shown = <Agent>[];

  /// Whether the game hides it, and the place where the game had it.
  bool _hidden = false;
  final _was = Float64List(7);

  /// What it holds in the hands.
  List<Agent> get weapons => _things;

  /// It looks along the way [to] at once.
  void turns(double to) => _yaw = to;

  /// How far it stands above the ground, on a block of its show.
  double lift = 0;

  final feet = Feet();
  @override
  double get x => feet.x;
  @override
  double get y => feet.y + lift;
  @override
  double get z => feet.z;
  @override
  double get scale => 1;
  @override
  final shape = BodyShape();

  @override
  void shifts(Ground ground, double dx, double dz) =>
      feet.move(ground, dx, dz, 0);

  @override
  void stands(GameSession s) {
    if (agent case final a?) _write(a);
  }

  FriendState state = FriendState.needs;

  /// The seconds in this state.
  double since = 0;

  /// The enemies of its ring at the beginning, by the setting.
  late final int size = () {
    final n = values.rings[fight.name] ?? values.ring;
    if (n == 0) return 0;
    return switch (fight.options.difficulty) {
      'easy' => math.max(1, n - 1),
      'hard' => n + 1,
      _ => n,
    };
  }();

  /// The enemies around it who keep it, until all of them are dead.
  final ring = <Foe>[];
  bool _ringed = false;

  /// The blows that it can still take, and the seconds without harm.
  double health;
  double _noHarm = 2.5;

  /// The enemy that it fights now.
  Foe? goal;

  /// The clip that plays on the whole body as its index in the covers, or -1, its
  /// time, its speed, the time at which it begins to end, its share of the pose
  /// and whether its blow is over.
  int _act = -1;
  double _time = 0, _rate = 1, _ends = 0, _share = 0;
  bool _struck = false;

  /// The seconds until the next blow, until it thinks of another way, and until
  /// the next call.
  double _rest = 1, _think = 0, _calls = 2;

  /// Whether it stops the blow that comes now.
  bool _guards = false;

  double _vx = 0, _vz = 0, _yaw = 0, _dx = 0, _dz = 0;

  int get _blows => way.blows.length;
  bool get isBusy => _act >= 0;
  bool does(FriendAct a) => _act == _blows + a.index;

  /// Whether it is on its feet and can be fought.
  bool get isUp => agent != null && state != FriendState.down;

  @override
  bool get mayBeHit => isUp && _noHarm <= 0 && !_shows;

  @override
  double get every => friends.values.every;

  // alloc-cold: once per fight
  void begin(GameSession s) {
    final name = values.agent.toLowerCase();
    for (final a in fight.player.scene.handles) {
      if (a.nameLower == name) agent = a;
      if (values.holds.contains(a.nameLower)) _things.add(a);
    }
    final a = agent;
    if (a == null) return;
    a.liveInto(_was, 0);
    _hidden = !isShown(s, a);
    final [hx, hz] = values.at;
    fight.ground.nearest(hx, fight.y, hz, _at);
    feet.place(hx, _at[1].isFinite ? _at[1] : fight.y, hz);
    _yaw = libm.atan2(fight.x - hx, fight.z - hz);
    gait.stand(_yaw);
    _rest = _dice.between(0.5, 1.5);
    _calls = _dice.between(1.5, 3);
    // They do not all beat one at the same time.
    final k = friends.values, all = friends.all;
    _help = k.helpsEvery * all.indexOf(this) / all.length;
    final e = s.runtime.engine;
    for (final m in body.start(e, a.name, a.scene.name, s.animations)) {
      s.log('Free Combat: the game has no clip $m');
    }
    _show(s, a);
    _tell();
    _write(a);
  }

  final _at = Float64List(7);

  void _show(GameSession s, Agent a) {
    if (!isShown(s, a)) {
      _hidden = true;
      show(s, a, true);
    }
    for (var i = 0; i < _things.length; i++) {
      final t = _things[i];
      if (isShown(s, t)) continue;
      if (!_shown.contains(t)) _shown.add(t);
      show(s, t, true);
    }
  }

  // alloc-cold: once per fight
  /// Gives it back to the game, where the game had it.
  void end(GameSession s) {
    body.stop();
    final a = agent, p = _was;
    agent = null;
    for (final t in _shown) {
      show(s, t, false);
    }
    // The next scene can have it already, on a thing of its own.
    if (a == null || !a.alive || a.liveParent != null) return;
    a.placeWorld(p[0], p[1], p[2], p[3], p[4], p[5], p[6]);
    if (_hidden) show(s, a, false);
  }

  // alloc-cold: once per restore
  void restored(GameSession s) {
    if (agent case final a?) {
      body.restored(s.runtime.engine, a.name, s.animations);
    }
  }

  /// Goes on by [dt] seconds, after the enemies.
  void update(GameSession s, double dt) {
    final a = agent;
    if (a == null || !a.alive) return;
    _show(s, a);
    since += dt;
    _noHarm = math.max(0.0, _noHarm - dt);
    _rest = math.max(0.0, _rest - dt);
    _calls -= dt;
    if (friends.isLong) _help = math.max(0.0, _help - dt);
    if (state == FriendState.needs) _lookAround();
    _goOnState(s);
    if (!_shows) _choose();
    _goOnClip(s, dt);
    _step(dt);
    body.apply();
    _tell();
    _write(a);
  }

  // alloc-cold: once per ground
  /// Its place can be in a wall of the new ground.
  @override
  void takeGround(Ground of) {
    super.takeGround(of);
    if (agent == null || !of.nearest(x, feet.y, z, _at).isFinite) return;
    final dx = _at[0] - x, dz = _at[2] - z;
    if (_long(dx, dz) < 4 && !of.step(x, feet.y, z, 0.1, 0, _near)) {
      feet.place(_at[0], _at[1], _at[2]);
    }
  }

  final _near = Float64List(7);

  /// Tells its enemies where it is.
  void _tell() => view
    ..x = x
    ..y = feet.y
    ..z = z
    ..look = gait.trunk
    ..busyWith = isBusy && _act < _blows ? goal : null;

  void _goOnState(GameSession s) {
    final k = friends.values;
    switch (state) {
      case FriendState.needs:
        if (_ringed && ring.isEmpty) {
          _to(FriendState.thanks);
          play(FriendAct.thanks);
          friends.say(s, this, 'thanks', now: true);
        } else if (_ringed && _calls <= 0 && !isBusy && _left > 0.8) {
          _calls = _dice.between(9, 14);
          // The player is on the way or there already.
          if (_long(fight.x - x, fight.z - z) < _heard) return;
          friends.say(s, this, 'call');
          play(FriendAct.calls);
        }
      case FriendState.thanks:
        if (since < 1.2 || isBusy) return;
        _to(FriendState.fights);
        health = k.health;
      case FriendState.fights:
        if (_cheers) {
          _cheers = false;
          friends.say(s, this, 'fights');
        }
        if (since < k.heals) return;
        since = 0;
        health = math.min(k.health, health + 1);
      case FriendState.down:
        if (since > k.down && !does(FriendAct.rises)) {
          if (since < k.down + 0.3) play(FriendAct.rises);
          if (isBusy) return;
          _to(FriendState.fights);
          health = k.health;
          _noHarm = 2;
        }
    }
  }

  /// The distance to the player within which it does not call.
  static const _heard = 7.0;

  void _to(FriendState next) {
    state = next;
    since = 0;
  }

  // alloc-cold: some frames of a fight
  /// Takes those nearest to it into the ring, as soon as the enemies of the story
  /// are there.
  void _lookAround() {
    if (!_ringed) {
      final all = [
        for (final o in fight.foes)
          if (o.alive && o.target == null && o.values.manner == Manner.press) o,
      ];
      if (since < 0.3 || all.length < size) return;
      double way(Foe o) => _long(o.x - x, o.z - z);
      all.sort((a, b) => way(a).compareTo(way(b)));
      for (final o in all.take(size)) {
        ring.add(o);
        fight.enemies.turnTo(o, this);
      }
      _ringed = true;
    }
    for (var i = ring.length - 1; i >= 0; i--) {
      final o = ring[i], away = _long(o.x - x, o.z - z);
      // One that the player drew away does not hold it any more.
      final gone = !identical(o.target, this) && away > _held;
      if (!o.alive || gone) ring.removeAt(i);
    }
  }

  /// The distance within which one of the ring who fights the player holds it
  /// still.
  static const _held = 4.0;

  /// The seconds until a blow at it can land, or 9 without one.
  double get _left {
    var out = 9.0;
    for (var i = 0; i < fight.foes.length; i++) {
      final o = fight.foes[i];
      if (!o.alive || !identical(o.target, this) || o.striking < 0) continue;
      final to = o.landsIn;
      if (to >= 0) out = math.min(out, to);
    }
    return out;
  }

  static double _long(double x, double z) => rootOf(x * x + z * z);

  /// Finds the enemy that it fights, and begins a blow or a guard.
  void _choose() {
    if (goal case final g? when !g.alive) goal = null;
    if (!isUp || state == FriendState.thanks) return;
    if (!isBusy || _act < _blows && _struck) _guard();
    if (isBusy) return;
    if (_hurries) {
      goal = null;
      return;
    }
    _pick();
    final o = goal;
    if (o == null || _rest > 0 || o.noHarm > 0) return;
    final dx = o.x - x, dz = o.z - z, d = _long(dx, dz);
    if (wrapAngle(libm.atan2(dx, dz) - gait.trunk).abs() > 0.6) return;
    final first = (_dice.roll() * _blows).floor();
    for (var n = 0; n < _blows; n++) {
      final i = (first + n) % _blows, b = way.blows[i];
      if (d < b.least || d > b.reach - 0.1) continue;
      if (b.arrow > 0 && !_isFree(o)) continue;
      return _swing(i);
    }
  }

  /// Whether it leaves its enemies and runs to the player, as it is time for its
  /// show and nobody would see that here.
  bool get _hurries {
    final o = stunt;
    if (o == null || !o.isDue || !isFree) return false;
    return _long(fight.x - x, fight.z - z) > 7;
  }

  /// Whether an arrow to [o] meets no wall, and neither the player nor another
  /// friend.
  bool _isFree(Foe o) {
    final y = feet.y + _hand;
    if (fight.ground.flight(x, y, z, o.x, o.y + 1.1, o.z) < 0.97) return false;
    _line.set(x, y, z, o.x, o.y + 1.1, o.z);
    if (_line.touches(fight.x, fight.y, fight.z, 0.6, 2)) return false;
    for (var i = 0; i < friends.all.length; i++) {
      final f = friends.all[i];
      if (identical(f, this) || f.agent == null) continue;
      if (_line.touches(f.x, f.feet.y, f.z, 0.6, 2)) return false;
    }
    return true;
  }

  final _line = Line();

  /// The height from which an arrow flies.
  static const _hand = 1.3;

  void _pick() {
    var best = double.infinity;
    Foe? next;
    final f = fight, needs = state == FriendState.needs;
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (!o.alive || !o.attacks) continue;
      final own = identical(o.target, this);
      if (needs && !own && !ring.contains(o)) continue;
      var bad = _long(o.x - x, o.z - z);
      if (!needs) {
        // It stays with the player and leaves those behind who do not hold it.
        if (bad > friends.values.sees) continue;
        if (o.fromPlayer > friends.values.stays && (!own || bad > 2)) continue;
      }
      if (own) bad -= 2;
      if (identical(o, goal)) bad -= 1;
      // One that the player fights is the player's.
      if (identical(o, f.attack.busyWith)) bad += 8;
      if (!own && o.fromPlayer < friends.values.room) bad += 6;
      if (friends.isTaken(this, o)) bad += 4;
      if (bad >= best) continue;
      best = bad;
      next = o;
    }
    goal = next;
  }

  /// Raises the guard before a blow lands, or does not.
  void _guard() {
    if (_left > 0.35) {
      _guards = _dice.roll() < way.guards;
      return;
    }
    if (_guards) play(FriendAct.guard);
    _guards = false;
  }

  void _start(int i, double from, double rate, double ends) {
    _act = i;
    _time = from;
    _rate = rate;
    _ends = ends;
    _struck = false;
  }

  void _swing(int i) {
    final b = way.blows[i];
    _start(i, b.begin, b.rate, b.ends);
    // Among few enemies the most of the blows are the player's.
    final few = friends.alive < 4 && state == FriendState.fights ? 2.2 : 1.0;
    _rest = _dice.between(way.from, way.to) * few;
    if (_dice.roll() < 0.6) _sound(values.attack);
    fight.impact.says(fight.values.impact.swish, 0.7 * _loud);
  }

  // alloc-cold: some times in a show
  /// Plays the clip [i] of its show from [from] on until it begins to end at
  /// [ends].
  void acts(int i, {double from = 0, double ends = double.infinity}) {
    final n = way.covers.length + i;
    _start(n, from, 1, math.min(ends, body.coverLength(n) - 0.2));
  }

  /// The clip of the whole body begins to end now.
  void stops() => _ends = math.min(_ends, _time);

  void play(FriendAct a) {
    final i = _blows + a.index, c = way.acts[a.index];
    if (c.clip.isEmpty) return;
    // One who fell lies there until it gets up.
    final last = body.coverLength(i) - 0.2;
    final ends = a == FriendAct.falls ? double.infinity : last;
    _start(i, c.begin, c.rate, math.min(c.ends, ends));
  }

  /// How loud it is where the player is.
  double get _loud => math.max(0.25, 1 - _long(fight.x - x, fight.z - z) / 22);

  void _sound(List<SoundPick> all) => fight.impact.says(all, _loud);

  /// Goes on with the clip of the whole body.
  void _goOnClip(GameSession s, double dt) {
    if (_act < 0) {
      _share = 0;
      return;
    }
    _time = math.min(_time + dt * _rate, body.coverLength(_act));
    if (_act < _blows && !_struck) {
      final b = way.blows[_act];
      if (_time >= b.at) {
        _struck = true;
        b.arrow > 0 ? _shoots(b) : _strikes(b);
      }
    }
    final over = _time >= _ends;
    _share = clampDouble(_share + (over ? -dt / 0.16 : dt / 0.08), 0, 1);
    body.cover(_act, _time, _share, 0);
    if (over && _share == 0) _act = -1;
  }

  /// Lets the arrow of [b] fly to where the enemy will be.
  void _shoots(FriendBlow b) {
    final o = goal;
    if (o == null) return;
    final sn = libm.sin(gait.trunk), cs = libm.cos(gait.trunk);
    final ax = x + sn * 0.6, az = z + cs * 0.6, ay = feet.y + _hand;
    final fly = _long(o.x - ax, o.z - az) / b.arrow;
    final dx = o.x + o.vx * fly - ax, dz = o.z + o.vz * fly - az;
    final flat = math.max(0.1, _long(dx, dz)), v = b.arrow / flat;
    final arrows = fight.hands.arrows;
    arrows.shoot(
        ax,
        ay,
        az,
        dx * v,
        arrows.risesTo(flat, o.y + 1.15 - ay, b.arrow),
        dz * v,
      )
      ?..by = this
      ..harm = b.harm
      ..push = b.push;
  }

  /// The blow [b] hits those before it.
  void _strikes(FriendBlow b) {
    var left = b.most;
    if (goal case final o? when o.alive && _reaches(o, b)) {
      _hit(o, b);
      left--;
    }
    for (var i = 0; i < fight.foes.length && left > 0; i++) {
      final o = fight.foes[i];
      if (!o.alive || identical(o, goal) || !_reaches(o, b)) continue;
      _hit(o, b);
      left--;
    }
  }

  bool _reaches(Foe o, FriendBlow b) {
    final dx = o.x - x, dz = o.z - z;
    if (_long(dx, dz) > b.reach || o.noHarm > 0) return false;
    return wrapAngle(libm.atan2(dx, dz) - gait.trunk).abs() < b.wide;
  }

  void _hit(Foe o, FriendBlow b) {
    final dx = o.x - x, dz = o.z - z, d = math.max(1e-3, _long(dx, dz));
    fight.impact.says(fight.values.impact.hit, 0.8 * _loud);
    lands(o, dx / d, dz / d, push: b.push, harm: b.harm);
  }

  // alloc-cold: once per hit
  /// A blow or an arrow of this friend gets to [o] along [dx], [dz].
  void lands(
    Foe o,
    double dx,
    double dz, {
    required double push,
    required double harm,
    double hop = 0,
  }) {
    final f = fight, k = f.values.sword;
    if (o.armour case final a? when a.isWhole) {
      return o.push.start(dx, dz, a.values.push, 0.2, 0);
    }
    if (hop > 0) o.blast(dx, dz, push, hop);
    final stops = hop > 0 || o.hit(dx, dz, push, k, stops: true, flies: false);
    f.impact.says(o.values.struck, 0.8 * _loud);
    if (state == FriendState.needs) return _helpsItself(o, harm, stops);
    // The most of the dead are the player's.
    if (state != FriendState.fights || !friends.mayKill) return;
    if (!f.tells.strikes(o, harm, stops: stops)) return;
    friends.kills++;
    _cheers = _dice.roll() < 0.5;
  }

  /// The seconds until it can beat one of its ring.
  double _help = 0;

  /// The harm that beats any enemy, in whole swings of the player.
  static const _whole = 9.0;

  /// One in need only holds its ring off. In a fight that takes long it beats one
  /// of them now and then, and its usual blows count for the last one.
  void _helpsItself(Foe o, double harm, bool stops) {
    if (!friends.isLong || !ring.contains(o)) return;
    final whole = _help <= 0;
    if (!whole && ring.length > 1) return;
    if (whole) _help = friends.values.helpsEvery;
    fight.tells.strikes(o, whole ? _whole : harm, stops: stops);
  }

  /// Whether it has something to say about its last blow.
  bool _cheers = false;

  @override
  void reached(Foe o) {
    if (_noHarm > 0 || !isUp) return;
    final dx = x - o.x, dz = z - o.z, d = math.max(1e-3, _long(dx, dz));
    _noHarm = 0.6;
    if (does(FriendAct.guard)) {
      o.repel(-dx / d, -dz / d, 0.7, 0.5);
      fight.impact.says(fight.values.parry.sounds, 0.6 * _loud);
      _rest = math.min(_rest, 0.25);
      return;
    }
    _sound(values.hurt);
    _vx += dx / d * 3;
    _vz += dz / d * 3;
    if (state == FriendState.fights) {
      health--;
      since = 0;
    }
    if (health > 0) return play(FriendAct.hurt);
    _to(FriendState.down);
    play(FriendAct.falls);
    friends.leaves(this);
  }

  /// Moves it by its own steps.
  void _step(double dt) {
    final k = way.steps, f = fight;
    _think -= dt;
    if (_think <= 0) {
      _think = 0.15;
      final far = _shows
          ? stunt!.goes && _long(stunt!.goX - x, stunt!.goZ - z) > 4
          : _travels();
      far ? _comes() : _findWay();
    }
    final acts = _shows ? stunt : null, o = acts == null ? goal : null;
    final stays = acts != null
        ? !acts.goes
        : isBusy || !isUp || state == FriendState.thanks;
    final far = acts != null
        ? _long(acts.goX - x, acts.goZ - z) + 1
        : o == null
        ? _long(f.x - x, f.z - z) - friends.values.near
        : _long(o.x - x, o.z - z) - way.far;
    final goes = !stays && (_dx != 0 || _dz != 0);
    // It runs to a far enemy and steps around a near one.
    final speed = !goes ? 0.0 : (far > 1.5 ? k.walk : k.back * 0.9);
    final share = easeShare(dt, goes ? k.start : k.stop);
    _vx += (_dx * speed - _vx) * share;
    _vz += (_dz * speed - _vz) * share;
    if (_vx * _vx + _vz * _vz < 1e-3) _vx = _vz = 0;
    final fromX = x, fromZ = z;
    feet.move(f.ground, _vx * dt, _vz * dt, dt);
    if (!feet.free) {
      _think = 0;
      // It jumps up a block that is in its way.
      if (_climbs && _travels()) feet.jump(1.15);
    }
    _vx = (x - fromX) / dt;
    _vz = (z - fromZ) / dt;
    final still = !isBusy && acts == null && _vx * _vx + _vz * _vz < 0.1;
    _still = still ? _still + dt : 0;
    if (isUp) {
      final double look;
      if (acts != null && !(goes && far > 1.8)) {
        look = acts.look;
      } else if (goes && far > (o == null ? 0 : 3)) {
        look = libm.atan2(_dx, _dz);
      } else if (state == FriendState.thanks || o == null) {
        look = libm.atan2(f.x - x, f.z - z);
      } else {
        look = libm.atan2(o.x - x, o.z - z);
      }
      final turned = wrapAngle(look - _yaw);
      _yaw = wrapAngle(_yaw + clampDouble(turned, -_turns * dt, _turns * dt));
    }
    gait.update(dt, _vx, _vz, _yaw, _yaw, wants: speed);
    _stand
      ..time += dt
      ..share = way.stand.isEmpty ? 0 : (way.aims ? 1 : 1 - gait.moving);
  }

  static const _turns = 6.0;

  /// Whether it goes to the player, as it has nobody to fight.
  bool _travels() =>
      goal == null &&
      state == FriendState.fights &&
      _long(fight.x - x, fight.z - z) > friends.values.near;

  /// Takes the way of the ground to the player.
  void _comes() {
    fight.ground.way(x, feet.y, z, _at);
    _dx = _at[0];
    _dz = _at[1];
    _climbs = _at[2] > 0;
  }

  /// Whether the way to the player goes up a block. The way is found again before
  /// the next step after a snapshot.
  bool _climbs = false;

  /// Chooses the best of some ways, one of which is to stay.
  void _findWay() {
    const step = 0.7;
    // One who has stood for a while, such as an archer with somebody in the line,
    // takes the best place beside.
    var best = _still > _patience ? double.infinity : _bad(x, z) - 0.12;
    final hadX = _dx, hadZ = _dz;
    _dx = _dz = 0;
    for (var i = 0; i < 16; i++) {
      final a = (i + 0.0) * math.pi / 8, dx = libm.sin(a), dz = libm.cos(a);
      if (!fight.ground.step(x, feet.y, z, dx * step, dz * step, _at)) continue;
      // It does not turn back without a reason.
      final bad =
          _bad(x + dx * step, z + dz * step) - (dx * hadX + dz * hadZ) * 0.1;
      if (bad >= best) continue;
      best = bad;
      _dx = dx;
      _dz = dz;
    }
  }

  /// The seconds for which it has only stood there, and those after which it goes to
  /// another place.
  double _still = 0;
  static const _patience = 1.3;

  /// How bad the place [px], [pz] is for it.
  double _bad(double px, double pz) {
    final f = fight, k = friends.values, limits = f.values.place.limits;
    var bad = 0.0;
    if (stunt case final a? when a.holds) {
      // It runs through the crowd to its place.
      bad = 3 * _long(a.goX - px, a.goZ - pz);
      for (var i = 0; i < f.foes.length; i++) {
        final o = f.foes[i];
        if (!o.alive) continue;
        bad += math.max<double>(0.0, 0.9 - _long(o.x - px, o.z - pz));
      }
      return bad;
    }
    if (goal case final o?) {
      final d = _long(o.x - px, o.z - pz), middle = (way.near + way.far) / 2;
      bad +=
          math.max(0.0, d - way.far) + 0.4 * math.max<double>(0.0, d - middle);
      bad += 2 * math.max<double>(0.0, way.near - d);
    }
    for (var i = 0; i < f.foes.length; i++) {
      final o = f.foes[i];
      if (!o.alive) continue;
      bad += 2 * math.max<double>(0.0, way.keeps - _long(o.x - px, o.z - pz));
    }
    if (state == FriendState.needs) {
      final home = _long(values.at[0] - px, values.at[1] - pz);
      bad +=
          5 * math.max<double>(0.0, home - 1) +
          20 * math.max<double>(0.0, home - 2.5);
    }
    bad += 3 * math.max<double>(0.0, k.room - _long(f.x - px, f.z - pz));
    bad += _before(px, pz) + friends.crowds(this, px, pz);
    bad += 4 * f.eyes.crowd.inThings(px, pz);
    if (!limits.isEmpty && !limits.holds(px, pz)) bad += 6;
    return bad;
  }

  /// How far the place [px], [pz] is in the view of the player, between the camera
  /// and a place some metres before the player.
  double _before(double px, double pz) {
    final c = fight.follow;
    final sn = libm.sin(c.yaw), cs = libm.cos(c.yaw);
    final dx = px - c.x, dz = pz - c.z, ahead = dx * sn + dz * cs;
    if (ahead < -0.5 || ahead > c.away + 4) return 0;
    return 2 * math.max(0.0, 1 - (dx * cs - dz * sn).abs());
  }

  void _write(Agent a) {
    final b = body, to = b.yaw, h = to / 2;
    final sn = libm.sin(to), cs = libm.cos(to), sx = b.slideX, sz = b.slideZ;
    a.placeWorld(
      x - sx * cs - sz * sn,
      feet.shown + lift,
      z + sx * sn - sz * cs,
      0,
      libm.sin(h),
      0,
      libm.cos(h),
    );
  }

  @override
  void snapWrite(SnapWriter w) {
    super.snapWrite(w);
    int of(Foe? o) => o == null ? -1 : fight.foes.indexOf(o);
    w
      ..ref(agent)
      ..list(_things, w.ref)
      ..list(_shown, w.ref)
      ..boolean(_hidden)
      ..doubles(_was)
      ..doubles([lift])
      ..uint(state.index)
      ..list(ring, (o) => w.int_(of(o)))
      ..boolean(_ringed)
      ..boolean(_struck)
      ..boolean(_guards)
      ..boolean(_cheers)
      ..f64(_stand.time)
      ..int_(of(goal))
      ..int_(_act)
      ..doubles([since, health, _noHarm, _time, _rate, _ends, _share, _help])
      ..doubles([_rest, _think, _calls, _vx, _vz, _yaw, _dx, _dz, _still]);
    _dice.snapWrite(w);
    feet.snapWrite(w);
    gait.snapWrite(w);
    body.snapWrite(w);
    shape.snapWrite(w);
  }

  /// Reads after the enemies of the fight.
  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    Foe? at(int i) => i < 0 ? null : fight.foes[i];
    agent = r.ref<Agent?>();
    r.listInto(_things, r.ref<Agent>);
    r.listInto(_shown, r.ref<Agent>);
    _hidden = r.boolean();
    _was.setAll(0, r.doubles());
    lift = r.doubles()[0];
    state = FriendState.values[r.uint()];
    r.listInto(ring, () => at(r.int_())!);
    _ringed = r.boolean();
    _struck = r.boolean();
    _guards = r.boolean();
    _cheers = r.boolean();
    _stand.time = r.f64();
    goal = at(r.int_());
    _act = r.int_();
    final d = r.doubles(), e = r.doubles();
    since = d[0];
    health = d[1];
    _noHarm = d[2];
    _time = d[3];
    _rate = d[4];
    _ends = d[5];
    _share = d[6];
    _help = d[7];
    _rest = e[0];
    _think = e[1];
    _calls = e[2];
    _vx = e[3];
    _vz = e[4];
    _yaw = e[5];
    _dx = e[6];
    _dz = e[7];
    _still = e[8];
    _dice.snapRead(r);
    feet.snapRead(r);
    gait.snapRead(r);
    body.snapRead(r);
    shape.snapRead(r);
  }
}
