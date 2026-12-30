// The characters of the scene that do not fight. The fighters go around them.
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart' show rootOf;

/// The room of the friends of the player and of others who only stand there.
final class Crowd {
  final _agents = <GameAgent>[];

  /// The x and z of those that count in this frame, and their number.
  var _places = Float64List(0);
  int _count = 0;
  final _at = Float64List(7);

  /// The place that [clear] gives.
  double x = 0, z = 0;

  // alloc-cold: once per fight
  /// Takes the characters of the scene of [player] in.
  void begin(GameAgent player) {
    _agents.clear();
    for (final a in player.scene.agents) {
      if (a.data.kind != 'character' || a.data.skeleton == null) continue;
      if (!identical(a, player)) _agents.add(a);
    }
    _places = Float64List(2 * _agents.length);
  }

  /// Reads the places near the height [y]. [fighters] are left out.
  void look(double y, bool Function(GameAgent) fighters) {
    _count = 0;
    for (var i = 0; i < _agents.length; i++) {
      final a = _agents[i];
      if (!a.alive || a.hidden || fighters(a)) continue;
      a.worldInto(_at, 0);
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
    return moved;
  }

  void snapWrite(SnapWriter w) => w.list(_agents, w.ref);

  void snapRead(SnapReader r) {
    r.listInto(_agents, r.ref<GameAgent>);
    _places = Float64List(2 * _agents.length);
    _count = 0;
  }
}
