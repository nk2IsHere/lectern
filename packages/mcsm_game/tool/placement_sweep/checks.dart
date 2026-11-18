// The placement sweep's per-frame checks over the drawn view, and their
// findings grouped by class, agent and chore.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show SceneAgent;
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;

/// The thresholds a finding needs.
class SweepLimits {
  const SweepLimits({
    this.origin = 0.05,
    this.nearOrigin = 2.5,
    this.farEntry = 10,
    this.localOrigin = 0.5,
    this.speed = 12,
    this.minJump = 0.3,
    this.turnRate = 1080,
    this.minTurn = 60,
    this.cutMove = 1,
    this.cutTurn = 20,
  });

  /// Metres from the world origin (or the parent's origin) that count as
  /// at it.
  final double origin;

  /// A character within [nearOrigin] metres of the origin while its entry
  /// stands more than [farEntry] away.
  final double nearOrigin, farEntry;

  /// How far from its parent's origin an agent's scene entry must stand for
  /// a local position at the origin to count.
  final double localOrigin;

  /// Metres a second no walk or chore carries an agent faster than, and
  /// the least move per drawn frame that counts as a jump.
  final double speed, minJump;

  /// Degrees a second and the least turn per drawn frame that count as a
  /// turn snap.
  final double turnRate, minTurn;

  /// A camera that moves or turns more than this between two drawn frames
  /// cut there.
  final double cutMove, cutTurn;
}

/// One finding: what, who, under which chore, when and how much.
class Finding {
  Finding(
    this.kind,
    this.agent,
    this.chore,
    this.t,
    this.frame,
    this.value,
    this.detail,
  );
  final String kind, agent, chore;
  final double t;
  final int frame;
  final double value;
  final String detail;
}

/// A group of findings of one kind under one chore: one cause, one line,
/// with every agent it moved.
class FindingGroup {
  FindingGroup(Finding f) : first = f, last = f, worst = f {
    agents[f.agent] = 1;
  }
  Finding first, last, worst;
  int count = 1;

  /// Frames per agent, in the order they were met.
  final agents = <String, int>{};

  /// Separate stretches (frames more than a second apart).
  int stretches = 1;

  void add(Finding f) {
    if (f.t - last.t > 1) stretches++;
    count++;
    agents[f.agent] = (agents[f.agent] ?? 0) + 1;
    last = f;
    if (f.value > worst.value) worst = f;
  }
}

class _Seen {
  _Seen(
    this.x,
    this.y,
    this.z,
    this.qx,
    this.qy,
    this.qz,
    this.qw,
    this.parent,
    this.t,
    this.inView,
  );
  final double x, y, z, qx, qy, qz, qw, t;
  final String? parent;

  /// Whether the camera saw it.
  final bool inView;
}

/// The checks, run after each drawn frame of a replay.
class PlacementSweep {
  PlacementSweep(this.g, {this.limits = const SweepLimits()})
    : _source = RuntimeFrameSource(
        g.runtime,
        cameraView: () => switch (g.scenes.bottomScene?.camera) {
          final cam? => CameraView(
            cam.name,
            cameraFov(g, cam),
            near: cameraClipPlanes(g, cam).near,
            far: cameraClipPlanes(g, cam).far,
          ),
          null => g.runtime.camera.current,
        },
      );

  final GameSession g;
  final SweepLimits limits;
  final RuntimeFrameSource _source;

  /// Each finding as it is made (null: none kept), the count, and the
  /// groups by kind and chore.
  void Function(Finding f)? onFinding;
  int count = 0;
  final groups = <String, FindingGroup>{};

  /// The last drawn frame's view: scene, camera, its place, and each agent
  /// drawn then.
  String? _scene, _camera;
  List<double>? _camPos, _camRot;
  var _seen = <String, _Seen>{};
  double _lastT = double.nan;

  /// Drawn frames looked at and camera cuts met.
  int frames = 0, cuts = 0;

  void _add(Finding f) {
    count++;
    onFinding?.call(f);
    final key = '${f.kind}|${f.chore}';
    final grp = groups[key];
    if (grp == null) {
      groups[key] = FindingGroup(f);
    } else {
      grp.add(f);
    }
  }

  /// The chore that places [agent] now: the highest-priority playing chore
  /// naming it with a contribution, face and look-at chores left out; its
  /// parent's when it has none.
  String choreOf(String agent, Map<String, (String, int)> top) {
    final a = g.scenes.findAgent(agent);
    return top[agent.toLowerCase()]?.$1 ??
        switch (a?.parent) {
          final p? => '(${p.name}) ${top[p.name.toLowerCase()]?.$1 ?? '-'}',
          null => '-',
        };
  }

