// The NavCam: made at agent setup for cameras whose props inherit
// module_nav_cam and module_camera. NavCam::UpdateAll (frame step 18) moves
// each active one along its "NavCam - Animation": Time mode plays it at
// "Animation Time", Track mode solves the time that best centres the target;
// the pose is damped toward the animation's transform at that time (see
// formats/telltale/engine-api/walking.md, "NavCams").
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../api/rest.dart' show cameraFov, worldToScreen;
import '../api/transforms.dart' show nodeOffset;
import '../lua/objects.dart' show enumNames, symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'path_mover.dart' show slerp;

/// `NavCam::EnumMode`, 1-based.
final navCamModes = enumNames['NavCam::EnumMode']!;

const _track = 4, _time = 5;

class NavCam {
  NavCam(this.s, this.agent) : pos = agent.localPos, quat = agent.localQuat {
    // The key callbacks SetAgent binds; the setters also run once now.
    for (final k in ['NavCam - Target Agent', 'NavCam - Target Agent Node']) {
      s.onKey(agent, symbolOfLua(k), snapKey(this, 0));
    }
    s.onKey(agent, symbolOfLua('NavCam - Reset on Activate'), snapKey(this, 1));
    s.onKey(agent, symbolOfLua('NavCam - Animation'), snapKey(this, 2));
    reset = _bool('NavCam - Reset on Activate', true);
    _anim();
  }

  /// A nav cam a snapshot's restore makes (its state follows).
  NavCam.snapNew(this.s, this.agent) : pos = Vec.zero, quat = Quat.identity;

  /// The key callbacks the nav cam binds (a snapshot's closure recipe):
  /// 0 the target keys, 1 "Reset on Activate", 2 "Animation".
  static EngineKeyCallback snapKey(NavCam n, int kind) => snapFn(
    switch (kind) {
      0 => (PropSet _, int _) => n.resolved = false,
      1 => (PropSet _, int _) => n.reset = n._bool(
        'NavCam - Reset on Activate',
        true,
      ),
      _ => (PropSet _, int _) {
        n._anim();
        n.unsettled = true;
      },
    },
    'game.navCamKey',
    [n, kind],
  );

  void snapWrite(SnapWriter w) {
    w
      ..boolean(reset)
      ..boolean(unsettled)
      ..boolean(resolved)
      ..ref(target)
      ..strOrNull(animFile)
      ..ref(controller)
      ..ref(pos)
      ..ref(quat);
  }

  void snapRead(SnapReader r) {
    reset = r.boolean();
    unsettled = r.boolean();
    resolved = r.boolean();
    target = r.ref<GameAgent?>();
    final file = r.strOrNull();
    final c = r.ref<Controller?>();
    pos = r.ref<Vec>();
    quat = r.ref<Quat>();
    // The transform track is the animation's: found again from the file
    // (the controller is the one the snapshot holds).
    _load(file);
    controller = c;
  }

  final GameSession s;
  final GameAgent agent;

  /// +0xe2: snap on the next update (activation, a new target,
  /// `CameraSettle`).
  bool reset = true;

  /// +0xe3: not yet settled (also set by a new animation).
  bool unsettled = false;

  /// +0x74: the target agent was looked up.
  bool resolved = false;
  GameAgent? target;

  /// The animation (+0xf4), its Transform value (+0x104) and controller
  /// (+0xc4).
  String? animFile;
  Control? transform;
  Controller? controller;

  /// The internal Transform value (+0xc8): the pose written to the node.
  Vec pos;
  Quat quat;

  Object? _key(String k) => s.propsOf(agent).get(symbolOfLua(k))?.value;
  double _num(String k, double d) => switch (_key(k)) {
    final num v => v.toDouble(),
    _ => d,
  };
  bool _bool(String k, bool d) => switch (_key(k)) {
    final bool v => v,
    _ => d,
  };
  String _str(String k) => switch (_key(k)) {
    final String v => v,
    _ => '',
  };

  bool get alwaysActive => _bool('NavCam - Always Active', false);
  bool get resetOnActivate => _bool('NavCam - Reset on Activate', true);

  int get mode => switch (_key('NavCam - Mode')) {
    {'mVal': final num v} => v.toInt(),
    final num v => v.toInt(),
    final String n => navCamModes.indexOf(n) + 1,
    _ => 0,
  };

  /// "NavCam - Animation": a chore's agent named like this camera, else
  /// "default", else its first agent; that agent's `absoluteNode`.
  void _anim() {
    final file = switch (_key('NavCam - Animation')) {
      {'mhChore': {'file': final String f}} when f.isNotEmpty => f,
      _ => null,
    };
    if (file == animFile) return;
    _load(file);
  }

