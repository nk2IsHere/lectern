// A block of TNT that a friend throws into the thickest part of the crowd.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import 'body.dart' show BodyCover;
import 'bomb.dart';
import 'bridge.dart';
import 'friend.dart';
import 'gait.dart' show rootOf;
import 'show.dart';
import 'show_values.dart';
import 'shown.dart' show lightAs;

/// How far a block is.
enum ChargePhase { off, runs, lifts, tosses, flies, lies }

/// The TNT of [friend].
final class Charge extends Show {
  Charge(Friend friend, this.values) : super(friend, values.times) {
    wait = values.times.from;
  }
  final ChargeValues values;

  ChargePhase phase = ChargePhase.off;

  /// The seconds of the phase.
  double time = 0;

  /// The seconds for which one holds it at most until the player is out of the
  /// way.
  static const _holds = 1.5;

  /// The place to which it flies, the one from which it does and its speed up.
  double x = 0, y = 0, z = 0;
  double _fromX = 0, _fromY = 0, _fromZ = 0, _rises = 0;

  /// The block and its white one, which shows at each flash.
  ShowPart? _block, _white;

  /// Where the middle of the block is.
  final at = Vector3.zero();

  /// The fall in metres per second in a second.
  static const _gravity = 18.0;

  /// The place of the block over the head in the clips.
  static const _high = 2.55, _ahead = 0.34;

  late final BombValues? _bomb = fight.values.foes[values.like]?.bomb;

  @override
  bool get isOn => phase != ChargePhase.off;
  @override
  bool get holds => isOn && phase.index < ChargePhase.flies.index;
  @override
  bool get goes => phase == ChargePhase.runs;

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
  bool take(GameSession s, String name, Agent a) {
    if (name != 'charge' && name != 'flash') return false;
    final p = _part(a)..shown = true;
    lightAs(s, fight.player, a);
    p.shows(s, false);
    name == 'charge' ? _block = p : _white = p;
    return true;
  }

  // alloc-cold: once per thing and fight
  ShowPart _part(Agent a) => ShowPart(a, middle: values.middle);

  void _to(ChargePhase next) {
    phase = next;
    time = 0;
  }

  @override
  bool begins(GameSession s) {
    if (_block == null || _bomb == null) return false;
    goX = friend.x;
    goZ = friend.z;
    if (!_isGood(goX, goZ) && !_findStand() || !_find()) return false;
    friend.friends.leaves(friend);
    _to(ChargePhase.runs);
    return true;
  }

  /// Whether the player sees the one who throws well at that place.
  bool _isGood(double px, double pz) {
    final far = math.max(10.0, _toLens + 3);
    return friend.friends.shows.seesWell(px, fight.y + 2.2, pz, 4, far);
  }

  /// The distance from the camera to the player. It grows with the crowd.
  double get _toLens {
    final f = fight, c = f.follow, dx = f.x - c.x, dz = f.z - c.z;
    return rootOf(dx * dx + dz * dz);
  }

  /// Finds the nearest place before the player where one sees the throw well.
  bool _findStand() {
    final f = fight, shows = friend.friends.shows, to = f.follow.yaw;
    var best = 10.0;
    for (final r in const [2.4, 3.4, 4.4]) {
      for (final off in const [0.5, -0.5, 0.8, -0.8, 0.3, -0.3]) {
        final px = f.x + libm.sin(to + off) * r;
        final pz = f.z + libm.cos(to + off) * r;
        final dx = px - friend.x, dz = pz - friend.z;
        final way = rootOf(dx * dx + dz * dz);
        if (way >= best || !shows.stands(px, pz) || !_isGood(px, pz)) continue;
        if (shows.toOurs(px, pz, friend) < 1.4) continue;
        best = way;
        goX = px;
        goZ = pz;
      }
    }
    return best < 10;
  }

  // alloc-cold: once per show
  void _lifts(GameSession s) {
    _to(ChargePhase.lifts);
    _carry(s, 0);
    friend.acts(0, ends: values.lifts + _holds);
    fight.impact.says(values.fuse, 1);
  }

  /// Finds the thickest part of the crowd in the middle half of the frame, away
  /// from all of ours. For the throw itself, [now], one enemy is enough, and a
  /// place outside of that half counts less, as the player may have turned.
  bool _find({bool now = false}) {
    final k = values, f = fight, shows = friend.friends.shows;
    // After a time a smaller group is enough.
    final least = now
        ? 1
        : wait > -3
        ? k.least
        : (wait > -6 ? k.least - 1 : 2);
    // Near the player and never between him and the camera, wherever that is.
    final near = _toLens, far = now ? 11.0 : 9.0;
    var best = 0.0, found = false;
    for (final o in f.foes) {
      if (!o.alive || o.target != null) continue;
      final ox = o.x - f.x, oz = o.z - f.z, way = rootOf(ox * ox + oz * oz);
      // At its place and somewhat behind it, as the crowd is close to the player.
      for (var i = 0; i < 3; i++) {
        final on = way < 0.1 ? 1.0 : 1 + i * 0.9 / way;
        final px = f.x + ox * on, pz = f.z + oz * on, n = _around(px, pz);
        final jx = px - f.x, jz = pz - f.z;
        if (jx * jx + jz * jz > far * far) continue;
        final off = shows.offAt(px, pz) - 0.5;
        final worth = off > 0 ? n - 12 * off : n + 0.0;
        if (n < least || found && worth <= best || !_may(px, pz)) continue;
        // The whole of the blast is in the frame.
        final part = now ? 0.85 : 0.5;
        if (!shows.seesWell(px, f.y + 1, pz, near, 18, part: part)) continue;
        if (!shows.stands(px, pz)) continue;
        found = true;
        best = worth;
        x = px;
        y = f.y;
        z = pz;
      }
    }
    look = libm.atan2(x - goX, z - goZ);
    return found;
  }

