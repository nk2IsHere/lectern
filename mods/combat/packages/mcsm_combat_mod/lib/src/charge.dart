// A block of TNT that a friend throws into the thickest part of the crowd.
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show BodyCover;
import 'bomb.dart';
import 'friend.dart';
import 'gait.dart' show rootOf;
import 'show.dart';
import 'show_values.dart';
import 'shown.dart' show lightAs;

/// How far a block is.
enum ChargePhase { off, lifts, tosses, flies, lies }

/// The TNT of [friend].
final class Charge extends Show {
  Charge(Friend friend, this.values) : super(friend, values.times) {
    wait = values.times.from;
  }
  final ChargeValues values;

  ChargePhase phase = ChargePhase.off;

  /// The seconds of the phase and those since the fuse burns.
  double time = 0, _burns = 0;

  /// The place to which it flies, the one from which it does and its speed up.
  double x = 0, y = 0, z = 0;
  double _fromX = 0, _fromY = 0, _fromZ = 0, _rises = 0;

  /// The block and its white one, which shows at each flash.
  ShowPart? _block, _white;

  /// The fall in metres per second in a second.
  static const _gravity = 18.0;

  /// The place of the block over the head in the clips.
  static const _high = 2.55, _ahead = 0.34;

  late final BombValues? _bomb = fight.values.foes[values.like]?.bomb;

  @override
  bool get isOn => phase != ChargePhase.off;
  @override
  bool get holds => phase == ChargePhase.lifts || phase == ChargePhase.tosses;
  @override
  bool get goes => false;

  @override
  double get needs =>
      values.lifts + values.flies + values.lies + values.leaves + 0.5;

  @override
  late final List<BodyCover> covers = [
    (clip: values.holds, legs: false),
    (clip: values.tosses, legs: false),
  ];

  @override
  List<(String, String, String)> get things => [
    ('charge', values.block, ''),
    ('flash', values.block, values.white),
  ];

  // alloc-cold: once per thing and fight
  @override
  bool take(GameSession s, String name, GameAgent a) {
    if (name != 'charge' && name != 'flash') return false;
    final p = ShowPart(a)..shown = true;
    lightAs(s, fight.player, a);
    p.shows(s, false);
    name == 'charge' ? _block = p : _white = p;
    return true;
  }

  void _to(ChargePhase next) {
    phase = next;
    time = 0;
  }

  @override
  bool begins(GameSession s) {
    if (_block == null || _bomb == null || !_find()) return false;
    // Best with the one who throws in the frame too.
    final shows = friend.friends.shows;
    if (wait > -6 && !shows.sees(friend.x, fight.y + 1.6, friend.z)) {
      return false;
    }
    _to(ChargePhase.lifts);
    _burns = 0;
    friend
      ..acts(0, ends: values.lifts)
      ..friends.leaves(friend);
    fight.impact.says(values.fuse, 1);
    return true;
  }

  /// Finds the thickest part of the crowd that the player sees, away from all of
  /// ours.
  bool _find() {
    final k = values, f = fight, shows = friend.friends.shows;
    var most = k.least - 1;
    for (final o in f.foes) {
      if (!o.alive || o.target != null) continue;
      var n = 0;
      for (final p in f.foes) {
        if (!p.alive) continue;
        final dx = p.x - o.x, dz = p.z - o.z;
        if (dx * dx + dz * dz < 3 * 3) n++;
      }
      if (n <= most || !_may(o.x, o.z)) continue;
      if (!shows.stands(o.x, o.z) || !shows.sees(o.x, f.y + 1, o.z)) continue;
      most = n;
      x = o.x;
      y = f.y;
      z = o.z;
    }
    look = libm.atan2(x - friend.x, z - friend.z);
    return most >= k.least;
  }

  /// Whether the place is far enough from all of ours and in reach.
  bool _may(double px, double pz) {
    final k = values, dx = px - friend.x, dz = pz - friend.z;
    final far = rootOf(dx * dx + dz * dz);
    if (far < k.reach[0] || far > k.reach[1]) return false;
    if (friend.friends.shows.toOurs(px, pz, friend) < k.clear) return false;
    // Over the middle of its bow and down again.
    final mx = friend.x + dx / 2, mz = friend.z + dz / 2, my = fight.y + 5;
    final g = fight.ground, hy = fight.y + _high;
    return g.flight(friend.x, hy, friend.z, mx, my, mz) > 0.97 &&
        g.flight(mx, my, mz, px, fight.y + 1, pz) > 0.97;
  }