  /// [file]'s transform track and a fresh controller over it.
  void _load(String? file) {
    animFile = file;
    transform = null;
    controller = null;
    final chore = file == null ? null : s.slice.chore(file);
    if (chore == null || chore.agents.isEmpty) return;
    final me = agent.name.toLowerCase();
    final ag =
        chore.agents.where((a) => a.name.toLowerCase() == me).firstOrNull ??
        chore.agents
            .where((a) => a.name.toLowerCase() == 'default')
            .firstOrNull ??
        chore.agents.first;
    for (final i in ag.resources) {
      final c = chore.resources[i].controls['absoluteNode'];
      if (c != null && c.type == 'Transform') {
        transform = c;
        break;
      }
    }
    controller = Controller(length: chore.length, priority: 0);
  }

  /// The animation's local pose at [t] through the controller's SetTime.
  /// A track without keys poses the camera at its parent's frame: the
  /// dog-bone station's pan chores key no transform, and the exe shows that
  /// station from its parent's place, where the pan rig's horizontal camera
  /// was attached keeping its world position at the origin. [ORACLE2 ep201
  /// BeaconTown free walk, adv_beaconTown_stampyStacyIntro_wolfPuppy +23
  /// frames] [INF the empty track's value as the identity]
  (Vec, Quat)? _poseAt(double t) {
    final c = controller, tr = transform;
    if (c == null || tr == null) return null;
    c.setTime(t);
    // Into scratch storage (perf: a Trs and its lists per frame).
    final v = _trs;
    if (!tr.transformInto(c.time, v)) {
      return tr.values.isEmpty ? (Vec.zero, Quat.identity) : null;
    }
    return (Vec(v[4], v[5], v[6]), Quat(v[0], v[1], v[2], v[3]));
  }

  static final _trs = Float64List(7);
  static final _cam = FrameAcc();

  /// [_poseAt] into [_trs] (rotation, then translation): false where it
  /// gives null.
  bool _poseInto(double t) {
    final c = controller, tr = transform;
    if (c == null || tr == null) return false;
    c.setTime(t);
    final v = _trs;
    if (tr.transformInto(c.time, v)) return true;
    if (!tr.values.isEmpty) return false;
    v
      ..fillRange(0, 7, 0)
      ..[3] = 1;
    return true;
  }

  (Vec, Quat) get _parentWorld {
    final p = agent.parent;
    return p == null || !p.alive ? (Vec.zero, Quat.identity) : p.world;
  }

  /// The target point: its node (or root) plus its rotation × Target Offset.
  Vec? _targetPoint() {
    final t = target;
    if (t == null || !t.alive) return null;
    final (wp, wq) = t.world;
    final node = _str('NavCam - Target Agent Node');
    final off = node.isEmpty ? null : nodeOffset(s, t, node);
    final base = off == null ? wp : wp + wq.rotate(off);
    final o = switch (_key('NavCam - Target Offset')) {
      [final num x, final num y, final num z] => Vec(
        x.toDouble(),
        y.toDouble(),
        z.toDouble(),
      ),
      _ => Vec.zero,
    };
    return base + wq.rotate(o);
  }

  /// Update.
  void update(double frameDt) {
    if (_bool('NavCam - Locked', false)) return;
    final m = mode;
    if (m == 1) {
      controller?.pause();
      return;
    }
    if (!resolved) {
      final name = _str('NavCam - Target Agent');
      target = name.isEmpty ? null : s.scenes.findAgent(name);
      resolved = true;
      if (resetOnActivate) reset = true;
    }
    final scale = agent.scene.timeScale;
    if (scale <= 0) return;
    if (m != _track && m != _time) return;
    final c = controller;
    if (c == null || transform == null) return;
    final lo = _num('NavCam - Animation Min Time', 0);
    final hi = _num('NavCam - Animation Max Time', 1000);
    final T = _targetPoint();
    double? t;
    if (m == _time) {
      t = clamp(_num('NavCam - Animation Time', 0), lo, hi);
    } else if (T != null && (reset || unsettled || _offCentre(T))) {
      t = _solve(T, lo, hi);
    }
    final (Vec, Quat)? d;
    if (t != null) {
      c.play();
      d = _poseAt(t);
      s.propsOf(agent).set(symbolOfLua('NavCam - Animation Time'), f32(t));
    } else {
      d = _poseAt(c.time);
    }
    if (d == null) return;
    final (dp, dq) = d;
    final dampen = _num('NavCam - Dampen', 5);
    final alpha = math.min(f32(f32(dampen * frameDt) * scale), 1.0);
    if (alpha <= 0 || alpha >= 1 || (reset && resetOnActivate)) {
      pos = dp;
      quat = dq;
    } else {
      pos = pos + (dp - pos).scale(alpha);
      quat = slerp(quat, dq, alpha);
    }
    final dot = (quat.x * dq.x + quat.y * dq.y + quat.z * dq.z + quat.w * dq.w)
        .clamp(-1.0, 1.0);
    final angle = 2 * libm.acos(dot) * 180 / math.pi;
    final settled = (dp - pos).length < 0.1 && (angle < 1.5 || angle > 358.5);
    agent
      ..localPos = pos
      ..localQuat = quat;
    unsettled = !settled;
  }

