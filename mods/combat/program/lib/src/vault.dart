// A leap of a friend over the heads into the crowd, with a turn in the air and a
// blow as it lands.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart' show BodyCover;
import 'foe.dart';
import 'friend.dart';
import 'gait.dart' show rootOf;
import 'show.dart';
import 'show_values.dart';

/// How far the leap is.
enum VaultPhase { off, runs, leaps }

/// The leap of [friend].
final class Vault extends Show {
  Vault(Friend friend, this.values) : super(friend, values.times) {
    wait = values.times.from;
  }
  final VaultValues values;

  VaultPhase phase = VaultPhase.off;

  /// The seconds of the phase, and those for which there was a place all the
  /// time.
  double time = 0, _ready = 0;

  /// The least seconds with a place before the feet leave the ground. One leaps
  /// less often so, and not as the player turns away.
  static const _steady = 0.5;

  /// The place of the landing, and the one from which it leaps.
  double x = 0, y = 0, z = 0;
  double _fromX = 0, _fromZ = 0;
  bool _landed = false;

  /// How the weapon sat in the hand before, and whether it has the grip of the
  /// clip now.
  final _grip = <double>[];
  bool _held = false;

  /// Whether the body is in the air, over the others.
  bool get flies =>
      phase == VaultPhase.leaps &&
      !_landed &&
      values.begin + time > values.jumps - 0.1;

  @override
  bool get isOn => phase != VaultPhase.off;
  @override
  bool get holds => isOn;
  @override
  bool get goes => phase == VaultPhase.runs;
  @override
  double get needs => 2.5;

  @override
  late final List<BodyCover> covers = [(clip: values.clip, legs: false)];
  @override
  List<(String, String, String)> get things => const [];
  @override
  bool take(String name, Agent a) => false;

  void _to(VaultPhase next) {
    phase = next;
    time = 0;
  }

  @override
  bool begins() {
    final f = friend;
    if (!_find(9, now: false)) return false;
    goX = x;
    goZ = z;
    _ready = 0;
    look = libm.atan2(x - f.x, z - f.z);
    f.friends.leaves(f);
    _to(VaultPhase.runs);
    return true;
  }