  @override
  void update(GameSession s, double dt) {
    final k = values;
    time += dt;
    _burns += dt;
    switch (phase) {
      case ChargePhase.lifts:
        _carry(s, math.min(1.0, time / 0.22));
        if (time < k.lifts) return;
        // The crowd has gone on.
        _find();
        _to(ChargePhase.tosses);
        friend
          ..acts(1, from: k.begin)
          ..friends.say(s, friend, 'throws', now: true);
      case ChargePhase.tosses:
        _carry(s, 1);
        if (time < k.leaves - k.begin) return;
        fight.impact.says(k.toss, 1);
        _leaves();
        _to(ChargePhase.flies);
      case ChargePhase.flies:
        final t = math.min(1.0, time / k.flies), on = t * k.flies;
        _put(
          s,
          _fromX + (x - _fromX) * t,
          _fromY + _rises * on - _gravity * on * on / 2,
          _fromZ + (z - _fromZ) * t,
          k.turns * 2 * math.pi * t,
        );
        if (time < k.flies) return;
        fight.impact.says(k.lands, 1);
        _to(ChargePhase.lies);
      case ChargePhase.lies:
        // It jumps once on the ground.
        final t = time / 0.28, up = t < 1 ? 0.22 * 4 * t * (1 - t) : 0.0;
        _put(s, x, y + k.size / 2 + up, z, k.turns * 2 * math.pi);
        if (time < k.lies) return;
        _explodes(s);
      case ChargePhase.off:
    }
  }

  /// Holds it over the head, with the [part] of its size and height.
  void _carry(GameSession s, double part) {
    final to = friend.gait.trunk, high = _high * (0.7 + 0.3 * part);
    _put(
      s,
      friend.x + libm.sin(to) * _ahead,
      friend.feet.shown + high,
      friend.z + libm.cos(to) * _ahead,
      0,
      part: 0.3 + 0.7 * part,
    );
  }

  /// Plans the bow from the hands to its place.
  void _leaves() {
    final k = values, to = friend.gait.trunk;
    _fromX = friend.x + libm.sin(to) * _ahead;
    _fromY = friend.feet.shown + _high;
    _fromZ = friend.z + libm.cos(to) * _ahead;
    look = libm.atan2(x - _fromX, z - _fromZ);
    final down = y + k.size / 2 - _fromY;
    _rises = down / k.flies + _gravity * k.flies / 2;
  }

  /// Puts the block there and lets it flash, faster near the end.
  void _put(
    GameSession s,
    double px,
    double py,
    double pz,
    double over, {
    double part = 1,
  }) {
    final k = values, block = _block!;
    final whole = k.lifts + k.leaves - k.begin + k.flies + k.lies;
    final left = whole - _burns, beat = left < 0.9 ? 0.16 : 0.36;
    final white = _burns % beat > beat * 0.6;
    // It swells in the last moment.
    final swells = left < 0.25 ? 0.18 * (1 - left / 0.25) : 0.0;
    final size = k.size * (part + swells);
    if (phase == ChargePhase.lifts && time < 0.4 || swells > 0) {
      block.sizes(s, size);
      _white?.sizes(s, size * 1.02);
    }
    block
      ..shows(s, !white || _white == null)
      ..place(px, py, pz, look, over);
    _white
      ?..shows(s, white)
      ..place(px, py, pz, look, over);
  }

  // alloc-cold: once per show
  void _explodes(GameSession s) {
    final k = values, bomb = _bomb!, f = fight;
    explode(f, bomb, x, z, (k.takes, k.staggers, k.throws), by: friend);
    f.tells.explodes(bomb, x, y, z);
    final close = rootOf((x - f.x) * (x - f.x) + (z - f.z) * (z - f.z)) < 8;
    f.blasts.start(
      s,
      bomb.blast,
      x,
      y,
      z,
      s.scenes.findAgent(bomb.at),
      close: close,
      breaks: k.breaks,
    );
    friend.friends.say(s, friend, 'blast', now: true);
    end(s);
    wait = times.every;
  }

  // alloc-cold: once per show and fight
  @override
  void end(GameSession s) {
    for (final p in [?_block, ?_white]) {
      if (!p.agent.alive) continue;
      p
        ..shows(s, false)
        ..sizes(s, values.size);
    }
    _to(ChargePhase.off);
  }

  @override
  void snapWrite(SnapWriter w) {
    super.snapWrite(w);
    w
      ..uint(phase.index)
      ..doubles([time, _burns, x, y, z, _fromX, _fromY, _fromZ, _rises])
      ..ref(_block?.agent)
      ..ref(_white?.agent)
      ..boolean(_block?.shown ?? false)
      ..boolean(_white?.shown ?? false);
  }

  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    phase = ChargePhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    _burns = d[1];
    x = d[2];
    y = d[3];
    z = d[4];
    _fromX = d[5];
    _fromY = d[6];
    _fromZ = d[7];
    _rises = d[8];
    final a = r.ref<GameAgent?>(), b = r.ref<GameAgent?>();
    final on = r.boolean(), flash = r.boolean();
    _block = a == null ? null : (ShowPart(a)..shown = on);
    _white = b == null ? null : (ShowPart(b)..shown = flash);
  }
}
