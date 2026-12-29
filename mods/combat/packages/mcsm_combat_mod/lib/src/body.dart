// The player's body in a fight. It puts the steps of the [Gait] on the
// character as clips of the legs and of the trunk, with the turn between them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'gait.dart';

/// The bone groups of the steps and of the trunk with the arms and the head.
const legGroups = {'AG_Root': 1.0, 'AG_BodyLower': 1.0};
const trunkGroups = {'AG_BodyUpper': 1.0};

/// The clips of a [Gait] on an agent. They count above the game's own walk and
/// below its chores.
final class BodyLayers {
  BodyLayers(this.gait) {
    for (final c in gait.values.clips) {
      if (c.arms.isEmpty || _armNames.contains(c.arms)) continue;
      _armNames.add(c.arms);
    }
  }

  final Gait gait;
  final _armNames = <String>[];

  /// The controllers of the clips of the legs in the order of the gait, those
  /// of the arms, and the turns of the trunk and of the neck.
  final _legs = <Controller>[], _arms = <Controller>[];
  JointTurn? _twist, _neck;

  /// The priorities, above the walk animator's clip at -549.
  static const _legsAt = -540, _armsAt = -520, _turnsAt = -500;

  bool get isOn => _twist != null;

  // alloc-cold: once per fight
  /// Puts the clips on [agent] of [scene]. Returns the names of the clips that
  /// the game lacks.
  List<String> start(ChoreEngine engine, String agent, String scene) {
    final missing = <String>[];
    Controller add(String clip, int priority, Map<String, double> groups) {
      final file = '$clip.anm', found = engine.clipFor(agent, file);
      if (found == null) missing.add(clip);
      final c = Controller(
        length: found?.length ?? 1,
        priority: priority,
        manualTime: true,
      );
      c
        ..ownContribution = 0
        ..play();
      engine.addLayer(BodyClip(agent, file, c, groups, scene: scene));
      return c;
    }

    final clips = gait.values.clips;
    for (final (i, c) in clips.indexed) {
      _legs.add(add(c.clip, _legsAt + i, legGroups));
    }
    for (final (i, name) in _armNames.indexed) {
      _arms.add(add(name, _armsAt + i, trunkGroups));
    }
    JointTurn turn(List<String> joints, List<double> shares) {
      final t = JointTurn(
        agent,
        Controller(length: 1, priority: _turnsAt, manualTime: true)..play(),
        joints: joints,
        shares: shares,
        scene: scene,
      );
      engine.addLayer(t);
      return t;
    }

    _twist = turn(
      const ['spine0', 'spine1', 'spine2', 'spine3', 'spine4'],
      const [0.16, 0.2, 0.22, 0.22, 0.2],
    );
    _neck = turn(const ['neck', 'neck2', 'head'], const [0.4, 0.3, 0.3]);
    return missing;
  }

  // alloc-cold: once per fight
  /// Takes the clips off. They fade out over [seconds].
  void stop([double seconds = 0]) {
    for (final c in [
      ..._legs,
      ..._arms,
      ?_twist?.controller,
      ?_neck?.controller,
    ]) {
      seconds > 0 ? c.fadeOut(seconds) : c.kill();
    }
    _legs.clear();
    _arms.clear();
    _twist = _neck = null;
  }

  final _sums = Float64List(16);

  /// Gives the clips the times and weights of the gait.
  void apply() {
    final g = gait, clips = g.values.clips;
    _stack(_legs, g.weights, g.moving);
    _sums.fillRange(0, _sums.length, 0);
    for (var i = 0; i < clips.length; i++) {
      _legs[i].time = g.times[i];
      final a = _armNames.indexOf(clips[i].arms);
      if (a < 0) continue;
      _sums[a] += g.weights[i];
      // The arms go with the legs of their own clip.
      if (clips[i].clip == clips[i].arms) _arms[a].time = g.times[i];
    }
    _stack(_arms, _sums, g.moving);
    _twist!.angle = g.twist;
    _neck!.angle = g.neck;
  }

  /// Gives each controller the weight with which it covers those below it, so
  /// that every clip counts with its share of [weights] times [all] over the
  /// stand.
  static void _stack(List<Controller> to, Float64List weights, double all) {
    var left = 1.0;
    for (var i = to.length - 1; i >= 0; i--) {
      final w = weights[i] * all;
      final share = left > 1e-6 ? math.min(1.0, w / left) : 0.0;
      to[i].ownContribution = share;
      left -= w;
    }
  }

  void snapWrite(SnapWriter w) => w
    ..list(_legs, w.ref)
    ..list(_arms, w.ref)
    ..ref(_twist)
    ..ref(_neck);

  void snapRead(SnapReader r) {
    r.listInto(_legs, r.ref<Controller>);
    r.listInto(_arms, r.ref<Controller>);
    _twist = r.ref<JointTurn?>();
    _neck = r.ref<JointTurn?>();
  }
}