  Map<String, (String, int)> topChores() {
    final top = <String, (String, int)>{};
    for (final c in g.runtime.engine.playing) {
      final name = c.data.name;
      if (c.controller.contribution <= 0) continue;
      final low = name.toLowerCase();
      if (low.contains('_face_') || low.contains('lookat')) continue;
      final pr = c.controller.priority;
      for (final ca in c.agents) {
        final k = ca.sceneAgent.toLowerCase();
        final have = top[k];
        if (have == null || pr > have.$2) top[k] = (name, pr);
      }
    }
    return top;
  }

  /// Where the renderer places [agent] in the shown scene now (null: not
  /// among the scene's agents).
  List<double>? drawnPlace(String agent) {
    _source.scene = g.scenes.bottomScene?.name;
    for (final a in _source.agents) {
      if (a.name.toLowerCase() == agent.toLowerCase()) return a.position;
    }
    return null;
  }

  /// Whether [a] hangs on a bone of its parent (not on its root).
  bool _onBone(GameAgent a) {
    final p = a.parent;
    return p != null &&
        a.parentNode != 0 &&
        p.nodeFrameInto(a.parentNode, _scratch, 0);
  }

  final _scratch = Float64List(7);

  /// Whether the shown camera stands more than [SweepLimits.farEntry] from
  /// the origin this frame.
  bool _camFar = false;

  /// Checks the frame that just ended; call after every tick.
  void afterFrame() {
    final drawn = g.drawnAgents;
    if (drawn == null || !g.render.drawn) return;
    final scene = g.scenes.bottomScene?.name;
    _source.scene = scene;
    final cam = _source.camera;
    final t = g.runtime.time;
    final dt = _lastT.isNaN ? 0.0 : t - _lastT;
    _lastT = t;
    frames++;
    // A cut: another scene or camera, or the camera jumping.
    var cut = scene != _scene || cam?.agent != _camera || cam == null;
    if (!cut && _camPos != null) {
      final move = _dist(cam.position, _camPos!);
      final turn = _angle(cam.rotation, _camRot!);
      cut = move > limits.cutMove || turn > limits.cutTurn;
    }
    if (cut) cuts++;
    _scene = scene;
    _camera = cam?.agent;
    _camPos = cam == null ? null : [...cam.position];
    _camRot = cam == null ? null : [...cam.rotation];
    _camFar =
        cam != null && _dist(cam.position, const [0, 0, 0]) > limits.farEntry;
    final top = topChores();
    final now = <String, _Seen>{};
    final agents = _source.agents;
    for (var i = 0; i < agents.length; i++) {
      final sa = agents[i];
      final low = sa.name.toLowerCase();
      // Shown agents are followed in and out of view, so one that jumps
      // into the view (or out of it) counts.
      if (!sa.visible || sa.meshes.isEmpty) continue;
      final inView = drawn.inView.contains(low);
      final ga = g.scenes.findAgentIn(sa.name, scene);
      if (ga == null) continue;
      final p = sa.position, q = sa.rotation;
      final s = now[low] = _Seen(
        p[0],
        p[1],
        p[2],
        q[0],
        q[1],
        q[2],
        q[3],
        ga.parent?.name,
        t,
        inView,
      );
      if (inView) {
        _origin(sa, ga, top, t);
        _attachment(sa, ga, top, t);
      }
      final was = _seen[low];
      if (was == null || cut || !(inView || was.inView)) continue;
      // A prop held on a bone follows the hand's authored motion; only its
      // change of parent counts.
      if (_onBone(ga) && was.parent == s.parent) continue;
      _jump(sa.name, was, s, dt, top, t, cam?.agent);
    }
    _seen = now;
  }

