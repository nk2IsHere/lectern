// The WalkAnimator: made for agents whose props inherit
// module_walk_animator; it measures the agent's motion each frame (frame step
// 20) and drives its forward clip to match — it never moves the agent. It
// also makes the agent's LookHere node (see formats/telltale/engine-api/
// walking.md, "The walk animator").
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show ChoreInst, Controller;
import 'package:mcsm_lua/mcsm_lua.dart' show f32;
import 'package:mcsm_runtime/mcsm_runtime.dart' show ChoreHandle, Runtime;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'blend_graph_data.dart';
import 'locomotion.dart';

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
      ..boolean(choreMoved)
      ..ref(loco);
  }

  void snapRead(SnapReader r) {
    forwardAnm = r.strOrNull();
    forwardChore = r.strOrNull();
    forward = r.ref<Controller?>();
    _forwardHandle = r.ref<ChoreHandle?>();
    _forwardInst = r.ref<ChoreInst?>();
    prevPos = r.ref<Vec>();
    choreMoved = r.boolean();
    loco = r.ref<Locomotion?>();
  }

  /// The blend-graph walker ([EngineRules.blendGraphWalkers]), while "Locomotion Blend Graph Manager" names a
  /// manager the slice has (its key callback makes it for a shown agent).
  Locomotion? loco;

  /// "Locomotion Blend Graph Manager" changed: the old walker goes and,
  /// for a shown agent, a new one is made.
  void syncLoco() {
    if (!s.runtime.engine.rules.blendGraphWalkers) return;
    final file = GameSession.handleFile(_key('Locomotion Blend Graph Manager'));
    if (file == loco?.bgmFile) return;
    loco?.dispose();
    loco = null;
    if (file == null || agent.hidden) return;
    final bgm = BlendGraphManager.load(s.slice.root, file);
    if (bgm != null) loco = Locomotion(s, agent, file, bgm);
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

  /// The agent's world this frame (worldInto), kept with the animator.
  final _world = Float64List(7);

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

  /// "Look-at Target Node Position": the named node made on the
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

  /// "Walk Animation - Forward" changed: an equal value with a controller
  /// returns; otherwise the old controller is killed and, for a non-empty
  /// value, a new one made: looping (0x40), at [walkPriority], the
  /// AnimOrChore's length. The animation is tried first: linked on the owner
  /// without the Mover (flags −3); else the chore plays by `Chore::Play` on
  /// that controller with the WalkAnimator's remap (this+0xc0). Contribution
  /// 0 once the velocity source is found. The controller is never played
  /// here (Chore::Play doesn't play it either): it stays inactive until
  /// [update] pauses it on the first moving frame (see formats/telltale/
  /// engine-api/walking.md, "A chore-valued forward").
  void _syncForward() {
    final value = _key('Walk Animation - Forward');
    final anm = Runtime.baseLayerAnim(value);
    final chore = anm == null ? Runtime.baseLayerChore(value) : null;
    if (anm == forwardAnm && chore == forwardChore) return;
    _killForward();
    // Minecraft2.exe's key callback makes nothing for a hidden agent, so
    // the show's callbacks make the forward (formats/s2/chores.md "The walk
    // animator's forward").
    if (s.runtime.engine.rules.hiddenAgentsGetNoForward && agent.hidden) {
      forwardAnm = forwardChore = null;
      return;
    }
    forwardAnm = anm;
    forwardChore = chore;
    if (anm != null) {
      final stem = agent.data.skeleton;
      final clip = stem == null
          ? s.slice.propClip(anm)
          : s.slice.clip(stem.replaceAll(RegExp(r'\.[^.]*$'), ''), anm);
      if (clip == null) return;
      final c = Controller(
        length: clip.length,
        priority: walkPriority,
        looping: true,
      )..ownContribution = 0;
      forward = c;
      s.runtime.engine.playClip(agent.name, anm, c, scene: agent.scene.name);
      return;
    }
    if (chore == null || s.slice.chore(chore) == null) return;
    _playForwardChore(chore);
  }

  // alloc-cold: the forward chore changed.
  void _playForwardChore(String chore) {
    final h = s.runtime.playChore(
      chore,
      priority: walkPriority,
      loop: true,
      remap: Runtime.walkAnimatorRemap(agent.name, _key('Idle Agent Remap')),
      start: false,
      scene: agent.scene.name,
    );
    final c = h.controller..ownContribution = 0;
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
  /// chore's mixer for the chore agent named as the owner (the controller's
  /// contribution forced to 1 while reading).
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

  /// `AgentGetForwardAnimVelocity`: |relativeNode| × "Walk Speed
  /// Scale". Without a velocity source (no forward, or a chore forward
  /// with no chore agent of the owner's own name, such as `default`) the
  /// rule's [EngineRules.walkSpeedWithoutSource], unscaled
  /// (formats/s2/chores.md "The walk animator's forward").
  double get forwardAnimVelocity {
    _syncForward();
    final v = _clipVelocity();
    if (v == null) return f32(s.runtime.engine.rules.walkSpeedWithoutSource);
    return f32(v.length * _num('Walk Speed Scale', 1));
  }

  /// Update, frame step 20. The forward's controller follows the motion:
  /// each moving frame Pauses it (active, paused and fresh, so UpdateAll
  /// never advances it and the animator sets its time), a fade-out leaves
  /// its state alone, and at rest (or when a chore moved the agent) it gets
  /// SetTime(0) and Stop (inactive, not paused), its contribution kept. So
  /// `ControllerIsPlaying` and `ControllerIsPaused` are false while the
  /// agent stands, both true while it walks [ORACLE ep101 Backstage free
  /// walk].
  void update(double frameDt) {
    _syncForward();
    syncLoco();
    // The new walker in the player's free walk only fades the forward out
    // (formats/s2/walk-animator.md "The frame").
    if (loco case final l?) {
      if (l.active) {
        _fadeForwardOut(frameDt);
        choreMoved = false;
        agent.worldInto(_world, 0);
        _keepPrev();
        return;
      }
      l.fadeOutInactive(frameDt);
    }
    final dtS = frameDt * agent.scene.timeScale;
    if (dtS == 0) return;
    // The world and the velocity in scratch, the same steps
    // (Quat.conjRotateDiffScaledInto; perf: the world's vectors, quaternion
    // and record each frame an agent moves).
    final w = _world;
    agent.worldInto(w, 0);
    final v = _velocity;
    Quat.conjRotateDiffScaledOf(
      w[3],
      w[4],
      w[5],
      w[6],
      w[0],
      w[1],
      w[2],
      prevPos,
      1 / dtS,
      v,
    );
    final speed = Vec.lengthOf(v[0], v[1], v[2]);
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
        f.pause();
        if (c < 1) {
          // float32, as the exe's fields are.
          final step = f32(
            f32(dtS) / f32(_num('Walk Animation - Fade In Time', 0.1)),
          );
          c = blend ? math.min(f32(c + step), 1.0) : 1.0;
        }
        final clipZ = _clipVelocity()?.z ?? 0;
        var scale = clipZ == 0 ? double.nan : v[2] / clipZ;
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
        f.stopNow();
      }
    }
    choreMoved = false;
    _keepPrev();
  }

  /// [prevPos] from the world in [_world]: the same object while it holds.
  void _keepPrev() {
    final w = _world, p = prevPos;
    if (p.x != w[0] ||
        p.y != w[1] ||
        p.z != w[2] ||
        p.x.isNegative != w[0].isNegative ||
        p.y.isNegative != w[1].isNegative ||
        p.z.isNegative != w[2].isNegative) {
      prevPos = Vec(w[0], w[1], w[2]);
    }
  }

  void _fadeForwardOut(double dt) {
    final f = forward;
    if (f == null) return;
    final c = f.ownContribution;
    if (c <= 0) return;
    final step = f32(dt / _num('Walk Animation - Fade Out Time', 0.1));
    final n = math.max(f32(c - step), 0.0);
    f.ownContribution = n;
    if (n <= 0) f.time = 0;
  }

  void dispose() {
    _killForward();
    loco?.dispose();
    loco = null;
  }
}

final _velocity = Float64List(3);
