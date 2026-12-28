// The blend-graph walk animator for the player's direct control (Walk
// Animator 2, [EngineRules.blendGraphWalkers]):
// DirectControl.lua writes "Player - Current Direction" and "Player - Current
// Speed"; the walker's pre-pass turns them into the blend graphs' parameters,
// a steering yaw and the graphs' requests and fades; the Mover then moves the
// agent by the playing clips' root velocity (scaled by the walk or run speed
// scale), turns it by their root orientation's change or the steering, and
// keeps it on the walk boxes. See formats/s2/walk-animator.md.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show ClipLayer, Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'blend_graph.dart';
import 'blend_graph_data.dart';
import 'blend_graph_manager.dart';
import 'locomotion_root.dart';
import 'path_mover.dart' show setWorld;

/// The BlendGraphManager's idle clip's priority.
const _idlePriority = -1001;

class Locomotion {
  Locomotion(this.s, this.agent, this.bgmFile, this.bgm, {bool restore = false})
    : owner = Controller(length: 1, priority: graphPriority, looping: true) {
    bgmi = BlendGraphManagerInst(bgm, owner, _param, restore: restore);
    if (restore) return;
    owner
      ..ownContribution = 0
      ..play();
    for (final g in bgmi.graphs.values) {
      _layer(g);
    }
    if (bgm.idleAnm case final anm?) {
      final clip = s.runtime.engine.clipFor(agent.name, anm);
      if (clip != null) {
        idle = Controller(
          length: clip.length,
          priority: _idlePriority,
          looping: true,
        )..play();
        s.runtime.engine.playClip(
          agent.name,
          anm,
          idle!,
          owned: true,
          scene: agent.scene.name,
        );
      }
    }
  }

  /// A walker a snapshot's restore makes (its state follows).
  factory Locomotion.restore(GameSession s, GameAgent a, String file) =>
      Locomotion(
        s,
        a,
        file,
        BlendGraphManager.load(s.slice.root, file)!,
        restore: true,
      );

  final GameSession s;
  final GameAgent agent;
  final String bgmFile;
  final BlendGraphManager bgm;
  Controller owner;
  late BlendGraphManagerInst bgmi;

  /// The manager's idle clip's controller (WalkAnimator+0x28).
  Controller? idle;

  /// Each graph's chore entry's resources as pose entries.
  final _choreParts = <int, List<(String, Controller)>>{};

  int _noInput = 0;
  bool _fadingOut = false, _idleFading = false, _resetDone = false;
  double _fadeT = 0, _idleT = 0;

  /// The steering yaw this frame (WalkAnimator+0x220, +0x230 bit 0) and the
  /// Mover's re-base of the root orientation (Mover flag 0x10).
  Quat steer = Quat.identity;
  bool steerValid = false, rebaseRoot = false;
  Quat _prevRelQ = Quat.identity;
  (Vec, Quat)? _written;

  double _param(int? sym) => sym == null ? 0 : _num(sym, 0);

  double _num(int sym, double d) => switch (s.propsOf(agent).get(sym)?.value) {
    final num v => f32(v.toDouble()),
    _ => d,
  };
  static final _syms = <String, int>{};
  int _k(String k) => _syms[k] ??= symbolOfLua(k);
  double _n(String k, double d) => _num(_k(k), d);
  bool _b(String k, bool d) => switch (s.propsOf(agent).get(_k(k))?.value) {
    final bool v => v,
    _ => d,
  };
  void _set(String k, double v) =>
      s.propsOf(agent).setLocal(_k(k), 'float', f32(v));

  /// A graph's pose layer: its entries (a chore entry by its resources)
  /// mixed normalised under the graph's controller.
  void _layer(BlendGraphInst g) {
    final entries = <(String, Controller)>[];
    for (final (i, e) in g.graph.entries.indexed) {
      if (e.anm case final a?) entries.add((a, g.entryCtrls[i]));
      if (e.chore case final c?) {
        final data = s.slice.chore(c);
        for (final r in data?.resources ?? const []) {
          final f = r.file;
          if (f == null || !f.toLowerCase().endsWith('.anm')) continue;
          final part = Controller(
            length: r.resLength,
            manualTime: true,
            parent: g.ctrl,
          )..play();
          (_choreParts[g.kind] ??= []).add((f, part));
          entries.add((f, part));
        }
      }
    }
    s.runtime.engine.clipLayers.add(
      ClipLayer(
        agent.name,
        '',
        g.ctrl,
        scene: agent.scene.name,
        blend: entries,
      ),
    );
  }