  /// Finds the thickest part of the crowd within [far] of the friend on which one
  /// can land, at best somewhat beside the player as the camera sees it. For the
  /// leap [now] the way through the air has to be free too.
  bool _find(double far, {required bool now}) {
    final k = values, f = fight, all = f.foes;
    var best = double.negativeInfinity;
    // The player can be on a block or in a jump.
    y = friend.feet.ground;
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!o.alive) continue;
      final dx = o.x - friend.x, dz = o.z - friend.z;
      final way = rootOf(dx * dx + dz * dz);
      if (way < k.reach[0] || way > far) continue;
      final n = _around(o.x, o.z), aside = _aside(o.x, o.z);
      final hidden = aside < 1 ? -1.5 : (aside < 2.2 ? 2.5 : 0.0);
      if (n < k.least || n + hidden <= best) continue;
      if (!_may(o.x, o.z) || now && !_isOpen(o.x, o.z)) continue;
      best = n + hidden;
      x = o.x;
      z = o.z;
    }
    return best.isFinite;
  }

  /// The distance from [px], [pz] to the line from the camera through the player.
  double _aside(double px, double pz) {
    final f = fight, c = f.follow, jx = f.x - c.x, jz = f.z - c.z;
    final far = rootOf(jx * jx + jz * jz);
    if (far < 0.1) return 0;
    return ((px - c.x) * jz - (pz - c.z) * jx).abs() / far;
  }

  /// Whether the place [px], [pz] is behind the player, seen from the camera, or
  /// [beside] as far away as the player.
  bool _isBeyond(double px, double pz, {bool beside = false}) {
    final f = fight, c = f.follow, jx = f.x - c.x, jz = f.z - c.z;
    final far = rootOf(jx * jx + jz * jz), dx = px - c.x, dz = pz - c.z;
    if (far < 0.1) return false;
    if (beside) return dx * dx + dz * dz >= far * far;
    return (dx * jx + dz * jz) / far > far + 0.3;
  }

  /// Whether no point of the way through the air to [px], [pz] is between the
  /// camera and the player or nearer to the camera.
  bool _isOpen(double px, double pz) {
    for (var i = 0; i <= 4; i++) {
      final wx = friend.x + (px - friend.x) * i / 4;
      final wz = friend.z + (pz - friend.z) * i / 4;
      if (!_isBeyond(wx, wz, beside: true)) return false;
      if (_aside(wx, wz) < 1 && !_isBeyond(wx, wz)) return false;
    }
    return true;
  }

  int _around(double px, double pz) {
    final all = fight.foes, far = values.takes;
    var n = 0;
    for (var i = 0; i < all.length; i++) {
      final o = all[i], dx = o.x - px, dz = o.z - pz;
      if (o.alive && dx * dx + dz * dz < far * far) n++;
    }
    return n;
  }

  /// Whether a body has room at [px], [pz] beside the blocks of the player and
  /// not on one.
  bool _isGround(double px, double pz) {
    final shows = friend.friends.shows;
    return shows.standsAt(px, y, pz) &&
        shows.hasRoomAt(px, y, pz) &&
        fight.blocks.blockAt(px, y - 0.5, pz) == null;
  }

  /// Whether the landing is in the view, on free ground, off the blocks of the
  /// player and off all of ours.
  bool _may(double px, double pz) {
    final f = fight, shows = friend.friends.shows;
    if (shows.toOurs(px, pz, friend) < values.clear) return false;
    if (!shows.seesWell(px, y + 1.2, pz, 7, 12, part: 0.5)) return false;
    if (!_isBeyond(px, pz)) return false;
    if (!_isGround(px, pz)) return false;
    final high = y + 2.6, mx = (friend.x + px) / 2, mz = (friend.z + pz) / 2;
    final g = f.ground;
    return g.flight(friend.x, y + 1.5, friend.z, mx, high, mz) > 0.97 &&
        g.flight(mx, high, mz, px, y + 1, pz) > 0.97;
  }

  @override
  void update(double dt) {
    final k = values, f = friend;
    time += dt;
    switch (phase) {
      case VaultPhase.runs:
        if (_find(k.reach[1], now: true)) {
          // It stands and looks there for a moment.
          goX = f.x;
          goZ = f.z;
          look = libm.atan2(x - f.x, z - f.z);
          _ready += dt;
          if (_ready >= _steady - (k.jumps - k.begin)) _leaps();
          return;
        }
        if (_ready > 0) {
          _ready = 0;
          goX = x;
          goZ = z;
        }
        if (time < 3.5) return;
        // The crowd went elsewhere.
        _to(VaultPhase.off);
        wait = 2;
        count--;
      case VaultPhase.leaps:
        final at = k.begin + time;
        if (at < k.jumps && !(_may(x, z) && _isOpen(x, z))) {
          // The player turned away. The body goes back to its steps.
          end();
          wait = 1.5;
          count--;
          return f.stops();
        }
        if (!_landed) _flies(at);
        _holds(on: true);
        if (!_landed && at >= k.lands) {
          _landed = true;
          _strikes();
        }
        if (at < k.ends) return;
        end();
        wait = times.every;
      case VaultPhase.off:
    }
    // Nobody sees where it stood.
    f.lift = 0;
  }

  // alloc-cold: once per show
  void _leaps() {
    _to(VaultPhase.leaps);
    _landed = false;
    _fromX = friend.x;
    _fromZ = friend.z;
    look = libm.atan2(x - _fromX, z - _fromZ);
    friend
      ..acts(0, from: values.begin, ends: values.ends)
      ..turns(look)
      ..friends.say(friend, 'leaps', now: true);
    fight.impact.says(values.jump, 1);
  }

  /// Moves the body along its way in the air. The clip has the height.
  void _flies(double at) {
    final k = values;
    // One of ours who comes there keeps the place, and so does a new block.
    if (at < k.lands - 0.1) {
      _keepOff();
      if (!_isGround(x, z)) _leavesBlock();
    }
    final part = (at - k.jumps) / (k.lands - k.jumps);
    final on = part < 0 ? 0.0 : (part > 1 ? 1.0 : part);
    friend.feet.place(
      _fromX + (x - _fromX) * on,
      y,
      _fromZ + (z - _fromZ) * on,
    );
  }

  /// Moves the landing towards the nearest free ground around it.
  void _leavesBlock() {
    for (var far = 0.5; far < 2.2; far += 0.4) {
      for (var i = 0; i < 8; i++) {
        final to = i * math.pi / 4, dx = libm.sin(to), dz = libm.cos(to);
        if (!_isGround(x + dx * far, z + dz * far)) continue;
        x += dx * 0.12;
        z += dz * 0.12;
        return;
      }
    }
  }

  /// Moves the landing off all of ours who came near to it.
  void _keepOff() {
    final f = fight, all = friend.friends.all;
    _goesOff(f.x, f.z);
    for (var i = 0; i < all.length; i++) {
      final o = all[i];
      if (!identical(o, friend) && o.agent != null) _goesOff(o.x, o.z);
    }
  }

  void _goesOff(double px, double pz) {
    final dx = x - px, dz = z - pz, d = rootOf(dx * dx + dz * dz);
    if (d >= values.clear || d < 1e-3) return;
    final nx = x + dx / d * 0.12, nz = z + dz / d * 0.12;
    if (!friend.friends.shows.standsAt(nx, y, nz)) return;
    x = nx;
    z = nz;
  }

  // alloc-cold: once per show
  /// Throws all around the landing. A bomb does not go off by it.
  void _strikes() {
    final k = values, f = fight;
    f.impact.says(k.land, 1);
    f.blasts.crumble(k.dirt, x, y, z, kind: 'earth');
    // The scripts take the dead out of the list.
    for (final o in [...f.foes]) {
      if (!o.alive) continue;
      final dx = o.x - x, dz = o.z - z, d = rootOf(dx * dx + dz * dz);
      if (d > k.takes) continue;
      final way = d < 0.1 ? 0.1 : d, near = 1 - 0.4 * d / k.takes;
      if (o.armour?.isWhole ?? false) f.tells.breaks(o);
      if (o.fuse != null) {
        o.push.start(dx / way, dz / way, k.throws * near * 0.6, 0.4, 0.2);
        continue;
      }
      _throws(o, dx / way, dz / way, near);
    }
  }

  // alloc-cold: some times per show
  void _throws(Foe o, double dx, double dz, double near) {
    final k = values;
    o
      ..blast(dx, dz, k.throws * near, k.hop * near)
      ..held = k.holds;
    if (friend.friends.takes(o, k.harm)) fight.tells.blasted(o, k.harm);
  }

  /// Gives the weapon the grip of the clip, or its own back without [on].
  void _holds({required bool on}) {
    final all = friend.weapons;
    if (all.isEmpty || !values.turnsGrip) return;
    final t = all.first, k = on ? values.grip : _grip;
    if (on && !_held) {
      _grip
        ..clear()
        ..addAll(_local(t)); // alloc: once per show
    }
    if (!on && !_held) return;
    _held = on;
    if (k.length != 7) return;
    t.placeLocal(k[0], k[1], k[2], k[3], k[4], k[5], k[6]);
  }

  // alloc-cold: once per show
  static Float64List _local(Agent a) {
    final out = Float64List(7);
    (a..read()).localInto(out);
    return out;
  }

  // alloc-cold: once per show and fight
  @override
  void end() {
    _holds(on: false);
    friend.lift = 0;
    _landed = false;
    _to(VaultPhase.off);
  }

  @override
  void snapWrite(SnapWriter w) {
    super.snapWrite(w);
    w
      ..uint(phase.index)
      ..doubles([time, x, y, z, _fromX, _fromZ, _ready])
      ..boolean(_landed)
      ..boolean(_held)
      ..doubles(_grip);
  }

  @override
  void snapRead(SnapReader r) {
    super.snapRead(r);
    phase = VaultPhase.values[r.uint()];
    final d = r.doubles();
    time = d[0];
    x = d[1];
    y = d[2];
    z = d[3];
    _fromX = d[4];
    _fromZ = d[5];
    _ready = d[6];
    _landed = r.boolean();
    _held = r.boolean();
    _grip
      ..clear()
      ..addAll(r.doubles());
  }
}
