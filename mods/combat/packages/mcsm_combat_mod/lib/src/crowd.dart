// The characters of the scene that do not fight. The fighters go around them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/game.dart' show Agent;
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'gait.dart' show rootOf;

/// The room of the friends of the player and of others who only stand there.
final class Crowd {
  final _agents = <Agent>[];

  /// The x and z of those that count in this frame, and their number.
  var _places = Float64List(0);
  int _count = 0;
  final _at = Float64List(7);

  /// The x, the z and the radius of the things of the fight around which all go,
  /// for each of [_things] one or none with a radius of 0, and the radius that a
  /// new one has by now. It grows, so that nobody jumps out of it.
  static const _things = 2;
  final _kept = Float64List(4 * _things);

  /// Keeps all out of the circle of [radius] around [px], [pz] for the thing [i],
  /// or gives the place back with a radius of 0.
  void keeps(int i, double px, double pz, double radius) {
    final k = _kept, at = 4 * i;
    if (radius == 0) k[at + 3] = 0;
    k
      ..[at] = px
      ..[at + 1] = pz
      ..[at + 2] = radius;
  }

  /// The place that [clear] gives.
  double x = 0, z = 0;

  // alloc-cold: once per fight
  /// Takes the characters of the scene of [player] in.
  void begin(Agent player) {
    _agents.clear();
    for (final a in player.scene.handles) {
      if (a.data.kind != 'character' || a.data.skeleton == null) continue;
      if (!identical(a, player)) _agents.add(a);
    }
    _places = Float64List(2 * _agents.length);
  }

  /// Reads the places near the height [y]. [fighters] are left out.
  void look(double y, bool Function(Agent) fighters) {
    _count = 0;
    for (var i = 0; i < _things; i++) {
      final at = 4 * i;
      _kept[at + 3] = math.min(_kept[at + 2], _kept[at + 3] + 0.03);
    }
    for (var i = 0; i < _agents.length; i++) {
      final a = _agents[i];
      if (!a.alive || a.hidden || fighters(a)) continue;
      a.liveInto(_at, 0);
      if ((_at[1] - y).abs() > 2) continue;
      _places[2 * _count] = _at[0];
      _places[2 * _count + 1] = _at[2];
      _count++;
    }
  }

  /// Moves the place [px], [pz] out of the room of [room] metres around
  /// everybody, into [x] and [z]. True when it had to.
  bool clear(double px, double pz, double room) {
    x = px;
    z = pz;
    var moved = false;
    for (var i = 0; i < _count; i++) {
      final dx = x - _places[2 * i], dz = z - _places[2 * i + 1];
      final d = rootOf(dx * dx + dz * dz);
      if (d >= room || d < 1e-3) continue;
      x = _places[2 * i] + dx / d * room;
      z = _places[2 * i + 1] + dz / d * room;
      moved = true;
    }
    // One in the air goes over them.
    for (var i = 0; i < _things && room > 0; i++) {
      final at = 4 * i, r = _kept[at + 3];
      if (r <= 0) continue;
      final dx = x - _kept[at], dz = z - _kept[at + 1];
      final d = rootOf(dx * dx + dz * dz), out = r + 0.3 * room;
      if (d >= out || d < 1e-3) continue;
      x = _kept[at] + dx / d * out;
      z = _kept[at + 1] + dz / d * out;
      moved = true;
    }
    return moved;
  }

  /// How far the place [px], [pz] is within the room of the things.
  double inThings(double px, double pz) {
    var out = 0.0;
    for (var i = 0; i < _things; i++) {
      final at = 4 * i, dx = px - _kept[at], dz = pz - _kept[at + 1];
      final r = _kept[at + 2];
      if (r <= 0) continue;
      final deep = r + 0.4 - rootOf(dx * dx + dz * dz);
      if (deep > 0) out += deep;
    }
    return out;
  }

  void snapWrite(SnapWriter w) => w
    ..list(_agents, w.ref)
    ..doubles(_kept);

  void snapRead(SnapReader r) {
    r.listInto(_agents, r.ref<Agent>);
    _kept.setAll(0, r.doubles());
    _places = Float64List(2 * _agents.length);
    _count = 0;
  }
}