  /// A chore entry's resources take the entry's time and weight
  /// (Chore::Play on the entry's controller): each its Time curve's clip
  /// time and the entry's weight times its contribution curve.
  void _choreTimes(BlendGraphInst g) {
    final parts = _choreParts[g.kind];
    if (parts == null) return;
    for (final (i, e) in g.graph.entries.indexed) {
      final data = e.chore == null ? null : s.slice.chore(e.chore!);
      if (data == null) continue;
      final ec = g.entryCtrls[i];
      var k = 0;
      for (final r in data.resources) {
        final f = r.file;
        if (f == null || !f.toLowerCase().endsWith('.anm')) continue;
        if (k >= parts.length) break;
        final (_, c) = parts[k++];
        final (t, w) = choreResourceAt(r, ec.time);
        c
          ..time = t
          ..ownContribution = f32(ec.ownContribution * w);
      }
    }
  }

  bool get _useNew => _b('Player - Use New Walk Animator', false);
  double get _speed => _n('Player - Current Speed', -1);

  /// IsActive(2): the player's free walk.
  bool get active {
    if (!_useNew || !s.freewalk) return false;
    final spd = _speed;
    if (spd >= -1.000001 && spd <= -0.999999) return false;
    if (s.runtime.states[agent.name]?.mover != null) return false;
    if (s.pathMovers[agent]?.path != null) return false;
    return true;
  }

  /// IsBGMActive(2).
  bool get bgmActive => _useNew && bgmi.state != bgmInactive;

  bool get running => s.running.contains(agent);
  double get speedScale => running ? bgm.runScale : bgm.walkScale;

  /// The pre-pass (before Mover::UpdateAll): Steer when active.
  void prePass(double dt) {
    if (dt <= 0 || !active) return;
    _steer(dt);
  }

  void _steer(double dt) {
    final dtS = f32(dt * speedScale);
    final dir = _n('Player - Current Direction', 0);
    final dirR = f32(dir * -0.017453292);
    final dfv = f32(_speed * _n('Walk Animator - WalkSpeed', 1.0805025));
    var av = dtS == 0 ? 0.0 : f32(dirR / dtS);
    final steering = bgmi.steering;
    final manual =
        _b('Walk Animator 2 - Manual Steering', true) &&
        (bgmi.state == bgmLooping ||
            (bgmi.state != bgmStopScheduled &&
                bgmi.state != bgmStopping &&
                steering));
    double ad;
    var lean = _n('Walk Animator - Lean In', 0);
    if (manual) {
      final rate =
          bgm.minSteer + (bgm.maxSteer - bgm.minSteer) * (dir.abs() / 180);
      final x = (dir / 90).clamp(-1.0, 1.0);
      final target = x.abs() >= 0.1 ? f32(-x * 50) : 0.0;
      final leanStep = f32(
        (bgm.minLean + (bgm.maxLean - bgm.minLean) * x.abs()) * dtS,
      );
      lean = (target - lean).abs() < leanStep
          ? target
          : f32(lean + (target > lean ? leanStep : -leanStep));
      if (lean.abs() > 100) lean = lean.sign * 100;
      _set('Walk Animator - Lean In', lean);
      var step = f32(-dir.sign * rate * dtS);
      if (step.abs() > dir.abs()) step = -dir;
      steer = Quat.fromEuler(0, f32(step * 0.017453292), 0);
      steerValid = true;
      av = 0;
      ad = 0;
    } else {
      final maxAv = f32(
        _n('Walk Animator - Max Angular Velocity', 50) * 0.017453292,
      );
      av = av.clamp(-maxAv, maxAv);
      steer = Quat.identity;
      steerValid = false;
      if (lean != 0) {
        final lo = _n('Walk Animator 2 - Min Lean Percent Velocity', 200);
        final hi = _n('Walk Animator 2 - Max Lean Percent Velocity', 300);
        final step = f32(
          (lo + (hi - lo) * (lean / 90).clamp(-1.0, 1.0).abs()) * dtS,
        );
        lean = lean.abs() < step ? 0 : f32(lean - lean.sign * step);
        if (bgmi.state == bgmStopScheduled && bgmi.current!.flags & 6 != 0) {
          lean = f32(lean * (1 - bgmi.nextContribution).clamp(0.0, 1.0));
        }
        _set('Walk Animator - Lean In', lean);
      }
      ad = dirR;
    }
    _set('Walk Animator - Angular Distance', ad);
    _set('Walk Animator - Forward Velocity', dfv);
    _set('Walk Animator - Lateral Velocity', 0);
    _set('Walk Animator - Angular Velocity', av);
    _set('Walk Animator - Desired Forward Velocity', dfv);
    final maxNoInput = _n('Walk Animator 2 - Max Frames No Input', 3);
    if (dfv <= 1e-6 && _noInput < maxNoInput) _noInput++;
    if (dfv - 1e-6 > 0 || _noInput < maxNoInput) {
      _walk(dfv, dtS);
    } else {
      _settle(dtS);
    }
    if (_b('Walk Animator 2 - Manual Steering', true) &&
        (steering ||
            bgmi.state == bgmLooping ||
            (bgmi.state == bgmStopScheduled &&
                bgmi.current?.kind == kindLoop))) {
      rebaseRoot = true;
    }
  }

