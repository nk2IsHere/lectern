// The PathMover and PathTo: PathTo builds a path on the agent's walk boxes
// and plays a looping path controller; Update (a Periodic, frame step 19)
// advances along it at the walk clip's speed and places and faces the agent;
// arrival kills the controller, releasing its waiters (see
// formats/telltale/engine-api/walking.md, "Pathing"). A listed PathMover
// ([EngineRules.listedPathMovers]) writes that place into its own transform value, which reaches the agent's node
// at Mover::UpdateAll (formats/s2/bindings.md, "Pathing and movers").
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'walk_boxes.dart';

/// The path controller's priority after `WalkAnimatorUsePrioritiesVer2`.
const pathPriority = -549;

class PathMover {
  PathMover(this.s, this.agent);
  final GameSession s;
  final GameAgent agent;

  WalkPath? path;
  Controller? controller;
  double dist = 0, max = 1000;

  /// PathMover+0x70 (`PathAgentSetSpeedScale`; 0 is ignored by the setter).
  double scale = 1;

  /// PathMover+0x74, the speed of the last update.
  double speed = 5;

  bool get isPathing => controller?.playing ?? false;

  /// A listed PathMover's place and facing the path last gave, not yet on
  /// the node.
  (Vec, Quat)? pending;

  void snapWrite(SnapWriter w) {
    w
      ..ref(path)
      ..ref(controller)
      ..f64(dist)
      ..f64(max)
      ..f64(scale)
      ..f64(speed)
      ..ref(pending?.$1)
      ..ref(pending?.$2);
  }

  void snapRead(SnapReader r) {
    path = r.ref<WalkPath?>();
    controller = r.ref<Controller?>();
    dist = r.f64();
    max = r.f64();
    scale = r.f64();
    speed = r.f64();
    final (p, q) = (r.ref<Vec?>(), r.ref<Quat?>());
    pending = p == null || q == null ? null : (p, q);
  }

  /// A listed PathMover's Mover::UpdateAll step: the pending place onto the
  /// agent's node, after the chores' placement, and not while
  /// `AgentEnableMover(agent, false)` holds the node (formats/s2/bindings.md
  /// "Pathing and movers").
  void place() {
    final p = pending;
    if (p == null) return;
    pending = null;
    if (s.disabledMovers.contains(agent.nameLower)) return;
    if (agent.alive) setWorld(agent, p.$1, p.$2);
  }

  double _num(String key, double fallback) {
    final v = s.propsOf(agent).get(symbolOfLua(key))?.value;
    return v is num ? v.toDouble() : fallback;
  }

  /// SetPath(null): Stop + Kill (waiters resume now), "Distance Traveled"
  /// accumulates.
  void stop() {
    final c = controller;
    controller = null;
    if (path != null) {
      final set = s.propsOf(agent);
      final k = symbolOfLua('Distance Traveled');
      if (set.get(k)?.value case final num d) set.set(k, f32(d + dist));
    }
    path = null;
    c?.kill();
  }

  /// PathTo: the controller, or null.
  Controller? pathTo(Vec target) {
    final rules = s.runtime.engine.rules;
    // A listed PathMover places and faces on the new path at once and, when
    // the agent was already on a path, runs a whole update on it too
    // (formats/s2/bindings.md, "Pathing and movers").
    final wasPathing = controller != null;
    stop();
    max = _num('Max Path Length', 1000);
    if (s.propsOf(agent).get(symbolOfLua('Enable Pathing'))?.value == false) {
      return null;
    }
    final wb = s.walkBoxesOf(agent);
    if (wb == null) return null;
    // [EngineRules.pathWalkRadius]: corners keep the agent's "Walk Radius"
    // from the walk boxes' vertices along each portal.
    final r = rules.pathWalkRadius ? _num('Walk Radius', 0) : 0.0;
    final p = wb.path(agent.world.$1, target, r: r);
    if (p == null || p.length <= 0) return null;
    final c = Controller(length: 1, priority: pathPriority, looping: true)
      ..play();
    s.animations.add(c);
    controller = c;
    path = p;
    dist = 0;
    _placeAndFace(s.dt);
    if (rules.listedPathMovers && wasPathing) update(s.dt);
    return c;
  }

  /// Update (frame step 19).
  void update(double dt) {
    final p = path;
    if (p == null || !agent.alive) return;
    final step = dt * agent.scene.timeScale;
    if (dist >= p.length || dist >= max) {
      stop();
      return;
    }
    final fwd = s.walkForwardSpeed(agent);
    speed = fwd == null ? 1.0 : fwd * (controller?.timeScale ?? 1);
    dist = (dist + speed * step * scale).clamp(0.0, max);
    _placeAndFace(dt);
  }

  /// At the path's point, facing its direction by a slerp of
  /// `min(dt · Turn Dampen, 1)`; written absolutely.
  void _placeAndFace(double dt) {
    final p = path!;
    final at = p.sample(dist);
    final ahead = p.sample(dist + 0.01);
    var dir = Vec(ahead.x - at.x, 0, ahead.z - at.z);
    var rot = agent.world.$2;
    // Normalised first; the 0.01 guard only rejects a zero direction (the
    // path's end).
    final l = dir.length;
    if (l > 1e-6) dir = dir.scale(1 / l);
    if (dir.length > 0.01) {
      final target = yawQuat(libm.atan2(dir.x, dir.z));
      final damp = _num('Turn Dampen', 12.5);
      rot = slerp(rot, target, math.min(dt * damp, 1));
    }
    if (s.runtime.engine.rules.listedPathMovers) {
      pending = (at, rot);
    } else {
      setWorld(agent, at, rot);
    }
  }
}

/// A rotation of [yaw] radians about +Y.
Quat yawQuat(double yaw) =>
    Quat(0, f32(libm.sin(yaw / 2)), 0, f32(libm.cos(yaw / 2)));

/// Shortest-arc slerp.
Quat slerp(Quat a, Quat b, double t) {
  var c = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
  final sign = c < 0 ? -1.0 : 1.0;
  c = c.abs();
  double s0, s1;
  if (1 - c > 1e-6) {
    final o = libm.acos(c.clamp(-1.0, 1.0));
    s0 = libm.sin((1 - t) * o) / libm.sin(o);
    s1 = libm.sin(t * o) / libm.sin(o);
  } else {
    s0 = 1 - t;
    s1 = t;
  }
  s1 *= sign;
  return Quat(
    f32(s0 * a.x + s1 * b.x),
    f32(s0 * a.y + s1 * b.y),
    f32(s0 * a.z + s1 * b.z),
    f32(s0 * a.w + s1 * b.w),
  );
}

/// Writes [a]'s world transform (converted under its parent).
void setWorld(GameAgent a, Vec p, Quat q) {
  final parent = a.parent;
  if (parent == null || !parent.alive) {
    a.localPos = p;
    a.localQuat = q;
    return;
  }
  final (pp, pq) = parent.world;
  a.localPos = pq.conj.rotate(p - pp);
  a.localQuat = pq.conj * q;
}