  /// The number of enemies that its blast would kill there.
  int _around(double px, double pz) {
    var n = 0;
    for (final p in fight.foes) {
      if (!p.alive) continue;
      final dx = p.x - px, dz = p.z - pz;
      if (dx * dx + dz * dz < 3 * 3) n++;
    }
    return n;
  }

  /// Moves the place away from the player, who came near to it.
  void _keepOff() {
    final dx = x - fight.x, dz = z - fight.z, d = rootOf(dx * dx + dz * dz);
    final far = values.clear[0];
    if (d >= far) return;
    x = fight.x + (d < 0.1 ? far : dx / d * far);
    z = fight.z + (d < 0.1 ? 0 : dz / d * far);
    look = libm.atan2(x - goX, z - goZ);
  }

  /// Whether the place is far enough from all of ours and in reach.
  bool _may(double px, double pz) {
    final k = values, f = fight, dx = px - goX, dz = pz - goZ;
    final far = rootOf(dx * dx + dz * dz);
    if (far < k.reach[0] || far > k.reach[1]) return false;
    if (friend.friends.shows.toOurs(px, pz, friend) < k.clear[1]) return false;
    final jx = f.x - px, jz = f.z - pz;
    if (rootOf(jx * jx + jz * jz) < k.clear[0]) return false;
    // The place of the player as it lands.
    final lx = jx + f.vx, lz = jz + f.vz;
    if (rootOf(lx * lx + lz * lz) < k.clear[0] - 1) return false;
    // Over the middle of its bow and down again.
    final mx = goX + dx / 2, mz = goZ + dz / 2, my = f.y + 5;
    final g = f.ground, hy = f.y + _high;
    return g.flight(goX, hy, goZ, mx, my, mz) > 0.97 &&
        g.flight(mx, my, mz, px, f.y + 1, pz) > 0.97;
  }

  @override
  void update(GameSession s, double dt) {
    final k = values;
    time += dt;
    switch (phase) {
      case ChargePhase.runs:
        final dx = goX - friend.x, dz = goZ - friend.z;
        if (dx * dx + dz * dz < 0.4 * 0.4 && _isGood(friend.x, friend.z)) {
          _lifts(s);
        } else if (time > 3.5) {
          // Somebody is in the way, or the player looks elsewhere.
          _to(ChargePhase.off);
          wait = 1;
          count--;
        }
      case ChargePhase.lifts:
        goX = friend.x;
        goZ = friend.z;
        _carry(s, math.min(1.0, time / 0.22));
        if (time < k.lifts) return;
        // The crowd and the player have gone on.
        if (!_find(now: true)) {
          if (time < k.lifts + _holds) return;
          _keepOff();
        }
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

  /// The seconds of a flash, and those on the ground before the second one.
  static const _flash = 0.16, _second = 0.55;

  /// Whether it is white: once in the hands and once before the blast.
  bool get _isWhite {
    final since = switch (phase) {
      ChargePhase.lifts => time - values.lifts * 0.6,
      ChargePhase.lies => time - values.lies * _second,
      _ => -1.0,
    };
    return since > 0 && since < _flash;
  }

  /// Puts the middle of the block there.
  void _put(
    GameSession s,
    double px,
    double py,
    double pz,
    double over, {
    double part = 1,
  }) {
    final k = values, block = _block!;
    final left = phase == ChargePhase.lies ? k.lies - time : 9.0;
    final white = _isWhite;
    // It swells in the last moment.
    final swells = left < 0.25 ? 0.18 * (1 - left / 0.25) : 0.0;
    final size = k.size * (part + swells);
    at.setValues(px, py, pz);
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
      s.named(bomb.at),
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
      ..doubles([time, x, y, z, _fromX, _fromY, _fromZ, _rises])
      ..ref(_block?.agent)
      ..ref(_white?.agent)
      ..boolean(_block?.shown ?? false)
      ..boolean(_white?.shown ?? false)
      ..doubles([_block?.size ?? 1, _white?.size ?? 1]);
  }

  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    phase = ChargePhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    x = d[1];
    y = d[2];
    z = d[3];
    _fromX = d[4];
    _fromY = d[5];
    _fromZ = d[6];
    _rises = d[7];
    final a = r.ref<Agent?>(), b = r.ref<Agent?>();
    final on = r.boolean(), flash = r.boolean();
    _block = a == null ? null : (_part(a)..shown = on);
    _white = b == null ? null : (_part(b)..shown = flash);
    final sizes = r.doubles();
    _block?.size = sizes[0];
    _white?.size = sizes[1];
  }
}