  void _walk(double dfv, double dtS) {
    if (dfv - 1e-6 > 0) {
      _noInput = 0;
      bgmi.cancelStop();
    }
    _fadingOut = _idleFading = false;
    var w = owner.ownContribution;
    if (w < 1) {
      w = _b('Walk Animation - Blend Animations', true)
          ? math.min(
              f32(w + dtS / _n('Walk Animator 2 - Fade In Time', 0.1)),
              1.0,
            )
          : 1.0;
    }
    if (dtS > 0) {
      final st = bgmi.state;
      if (st == bgmInactive || st == bgmStopScheduled || st == bgmStopping) {
        _resetDone = false;
        bgmi.requestStart();
      }
      final ended = _update(dtS);
      final c = bgmi.current;
      if (ended && c != null && c.kind == kindStop && c.flags & 6 == 0) {
        bgmi.dropCurrent();
      }
    }
    owner.ownContribution = w;
    if (w == 1) {
      if (agent.baseLayers['Walk Animation - Idle']?.controller case final c?) {
        c
          ..time = 0
          ..pause();
      }
      idle
        ?..ownContribution = 0
        ..time = 0
        ..pause();
    }
  }

  void _settle(double dtS) {
    if (_idleFading) {
      var f = _idleT / _n('Walk Animator 2 - Idle Fade In Time', 0.5);
      if (f >= 0.999999) f = 1;
      idle?.ownContribution = f32(f);
      if (f >= 1) {
        _idleFading = false;
      } else {
        _update(dtS);
        _idleT = f32(_idleT + dtS);
      }
    } else if (bgmi.state == bgmInactive) {
      if (!_resetDone) {
        bgmi.resetToInactive();
        _resetDone = true;
      }
      idle
        ?..ownContribution = 1
        ..play();
      owner
        ..time = 0
        ..ownContribution = 0;
    } else if (_fadingOut) {
      var f = 1 - _fadeT / _n('Walk Animator 2 - Fade Out Time', 0.5);
      if (f <= 1e-6) f = 0;
      owner.ownContribution = f32(f);
      if (f <= 0) {
        bgmi.state = bgmInactive;
        _fadingOut = false;
        _idleFading = true;
        _idleT = 0;
        agent.baseLayers['Walk Animation - Idle']?.controller.play();
        idle?.play();
      } else {
        _update(dtS);
        _fadeT = f32(_fadeT + dtS);
      }
    } else {
      if (bgmi.canFadeOut) {
        _fadingOut = true;
        _fadeT = 0;
      } else {
        bgmi.requestStop();
      }
      _update(dtS);
    }
  }

  bool _update(double dtS) {
    final ended = bgmi.update(dtS);
    for (final g in bgmi.graphs.values) {
      _choreTimes(g);
    }
    return ended;
  }

  /// Update (frame step 20) when not active: the owner fades out by the
  /// frame's dt over "Walk Animation - Fade Out Time" and the manager resets
  /// at 0; the steering is cleared.
  void fadeOutInactive(double dt) {
    steer = Quat.identity;
    steerValid = false;
    final c = owner.ownContribution;
    if (c <= 0) return;
    final step = f32(dt / _n('Walk Animation - Fade Out Time', 0.1));
    final n = math.max(f32(c - step), 0.0);
    owner.ownContribution = n;
    if (n <= 0) {
      owner.time = 0;
      bgmi.reset();
    }
  }

