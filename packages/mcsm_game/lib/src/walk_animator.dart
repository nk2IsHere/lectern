// The WalkAnimator (MCD 0x4f05c0; REPORT-freewalk Q4): made for agents whose
// props inherit module_walk_animator; it measures the agent's motion each
// frame (frame step 20, 0x6dc1c0 → 0x6db930) and drives its forward clip to
// match — it never moves the agent. It also makes the agent's LookHere
// node (0x6dfa80).
import 'dart:math' as math;

import 'package:mcsm_snap/mcsm_snap.dart';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst, Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_runtime/mcsm_runtime.dart' show ChoreHandle, Runtime;

import 'lua/objects.dart' show symbolOfLua;
import 'math3d.dart';
import 'scenes.dart';
import 'session.dart';

/// The forward clip's priority after `WalkAnimatorUsePrioritiesVer2`.
const walkPriority = -549;

class WalkAnimator {
  WalkAnimator(this.s, this.agent) : prevPos = agent.world.$1 {
    _makeLookHere();
  }

  /// A walk animator a snapshot's restore makes (its state follows).
  WalkAnimator.snapNew(this.s, this.agent) : prevPos = Vec.zero;

  void snapWrite(SnapWriter w) {
    w
      ..strOrNull(forwardAnm)
      ..strOrNull(forwardChore)
      ..ref(forward)
      ..ref(_forwardHandle)
      ..ref(_forwardInst)
      ..ref(prevPos)
      ..boolean(choreMoved);
  }

  void snapRead(SnapReader r) {
    forwardAnm = r.strOrNull();
    forwardChore = r.strOrNull();
    forward = r.ref<Controller?>();
    _forwardHandle = r.ref<ChoreHandle?>();
    _forwardInst = r.ref<ChoreInst?>();
    prevPos = r.ref<Vec>();
    choreMoved = r.boolean();
  }
  final GameSession s;
  final GameAgent agent;

  /// The forward's animation (an animation-valued AnimOrChore), else null.
  String? forwardAnm;

  /// The forward's chore (a chore-valued AnimOrChore, played by Chore::Play
  /// on [forward]), else null.
  String? forwardChore;
  Controller? forward;
  ChoreHandle? _forwardHandle;
  ChoreInst? _forwardInst;
  Vec prevPos;

  /// Set when a chore drove the agent's absoluteNode this frame.
  bool choreMoved = false;

  Object? _key(String k) =>
      s.propsOf(agent).get(_symbols[k] ??= symbolOfLua(k))?.value;

  /// The key names' Symbols (the callers pass literals; perf: a CRC-64 of
  /// the name per lookup, several lookups per walking agent per frame).
  static final _symbols = <String, int>{};
  double _num(String k, double d) => switch (_key(k)) {
    final num v => v.toDouble(),
    _ => d,
  };
  bool _bool(String k, bool d) => switch (_key(k)) {
    final bool v => v,
    _ => d,
  };

  /// "Look-at Target Node Position" (0x6dfa80): the named node made on the
  /// root at that position (skeletal agents only).
  void _makeLookHere() {
    if (agent.data.skeleton == null) return;
    final name = _key('Look-at Target Node Name');
    final pos = _key('Look-at Target Node Position');
    if (name is! String || name.isEmpty || pos is! List || pos.length < 3) {
      return;
    }
    double c(int i) => f32((pos[i] as num).toDouble());
    agent.additionalNodes[name.toLowerCase()] = Vec(c(0), c(1), c(2));
  }