  /// The target's screen position on this camera lies outside
  /// [trigger, 1 − trigger] on either axis.
  bool _offCentre(Vec target) {
    final sp = worldToScreen(s, agent, target);
    if (sp == null) return true;
    final h = _num('NavCam - Trigger Horizontal Percentage', 0.25);
    final v = _num('NavCam - Trigger Vertical Percentage', 0.25);
    return sp.x < h || sp.x > 1 - h || sp.y < v || sp.y > 1 - v;
  }

  /// The track solver: sample the animation every 0.1 s, keep
  /// the time whose camera has the target nearest its view axis (anywhere,
  /// and inside the frustum), then refine around the inside best with a
  /// tenth of the step while it stays above 1e-4.
  double _solve(Vec target, double lo, double hi) {
    final c = controller!;
    final len = c.length;
    final fov = cameraFov(s, agent);
    final vfov = f32(fov * 0.75 * math.pi / 180);
    final ar = _num('Aspect Ratio', 0);
    final aspect = ar > 0 ? ar : s.display.renderWidth / s.display.renderHeight;
    final hfov = f32(vfov * aspect);
    final near = _num('Clip Plane - Near', 0.1);
    final far = _num('Clip Plane - Far', 1000);
    final sh = libm.sin(hfov / 2), ch = libm.cos(hfov / 2);
    final sv = libm.sin(vfov / 2), cv = libm.cos(vfov / 2);
    const none = 9999999.0;
    var tIn = none, bestIn = none, tAny = none, bestAny = none;
    final (pp, pq) = _parentWorld;
    var start = 0.0, end = len, step = 0.1;
    // Each sample's camera composed in place, the same operations as the
    // Vec and Quat forms (perf: eight objects a sample, ~40 samples a
    // solve).
    final cam = _cam, v = _trs;
    final tx = target.x, ty = target.y, tz = target.z;
    while (true) {
      for (var t = start; end > t; t = f32(t + step)) {
        if (!_poseInto(t)) return clamp(0, lo, hi);
        cam
          ..set(pp.x, pp.y, pp.z, pq.x, pq.y, pq.z, pq.w)
          ..compose(v[4], v[5], v[6], v[0], v[1], v[2], v[3])
          ..toLocal(tx, ty, tz);
        final lx = cam.lx, ly = cam.ly, lz = cam.lz;
        final z = lz > 0 ? 0.0 : -1000000.0;
        final dist = f32(math.sqrt(lx * lx + ly * ly + z * z));
        if (bestAny > dist) {
          tAny = t;
          bestAny = dist;
        }
        final inside =
            lz - near >= 0 &&
            far - lz >= 0 &&
            lz * sh - lx.abs() * ch >= 0 &&
            lz * sv - ly.abs() * cv >= 0;
        if (inside && bestIn > dist) {
          tIn = t;
          bestIn = dist;
        }
      }
      if (tIn >= none) return clamp(tAny, lo, hi);
      // The refine window as the exe bounds it: lo ≤ len, hi ≥ 0.
      var a = f32(tIn - step);
      if (a - len >= 0) a = len;
      var b = f32(tIn + step);
      if (b < 0) b = 0;
      step = f32(step * 0.1);
      start = a;
      end = b;
      if (!(step > 9.999999747378752e-05)) break;
    }
    return clamp(tIn, lo, hi);
  }

  /// `[lo, hi]` as the exe clamps: `t − lo ≥ 0`, then `t − hi ≥ 0`.
  static double clamp(double t, double lo, double hi) {
    var r = t - lo >= 0 ? t : lo;
    if (r - hi >= 0) r = hi;
    return r;
  }
}
