import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Agent;
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:vector_math/vector_math.dart';

/// What the enemies of a fight do in each frame.
final class EnemyWatch {
  final _off = <Agent, double>{};

  /// The longest time in seconds for which one within 8 m looked more than 45
  /// degrees past the player.
  double longestOff = 0;

  /// The longest time for which one stood before the player without a turn of
  /// any of those there, and for which one within 5 m stood without a movement.
  double longestIgnored = 0, longestStill = 0;

  /// The most who had a turn at once, and the most of those outside the frame.
  int turns = 0, hidden = 0;
  double _ignored = 0;
  final _still = <Agent, double>{};
  final _hands = <Agent, (double, double)>{};

  void see(Fight f, double dt) {
    final d = f.enemies.director;
    var given = 0, outside = 0, before = 0, served = false;
    for (final o in f.foes) {
      if (!o.alive) continue;
      // The shots of an archer are beside the turns of the crowd.
      if (o.turn && !o.values.alone) given++;
      if (o.turn && !o.values.alone && !d.sees(o)) outside++;
      if (d.isBefore(o)) {
        if (o.turn) served = true;
        if (o.stagger <= 0 && !o.push.on) before++;
      }
      // A body that goes, turns, strikes or pretends something is no still one.
      final (x, z) = _hands[o.agent] ?? (o.x, o.z);
      final went = math.sqrt((o.x - x) * (o.x - x) + (o.z - z) * (o.z - z));
      _hands[o.agent] = (o.x, o.z);
      final still =
          o.away < 5 &&
          went / dt < 0.12 &&
          o.striking < 0 &&
          o.stagger <= 0 &&
          (o.pretence.act == Act.none || o.pretence.act == Act.groan);
      final t = _still[o.agent] = still ? (_still[o.agent] ?? 0) + dt : 0;
      longestStill = math.max(longestStill, t);
    }
    turns = math.max(turns, given);
    hidden = math.max(hidden, outside);
    // Nobody strikes at a player who lies there.
    final waits = before > 0 && !served && !f.thrown.isSafe;
    _ignored = waits ? _ignored + dt : 0;
    longestIgnored = math.max(longestIgnored, _ignored);
    for (final o in f.foes) {
      if (!o.alive) continue;
      // The one whom it fights.
      final v = f.enemies.viewOf(o);
      final to = math.atan2(v.x - o.x, v.z - o.z);
      final off = wrapAngle(to - o.faces).abs() > math.pi / 4;
      // The blow itself keeps its way, so that a step aside is enough.
      final k = o.values;
      final blow = o.striking >= k.follow && o.striking <= k.strikeEnd;
      final t = off && o.away < 8 && !o.push.on && !blow
          ? (_off[o.agent] ?? 0) + dt
          : 0.0;
      _off[o.agent] = t;
      longestOff = math.max(longestOff, t);
    }
  }
}

/// The most layers of clips on one agent of [g].
Map<String, int> layersOf(GameSession g) {
  final all = <String, int>{};
  for (final l in g.runtime.engine.clipLayers) {
    if (l is JointTurn) all[l.agent] = (all[l.agent] ?? 0) + 1;
  }
  return all;
}

/// The feet by their ankles and heels, the left one first.
const _feet = [
  ('344b04ea5cadacbf', '6eb71fcaaa29b36d'),
  ('0cc2150d8d5f7117', '563e0e2d7bdb6ec5'),
];

/// The most that a foot of [agent] slides in metres while it carries the body,
/// for steps of [v] at the constant [speed] along [way], an angle against the
/// look. The clips come from [slice].
double slideOf(
  SliceIndex slice,
  String agent,
  StepValues v,
  double speed,
  double way,
) {
  final e = ChoreEngine(slice);
  final sk = slice.skeleton(slice.agent(agent)!.skeleton!)!;
  final gait = Gait(v), body = BodyLayers(gait);
  final missing = body.start(e, agent, '', []);
  if (missing.isNotEmpty) throw StateError('$agent has no $missing');
  // The stand of the game under the steps.
  if (v.standClip.isNotEmpty) {
    final c = Controller(length: 1, priority: -1000, manualTime: true)..play();
    e.playClip(agent, '${v.standClip}.anm', c);
  }
  gait.stand(0);
  Vector3 at(Map<String, JointValue> pose, String joint) {
    var q = Quaternion.identity(), t = Vector3.zero();
    final chain = <int>[];
    var j = sk.joints.indexWhere((x) => x.name == joint);
    for (; j >= 0; j = sk.joints[j].parent) {
      chain.add(j);
    }
    for (final i in chain.reversed) {
      final w = pose[sk.joints[i].name] ?? sk.joints[i].rest;
      t += JointOps.rotate(q, w.translation);
      q = q * w.rotation;
    }
    return t;
  }

  const dt = 1 / 60;
  final vx = math.sin(way) * speed, vz = math.cos(way) * speed;
  var x = 0.0, z = 0.0, most = 0.0;
  final from = List<List<Vector3>?>.filled(2, null);
  for (var i = 0; i < 180; i++) {
    x += vx * dt;
    z += vz * dt;
    gait.update(dt, vx, vz, 0, 0, wants: speed);
    body.apply();
    if (i < 60) continue;
    final pose = e.evaluate()[agent]!.pose;
    final sn = math.sin(body.yaw), cs = math.cos(body.yaw);
    Vector3 world(String joint) {
      final p = at(pose, joint);
      return Vector3(x + p.x * cs + p.z * sn, 0, z - p.x * sn + p.z * cs);
    }

    for (var k = 0; k < 2; k++) {
      // The foot is under the body at each whole number of its phase.
      final p = gait.phase - k * 0.5;
      if ((p - p.roundToDouble()).abs() > 0.12) {
        from[k] = null;
        continue;
      }
      final now = [world(_feet[k].$1), world(_feet[k].$2)];
      final was = from[k] ??= now;
      // A foot rolls, and one end of it stands.
      final slid = math.min(
        now[0].distanceTo(was[0]),
        now[1].distanceTo(was[1]),
      );
      most = math.max(most, slid);
    }
  }
  return most;
}