  /// "Walk Animation - Forward" changed (0x6ddbb0): an equal value with a
  /// controller returns; otherwise the old controller is killed and, for a
  /// non-empty value, a new one made: looping (0x40), at [walkPriority]
  /// ([0xd892dc]), the AnimOrChore's length (0x6e1750). The animation is
  /// tried first: linked on the owner without the Mover (flags −3); else
  /// the chore plays by `Chore::Play` (0x6eda60) on that controller with
  /// the WalkAnimator's remap (this+0xc0). Contribution 0 once the
  /// velocity source is found (0x6de0dd). The controller is never played
  /// here: [update] sets its time (we play it at once, contribution 0).
  void _syncForward() {
    final value = _key('Walk Animation - Forward');
    final anm = Runtime.baseLayerAnim(value);
    final chore = anm == null ? Runtime.baseLayerChore(value) : null;
    if (anm == forwardAnm && chore == forwardChore) return;
    _killForward();
    forwardAnm = anm;
    forwardChore = chore;
    if (anm != null) {
      final stem = agent.data.skeleton;
      final clip = stem == null
          ? s.slice.propClip(anm)
          : s.slice.clip(stem.replaceAll(RegExp(r'\.[^.]*$'), ''), anm);
      if (clip == null) return;
      final c =
          Controller(length: clip.length, priority: walkPriority, looping: true)
            ..play()
            ..ownContribution = 0;
      // Out of the fresh state at once: the animator sets its time itself.
      c.advance(1e-9);
      c.time = 0;
      forward = c;
      s.runtime.engine.playClip(agent.name, anm, c);
      return;
    }
    if (chore == null || s.slice.chore(chore) == null) return;
    final h = s.runtime.playChore(
      chore,
      priority: walkPriority,
      loop: true,
      remap: Runtime.walkAnimatorRemap(agent.name, _key('Idle Agent Remap')),
    );
    final c = h.controller
      ..ownContribution = 0
      // Paused (as Update's 0x5fc2f0 leaves it): UpdateAll never advances
      // it; the animator sets its time.
      ..paused = true;
    c.time = 0;
    _forwardHandle = h;
    _forwardInst = s.runtime.engine.playing.lastWhere(
      (i) => identical(i.controller, c),
    );
    forward = c;
  }

  void _killForward() {
    final old = forward;
    if (old != null) {
      s.runtime.engine.stopClip(old);
      old.kill();
    }
    _forwardHandle?.kill();
    _forwardHandle = null;
    _forwardInst = null;
    forward = null;
  }

  /// The forward's `relativeNode` at its current time: the clip's, or the
  /// chore's mixer for the chore agent named as the owner (0x7dcd30;
  /// 0x6db7c0 forces the controller's contribution to 1 while reading).
  Vec? _clipVelocity() {
    final f = forward;
    if (f == null) return null;
    final inst = _forwardInst;
    final v = inst != null
        ? s.runtime.engine.relativeVelocity(inst, agent.name)
        : forwardAnm == null
        ? null
        : s.runtime.engine.clipVelocity(agent.name, forwardAnm!, f.time);
    return v == null ? null : Vec(v.x, v.y, v.z);
  }

  /// The clip's forward speed (its `relativeNode` z): the PathMover's.
  double? get clipSpeed {
    _syncForward();
    return _clipVelocity()?.z;
  }

  /// `AgentGetForwardAnimVelocity` (0x6db7c0): |relativeNode| × "Walk Speed
  /// Scale".
  double get forwardAnimVelocity {
    _syncForward();
    final v = _clipVelocity();
    return v == null ? 0 : f32(v.length * _num('Walk Speed Scale', 1));
  }

  /// Update (0x6db930), frame step 20.
  void update(double frameDt) {
    _syncForward();
    final dtS = frameDt * agent.scene.timeScale;
    if (dtS == 0) return;
    final (p, q) = agent.world;
    final v = q.conj.rotate(p - prevPos).scale(1 / dtS);
    final speed = v.length;
    final moving =
        !choreMoved &&
        _bool('Walk Animator - Enabled', true) &&
        speed <= _num('Walk Animator - Max Walk Speed', 10) &&
        speed > 1e-4;
    final f = forward;
    if (f != null) {
      final blend = _bool('Walk Animation - Blend Animations', true);
      var c = f.ownContribution;
      if (moving) {
        if (c < 1) {
          // float32, as the exe's fields are.
          final step = f32(
            f32(dtS) / f32(_num('Walk Animation - Fade In Time', 0.1)),
          );
          c = blend ? math.min(f32(c + step), 1.0) : 1.0;
        }
        final clipZ = _clipVelocity()?.z ?? 0;
        var scale = clipZ == 0 ? double.nan : v.z / clipZ;
        final minClamp = _num('Forward Scale Min Clamp', 1);
        if (_bool('Use Forward Scale Min Clamp', false) && minClamp > scale) {
          scale = minClamp;
        }
        final step = scale.isFinite && scale.abs() > 0.001 && scale.abs() < 1e30
            ? scale
            : 1.0;
        var t = f.time + step * dtS;
        if (f.length > 0) t %= f.length;
        f.time = f32(t);
        f.ownContribution = f32(c);
      } else if (c > 0 && !choreMoved) {
        final step = f32(
          f32(dtS) / f32(_num('Walk Animation - Fade Out Time', 0.1)),
        );
        f.ownContribution = blend
            ? math.max(f32(c - math.min(step, 1.0)), 0.0)
            : 0;
      } else {
        f.time = 0;
        f.ownContribution = 0;
      }
    }
    choreMoved = false;
    prevPos = p;
  }

  void dispose() => _killForward();
}
