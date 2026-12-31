// The steps of a body on the ground, by the clips of the game.
import 'dart:math' as math;

import 'package:lectern_mod/game.dart' show Game, ScriptFunction;
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:vector_math/vector_math.dart';

/// The feet by their ankles and heels, the left one first.
const _feet = [
  ('344b04ea5cadacbf', '6eb71fcaaa29b36d'),
  ('0cc2150d8d5f7117', '563e0e2d7bdb6ec5'),
];

/// A mod that has a body to walk.
final class _Walker extends Game {
  void Function(Game game) run = (_) {};

  @override
  String get functionTable => 'Walks';
  @override
  Map<String, ScriptFunction> get functions => {
    'Run': (_) {
      run(this);
      return const [];
    },
  };
}

/// Bodies with the clips of the session [game] of a slice, whose scenes nobody
/// runs.
final class Steps {
  Steps(String slice) : game = GameSession(slice, timeSeed: fixedTimeSeed) {
    _host = GameProgramState(
      game,
      GameProgram(
        'walks',
        version: 1,
        join: directGame(() => _walker = _Walker()),
      ),
    )..bindLua(game.lua);
  }
  final GameSession game;
  late final GameProgramState _host;
  late _Walker _walker;

  void _calls(void Function(Game game) body) {
    _walker.run = body;
    game.lua.sm.doString('Walks.Run()');
  }

  void dispose() {
    _host.dispose();
    game.dispose();
  }

  /// The most that a foot of [agent] slides in metres while it carries the body,
  /// for steps of [v] at the constant [speed] along [way], an angle against the
  /// look.
  double slideOf(String agent, StepValues v, double speed, double way) {
    final e = game.runtime.engine;
    if (game.scenes.findAgent(agent) == null) {
      final all = game.slice.allAgents;
      final scene = all.firstWhere((a) => a.name == agent).scene;
      game.scenes.open(scene!, '');
      for (var i = 0; i < 3; i++) {
        game.tick(1 / 60);
      }
    }
    final sk = game.slice.skeleton(game.slice.agent(agent)!.skeleton!)!;
    // The engine leaves out the pose of a hidden one. The scene plays nothing on
    // it.
    game.setVisible(game.scenes.findAgent(agent)!, true);
    for (final i in [...e.playing]) {
      i.controller.kill();
    }
    e.advance(1e-3);
    final gait = Gait(v), body = BodyLayers(gait);
    List<String>? missing;
    _calls((g) => missing = body.start(g, g.agent(agent)!));
    if (missing!.isNotEmpty) throw StateError('$agent has no $missing');
    // The stand of the game under the steps.
    final stand = Controller(length: 1, priority: -1000, manualTime: true)
      ..play();
    if (v.standClip.isNotEmpty) {
      e.playClip(agent, '${v.standClip}.anm', stand);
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
      _calls((_) => body.apply());
      if (i < 60) continue;
      final states = e.evaluate();
      // Season Two poses only what a frame draws.
      e.mixHeld(states, (_) => true);
      final pose = states[agent]!.pose;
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
    stand.kill();
    _calls((_) => body.stop());
    return most;
  }
}