  /// The Mover's part for the walker (Mover::Update): the root velocity
  /// integrated in the node's frame by the frame's dt (times the speed
  /// scale while active), the root orientation's change and the steering
  /// turned in, a node moved by someone else kept, then the walk-box clamp.
  void move(double dt) {
    if (!agent.alive || dt <= 0) return;
    if (s.runtime.states[agent.name]?.mover != null) {
      _written = null;
      return;
    }
    final (np, nq) = agent.world;
    final w = _written;
    final moved =
        w != null &&
        (w.$2.x != nq.x ||
            w.$2.y != nq.y ||
            w.$2.z != nq.z ||
            w.$2.w != nq.w ||
            (w.$1 - np).dot(w.$1 - np) >= 1e-8);
    final reb = moved && bgmi.state != bgmStarting;
    var dtM = dt;
    if (active) dtM = f32(dt * speedScale);
    final root = rootVelocity(s, agent, bgmi);
    var p = np, q = nq;
    if (root != null) {
      // The owner controller is in no mixer: its fade gates the graphs, it
      // doesn't scale their motion (formats/s2/walk-animator.md "Mixing").
      final (relT, relQ) = root;
      if (rebaseRoot) _prevRelQ = relQ;
      final crossfading = (bgmi.current?.flags ?? 0) & 6 != 0;
      final dq = crossfading ? Quat.identity : relQ * _prevRelQ.conj;
      _prevRelQ = relQ;
      p = p + nq.rotate(relT).scale(dtM);
      q = dq * q;
      if (_b('Walk Animator 2 - Manual Steering', true) && steerValid) {
        q = steer * q;
      }
    } else {
      _prevRelQ = Quat.identity;
    }
    rebaseRoot = false;
    if (reb) {
      p = np;
      q = nq;
    }
    // Original Game Fixes: a scene can leave the player beside the walk boxes.
    // He goes onto them as the free walk starts, not with his first step
    // (docs/quirks/Q-ep201-llama-use-end-off-walkboxes.md).
    final placed = s.slice.fixes && _useNew && (w == null || moved);
    final walks = s.freewalk && s.pathMovers[agent]?.path == null;
    if (bgmActive || placed && walks) {
      final wbName = s.walkBoxesNameOf(agent);
      final wb = wbName == null ? null : s.walkBoxesNamed(wbName);
      if (wb != null) p = wb.position(p, 0, height: 1) ?? p;
    }
    if (p.x != np.x || p.y != np.y || p.z != np.z || !identical(q, nq)) {
      setWorld(agent, p, q);
    }
    // A player who waits for his free walk counts as placed until then.
    _written = placed && !walks && !bgmActive ? null : agent.world;
  }

  void dispose() {
    for (final g in bgmi.graphs.values) {
      s.runtime.engine.stopClip(g.ctrl);
    }
    if (idle case final c?) {
      s.runtime.engine.stopClip(c);
      c.kill();
    }
    owner.kill();
  }

  void snapWrite(SnapWriter w) {
    w
      ..ref(owner)
      ..ref(idle)
      ..int_(_noInput)
      ..boolean(_fadingOut)
      ..boolean(_idleFading)
      ..boolean(_resetDone)
      ..f64(_fadeT)
      ..f64(_idleT)
      ..list([steer, _prevRelQ], (q) => w.doubles([q.x, q.y, q.z, q.w]))
      ..boolean(steerValid)
      ..boolean(rebaseRoot);
    final wr = _written;
    w.boolean(wr != null);
    if (wr != null) {
      w
        ..doubles([wr.$1.x, wr.$1.y, wr.$1.z])
        ..doubles([wr.$2.x, wr.$2.y, wr.$2.z, wr.$2.w]);
    }
    w.map(_choreParts, w.int_, (l) {
      w.list(l, (e) {
        w
          ..str(e.$1)
          ..ref(e.$2);
      });
    });
    bgmi.snapWrite(w);
  }

  void snapRead(SnapReader r) {
    owner = r.ref<Controller>();
    bgmi = BlendGraphManagerInst(bgm, owner, _param, restore: true);
    idle = r.ref<Controller?>();
    _noInput = r.int_();
    _fadingOut = r.boolean();
    _idleFading = r.boolean();
    _resetDone = r.boolean();
    _fadeT = r.f64();
    _idleT = r.f64();
    final qs = r.list(() {
      final d = r.doubles();
      return Quat(d[0], d[1], d[2], d[3]);
    });
    steer = qs[0];
    _prevRelQ = qs[1];
    steerValid = r.boolean();
    rebaseRoot = r.boolean();
    if (r.boolean()) {
      final p = r.doubles(), q = r.doubles();
      _written = (Vec(p[0], p[1], p[2]), Quat(q[0], q[1], q[2], q[3]));
    }
    r.mapInto(
      _choreParts,
      r.int_,
      () => r.list(() => (r.str(), r.ref<Controller>())),
    );
    bgmi.snapRead(r);
  }
}