  void _origin(
    SceneAgent sa,
    GameAgent ga,
    Map<String, (String, int)> top,
    double t,
  ) {
    final p = sa.position;
    final r = math.sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);
    final json = ga.data.json;
    final init = json['translation'];
    final initR = init is List && init.length == 3
        ? math.sqrt(
            [
              for (final v in init) (v as num) * v,
            ].fold<num>(0, (a, b) => a + b).toDouble(),
          )
        : 0.0;
    final parent = ga.parent;
    if (parent == null) {
      if (r < limits.origin && initR >= limits.origin) {
        _add(
          Finding(
            'origin',
            sa.name,
            choreOf(sa.name, top),
            t,
            g.frame,
            initR,
            'world (${_f(p)}), entry ${initR.toStringAsFixed(2)} m out',
          ),
        );
      } else if (sa.bones != null &&
          r < limits.nearOrigin &&
          initR > limits.farEntry &&
          _camFar) {
        // A character a metre or two from the origin, its entry far away,
        // in a shot away from the origin (a scene laid out around the
        // origin stands its characters there): an in-place clip deciding
        // its Mover with nothing under it.
        _add(
          Finding(
            'near-origin',
            sa.name,
            choreOf(sa.name, top),
            t,
            g.frame,
            initR,
            'world (${_f(p)}), entry ${initR.toStringAsFixed(2)} m out',
          ),
        );
      }
      return;
    }
    // At its parent's origin (a group or another agent's root, not a
    // bone) while its entry stands away from it.
    if (_onBone(ga)) return;
    final l = ga.localTransform;
    final lr = math.sqrt(l[0] * l[0] + l[1] * l[1] + l[2] * l[2]);
    if (lr < limits.origin && initR > limits.localOrigin) {
      _add(
        Finding(
          'parent-origin',
          sa.name,
          choreOf(sa.name, top),
          t,
          g.frame,
          initR,
          'at ${parent.name}\'s origin, entry '
              '${initR.toStringAsFixed(2)} m out',
        ),
      );
    }
  }

  void _attachment(
    SceneAgent sa,
    GameAgent ga,
    Map<String, (String, int)> top,
    double t,
  ) {
    final li = g.runtime.world.parentOf(ga.name);
    final want = li != null && li.attached ? li.agent.toLowerCase() : null;
    final have = ga.parent?.name.toLowerCase();
    if (want != have) {
      _add(
        Finding(
          'attach-mismatch',
          sa.name,
          choreOf(sa.name, top),
          t,
          g.frame,
          1,
          'Location Info says ${want ?? 'none'}, node under '
              '${have ?? 'none'}',
        ),
      );
    }
    final parent = ga.parent;
    if (parent == null) return;
    // Drawn on a hidden parent: its frame may be stale or lost.
    if (parent.hidden) {
      _add(
        Finding(
          'shown-on-hidden',
          sa.name,
          choreOf(sa.name, top),
          t,
          g.frame,
          0,
          'parent ${parent.name} hidden',
        ),
      );
    }
    // Held (on a bone) far from the parent holding it: the parent's frame
    // was lost. A group's children stand anywhere.
    if (!_onBone(ga)) return;
    final pw = parent.world.$1;
    final p = sa.position;
    final d = _dist(p, [pw.x, pw.y, pw.z]);
    if (d > 5) {
      _add(
        Finding(
          'off-parent',
          sa.name,
          choreOf(sa.name, top),
          t,
          g.frame,
          d,
          '${d.toStringAsFixed(2)} m from ${parent.name} (${_f(p)})',
        ),
      );
    }
  }

  void _jump(
    String name,
    _Seen was,
    _Seen s,
    double dt,
    Map<String, (String, int)> top,
    double t,
    String? cam,
  ) {
    final d = _dist([s.x, s.y, s.z], [was.x, was.y, was.z]);
    final reattached = s.parent != was.parent;
    if (d > math.max(limits.minJump, limits.speed * dt)) {
      _add(
        Finding(
          reattached ? 'jump-reattach' : 'jump',
          name,
          choreOf(name, top),
          t,
          g.frame,
          d,
          '${d.toStringAsFixed(2)} m in ${(dt * 1000).toStringAsFixed(0)} ms '
          '(${_f([was.x, was.y, was.z])} -> ${_f([s.x, s.y, s.z])}) cam $cam'
          '${reattached ? ' parent ${was.parent} -> ${s.parent}' : ''}',
        ),
      );
    }
    final turn = _angle(
      [s.qx, s.qy, s.qz, s.qw],
      [was.qx, was.qy, was.qz, was.qw],
    );
    if (turn > math.max(limits.minTurn, limits.turnRate * dt)) {
      _add(
        Finding(
          'turn',
          name,
          choreOf(name, top),
          t,
          g.frame,
          turn,
          '${turn.toStringAsFixed(0)} deg in ${(dt * 1000).toStringAsFixed(0)} '
              'ms cam $cam',
        ),
      );
    }
  }
}

double _dist(List<double> a, List<double> b) {
  final x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
  return math.sqrt(x * x + y * y + z * z);
}

/// The angle between two rotations, in degrees.
double _angle(List<double> a, List<double> b) {
  final na = math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2] + a[3] * a[3]);
  final nb = math.sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2] + b[3] * b[3]);
  if (na < 1e-9 || nb < 1e-9) return 0;
  final dot =
      ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (na * nb))
          .abs()
          .clamp(0.0, 1.0);
  return 2 * math.acos(dot) * 180 / math.pi;
}

String _f(List<double> p) =>
    [for (final v in p.take(3)) v.toStringAsFixed(2)].join(', ');
