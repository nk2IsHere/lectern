// The blend graphs' root motion for the Mover: each walk clip's
// absoluteNode track read as a derivative at the clip's time (its controller
// carries the blend graph's flag, so the mixer takes the value's slope, not
// its place), mixed as the pose is. See formats/s2/walk-animator.md "Root
// motion".
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show f32;

import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'blend_graph_manager.dart';
import 'path_mover.dart' show slerp;

final _absoluteNode = symbolOf('absoluteNode');

/// A chore resource at chore time [t]: its clip time (its Time curve, a
/// fraction of its length) and its contribution curve's weight.
(double, double) choreResourceAt(ResourceData r, double t) {
  final time = r.controls['Time']?.floats;
  final contribution = r.controls['contribution']?.floats;
  final at = time == null ? 0.0 : f32(time.evalFloat(t) * r.resLength);
  final w = contribution == null ? 0.0 : contribution.evalFloat(t);
  return (at, w);
}

/// The slope of a clip's absoluteNode track at [t] (metres a clip second in
/// the left key's frame) and its orientation there (identity exactly on a
/// key); zero before the first key, past the last and on a stepped key.
(Vec, Quat) _derivative(Control c, double t) {
  const zero = (Vec.zero, Quat.identity);
  final keys = c.values;
  final n = keys.length;
  if (n < 2 || t < keys.timeAt(0) || t > keys.timeAt(n - 1)) return zero;
  var l = 0;
  while (l + 2 < n && keys.timeAt(l + 1) <= t) {
    l++;
  }
  if (keys.tangentAt(l) == 1) return zero;
  final a = keys.valueAt(l), b = keys.valueAt(l + 1);
  if (a is! Trs || b is! Trs) return zero;
  final span = keys.timeAt(l + 1) - keys.timeAt(l);
  if (span <= 0) return zero;
  final recip = f32(1 / span);
  final s = f32((t - keys.timeAt(l)) * recip);
  Quat q(List<double> r) => Quat(r[0], r[1], r[2], r[3]);
  Vec v(List<double> t) => Vec(t[0], t[1], t[2]);
  final ql = q(a.rotation);
  final vel = ql.conj.rotate(v(b.translation) - v(a.translation)).scale(recip);
  final rot = s.abs() <= 1e-6 ? Quat.identity : slerp(ql, q(b.rotation), s);
  return (vel, rot);
}

/// Σw·v / Σw and the hemisphere-flipped, normalised Σw·q.
(Vec, Quat)? _mix(List<(double, Vec, Quat)> parts) {
  var sw = 0.0, tx = 0.0, ty = 0.0, tz = 0.0;
  double qx = 0, qy = 0, qz = 0, qw = 0;
  for (final (w, v, q) in parts) {
    final flip = sw > 0 && qx * q.x + qy * q.y + qz * q.z + qw * q.w < 0;
    final ws = flip ? -w : w;
    qx += ws * q.x;
    qy += ws * q.y;
    qz += ws * q.z;
    qw += ws * q.w;
    tx += w * v.x;
    ty += w * v.y;
    tz += w * v.z;
    sw += w;
  }
  if (sw <= 0) return null;
  return (
    Vec(f32(tx / sw), f32(ty / sw), f32(tz / sw)),
    Quat(qx, qy, qz, qw).normalized(),
  );
}

/// The blend graphs' root velocity and orientation for [agent], or null
/// when no graph plays (the velocity mixer has no values).
(Vec, Quat)? rootVelocity(
  GameSession s,
  GameAgent agent,
  BlendGraphManagerInst bgmi,
) {
  final groups = <(int, double, (Vec, Quat))>[];
  for (final g in [bgmi.current, bgmi.next]) {
    if (g == null || g.ctrl.contribution < 1e-5) continue;
    final parts = <(double, Vec, Quat)>[];
    void add(String anm, double w, double t) {
      if (w <= 0) return;
      final clip = s.runtime.engine.clipFor(agent.name, anm);
      if (clip == null) return;
      for (final c in clip.movers) {
        if (c.name != 'absoluteNode' && c.crc != _absoluteNode) continue;
        final (v, q) = _derivative(c, t);
        parts.add((w, v, q));
      }
    }

    for (final (i, e) in g.graph.entries.indexed) {
      final ec = g.entryCtrls[i];
      if (ec.contribution < 1e-5) continue;
      if (e.anm case final a?) add(a, ec.ownContribution, ec.time);
      if (e.chore case final c?) {
        for (final r in s.slice.chore(c)?.resources ?? const <ResourceData>[]) {
          final f = r.file;
          if (f == null || !f.toLowerCase().endsWith('.anm')) continue;
          final (t, w) = choreResourceAt(r, ec.time);
          add(f, f32(ec.ownContribution * w), t);
        }
      }
    }
    if (_mix(parts) case final m?) {
      groups.add((g.ctrl.priority, g.ctrl.ownContribution, m));
    }
  }
  if (groups.isEmpty) return null;
  // The agent's mixer in its normal mode: the lowest group, each higher
  // one lerped in by its weight over the largest.
  groups.sort((a, b) => a.$1.compareTo(b.$1));
  var maxW = 0.0;
  for (final g in groups) {
    if (g.$2 > maxW) maxW = g.$2;
  }
  var (v, q) = groups.first.$3;
  for (final g in groups.skip(1)) {
    final f = maxW <= 0 ? 0.0 : g.$2 / maxW;
    final (gv, gq) = g.$3;
    v = v + (gv - v).scale(f);
    q = slerp(q, gq, f);
  }
  return (v, q);
}
