// The combat and movement bindings: facing and turning, the physics movers
// (Physics*), ControllerFadeIn, the cursor hit test, blocking keys, an
// agent's controllers, the walk-box click ray and the camera's screen → world
// point (see formats/telltale/engine-api/combat.md). Each binding returns
// `lua_gettop` after `settop(0)` and its pushes.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart' show Control, Trs;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart';
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart';
import 'chores.dart' show choreFileOf;
import 'math.dart' show luaToVec;
import 'rest.dart' show screenFocal;
import 'selectable.dart' show rayBox, selectableBox;

bool _truthy(Object? v) => v != null && v != false;

// --- Node::FacePoint and Quaternion::SetDirection ---

/// SetDirection on an identity quaternion: |dir| (x² + y², + z²) must lie
/// in [0.99999899, 1.00000095] (two float constants), else the identity
/// stays; then SetEuler(−asinf(y), (float)atan2(x, z), 0) (see
/// formats/telltale/engine-api/combat.md, "Facing and turning").
Quat setDirection(Vec d) {
  final len = f32(
    math.sqrt(f32(f32(f32(d.x * d.x) + f32(d.y * d.y)) + f32(d.z * d.z))),
  );
  if (!(len >= 0.9999989867210388 && 1.0000009536743164 >= len)) {
    return Quat.identity;
  }
  final yaw = f32(libm.atan2(d.x, d.z));
  final pitch = -f32(libm.asin(d.y.clamp(-1.0, 1.0)));
  return Quat.fromEuler(pitch, yaw, 0);
}

/// Node::FacePoint: [target] (world) into the parent's frame
/// (`conj(parentQ)·(target − parentPos)`), minus the local position,
/// normalised with the eps rule (a zero vector stays zero, so the result is
/// the identity), becomes the **local** rotation through SetDirection — a
/// full look (pitch included, roll 0). Written now.
void facePoint(GameAgent a, Vec target) {
  var local = target;
  if (a.parentFrame case (final pp, final pq)) {
    local = pq.conj.rotate(target - pp);
  }
  final d = local - a.localPos;
  final inv = f32(1 / d.guardedLength);
  a.localQuat = setDirection(
    Vec(f32(inv * d.x), f32(d.y * inv), f32(d.z * inv)),
  );
}

/// PathAgentFacePos and PathAgentFaceAgent: [target] (world) into [a]'s
/// frame with its local y zeroed, back to world, then [facePoint]. The look
/// stays in a's own plane but its roll goes, so a lean a chore's blocking
/// left (Ep101 Backstage `use_axel_1`: 12°) straightens on the first face.
void facePointLevel(GameAgent a, Vec target) {
  final (ap, aq) = a.world;
  final l = aq.conj.rotate(target - ap);
  facePoint(a, aq.rotate(Vec(l.x, 0, l.z)) + ap);
}

// --- The physics movers (constructor, MoveTo, Update) ---

/// One agent's physics object: an ObjData on its node and a Periodic (see
/// formats/telltale/engine-api/combat.md, "Physics movers"). Field offsets
/// are the exe's.
class PhysicsMover {
  PhysicsMover._(this.agent);
  final GameAgent agent;

  /// A mover a snapshot's restore makes (its state follows).
  PhysicsMover.snapNew(this.agent);

  void snapWrite(SnapWriter w) {
    for (final v in [start, pos, vel, acc]) {
      w.ref(v);
    }
    for (final d in [duration, last, elapsed, ground, t]) {
      w.f64(d);
    }
    w
      ..boolean(applyToNode)
      ..boolean(done)
      ..int_(mode)
      ..boolean(_dead);
  }

  void snapRead(SnapReader r) {
    start = r.ref<Vec>();
    pos = r.ref<Vec>();
    vel = r.ref<Vec>();
    acc = r.ref<Vec>();
    duration = r.f64();
    last = r.f64();
    elapsed = r.f64();
    ground = r.f64();
    t = r.f64();
    applyToNode = r.boolean();
    done = r.boolean();
    mode = r.int_();
    _dead = r.boolean();
  }

  /// The mover's Periodic (a snapshot's recipe).
  static bool Function() snapPeriodic(PhysicsMover m, GameSession s) =>
      snapFn(() => m.update(s), 'game.physicsPeriodic', [m, s]);

  /// +0x10 start, +0x1c current, +0x28 velocity, +0x34 acceleration.
  Vec start = Vec.zero, pos = Vec.zero, vel = Vec.zero, acc = Vec.zero;

  /// +0x68 the duration; +0x70 the total time at the last update; +0x74 the
  /// elapsed time; +0x78 a ground timer (−1; its branch needs +0x81, never
  /// set); +0x7c the evaluation time.
  double duration = 0, last = 0, elapsed = 0, ground = -1, t = 0;

  /// +0x80: write the node (`PhysicsMoveAgentTo*` arg 4); +0x82: done.
  bool applyToNode = true, done = false;

  /// +0x40: 0 for the To* moves (the Through* modes are 1; unbound).
  int mode = 0;
  bool _dead = false;

  /// Update, a Periodic: the elapsed time is `(GetTotalTime −
  /// last) × S` (S the agent's scene time scale, agent+0x54 → +0x20). A To*
  /// move whose elapsed time reaches the duration is done **without** a last
  /// position write (it stops one step short of the target); otherwise the
  /// position `start + (v·t + ½·a·t·t)` is written to the node's **local**
  /// position (when +0x80). A done mover stays, firing the done-moving
  /// callbacks at the end of every update, until stopped or replaced.
  bool update(GameSession s) {
    if (_dead) return false;
    if (!agent.alive) {
      (s.physicsWorld as PhysicsWorld?)?._destroy(this);
      _dead = true;
      return false;
    }
    final now = s.clock;
    final dt = f32(f32(now - last) * agent.scene.timeScale);
    t = f32(t + dt);
    elapsed = f32(elapsed + dt);
    ground = f32(ground - dt);
    if (mode == 0 && elapsed >= duration) {
      elapsed = duration;
      t = duration;
      done = true;
    }
    if (!done) {
      double axis(double s0, double v, double a) =>
          f32(s0 + f32(f32(v * t) + f32(f32(f32(a * 0.5) * t) * t)));
      pos = Vec(
        axis(start.x, vel.x, acc.x),
        axis(start.y, vel.y, acc.y),
        axis(start.z, vel.z, acc.z),
      );
      if (applyToNode) agent.localPos = pos;
    }
    last = now;
    if (done) (s.physicsWorld as PhysicsWorld?)?.fireDone(agent);
    return true;
  }
}

/// The global moving list (a `DCArray<Ptr<Agent>>`) and each agent's mover,
/// per session (it survives LoadScript, like the exe's globals).
class PhysicsWorld {
  PhysicsWorld._(this.s);
  final GameSession s;

  /// The session's world, made for a snapshot's restore.
  static PhysicsWorld snapOf(GameSession s) => physicsOf(s);

  void snapWrite(SnapWriter w) {
    w.map(movers, w.ref, w.ref);
    // alloc: a snapshot's write, no frame's
    w.list(moving, w.ref);
    w.strs(doneCallbacks);
  }

  void snapRead(SnapReader r) {
    r.mapInto(movers, r.ref<GameAgent>, r.ref<PhysicsMover>);
    // alloc: a snapshot's restore, no frame's
    r.listInto(moving, r.ref<GameAgent>);
    r.listInto(doneCallbacks, r.str);
  }

  /// Each agent's mover, the ObjData on its node.
  final movers = <GameAgent, PhysicsMover>{};

  /// The moving list: an agent goes in when MoveTo makes its mover, and out
  /// only through StopMovingAgent, which takes two entries out for a mover
  /// it destroys (the mover's destructor stops the agent again; see
  /// formats/telltale/engine-api/combat.md, "The moving list and
  /// StopMovingAgent").
  final moving = <GameAgent>[];

  /// The done-moving callbacks (one global Callbacks list): Lua function
  /// names, appended by `PhysicsSetDoneMovingCallback` without a duplicate
  /// check and never removed.
  final doneCallbacks = <String>[];

  /// Callbacks::Call in insertion order with the agent's name; each is a
  /// LUAFunction call, a new main-state thread resumed at once, so the
  /// callback may Yield (CombatGhastAI.lua's
  /// CombatGhast_FireballFinishedMoving does).
  void fireDone(GameAgent a) {
    for (final name in [...doneCallbacks]) {
      final fn = s.lua.vm.globals.get(name);
      if (fn is LuaFunction) s.lua.sm.start(fn, [luaString(a.name)]);
    }
  }

  /// StopMovingAgent: nothing for an agent not in the moving list; else its
  /// mover, if its node has one, is destroyed (its done-moving callbacks
  /// first when [fireDone]), and the entry at the agent's index goes. The
  /// destructor's own stop has already taken the agent's entry out, so that
  /// index then names the next agent's (or the last one's): that agent's
  /// mover runs on, and no stop reaches it; a MoveTo sets it up again
  /// outside the list ([_take]).
  void stop(GameAgent a, {bool fireDone = false}) {
    final i = moving.indexOf(a);
    if (i < 0) return;
    final m = movers[a];
    if (m != null) {
      if (fireDone) this.fireDone(a);
      _destroy(m);
    }
    _removeAt(i);
  }

  /// The sweep of finished movers: from the list's end, each listed
  /// agent whose mover is done loses it (its destructor's stop takes the
  /// agent's entry out). A finished mover outside the list stays, firing
  /// its done-moving callbacks every update.
  void sweep() {
    for (var i = moving.length - 1; i >= 0; i--) {
      if (i >= moving.length) continue;
      final m = movers[moving[i]];
      if (m != null && m.done) _destroy(m);
    }
  }

  /// The mover's ObjData leaves the node and the mover dies; its
  /// destructor stops the agent.
  void _destroy(PhysicsMover m) {
    movers.remove(m.agent);
    m._dead = true;
    stop(m.agent);
  }

  /// The DCArray's RemoveElement: the entries after [i] move down and the
  /// last slot goes, so an index at or past the end drops the last entry.
  void _removeAt(int i) {
    if (moving.isEmpty) return;
    if (i >= moving.length - 1) {
      moving.removeLast();
    } else {
      moving.removeAt(i);
    }
  }

  /// MoveTo: always stops the agent first; at the target (its
  /// local position within 1e-8²) nothing more. Else the agent's mover
  /// ([_take]) starts at
  /// the node's **local** position (the target is taken in the same frame),
  /// `v = Δ·((1/T)·|Δ|/|Δ|)`; with [gravity] `a.y = −9.8` and `v.y = Δy/T −
  /// T·(−4.9)` (a ballistic arc that lands on the target).
  PhysicsMover? moveTo(
    GameAgent a,
    Vec target,
    double time,
    bool applyToNode,
    bool gravity,
  ) {
    final p = a.localPos;
    final dx = f32(p.x - target.x),
        dy = f32(p.y - target.y),
        dz = f32(p.z - target.z);
    final d2 = f32(f32(f32(dy * dy) + f32(dx * dx)) + f32(dz * dz));
    stop(a);
    if (9.99999993922529e-09 > d2) return null; // f32(1e-8)
    final m = _take(a, p)
      ..duration = time
      ..applyToNode = applyToNode
      ..mode = 0
      ..acc = Vec(0, gravity ? f32(-9.8) : 0, 0);
    final ex = f32(target.x - p.x),
        ey = f32(target.y - p.y),
        ez = f32(target.z - p.z);
    final len = f32(
      math.sqrt(f32(f32(f32(ey * ey) + f32(ex * ex)) + f32(ez * ez))),
    );
    final inv = f32(1 / time);
    final k = f32(f32(inv * len) / len);
    var vy = f32(ey * k);
    if (gravity) vy = f32(f32(ey * inv) - f32(time * f32(-4.9)));
    m.vel = Vec(f32(ex * k), vy, f32(ez * k));
    return m;
  }

  /// MoveToBySpeed: `T = |pos − target| / speed`; a zero distance
  /// does nothing at all (no stop).
  void moveToBySpeed(
    GameAgent a,
    Vec target,
    double speed,
    bool applyToNode,
    bool gravity,
  ) {
    final p = a.localPos;
    final dx = f32(p.x - target.x),
        dy = f32(p.y - target.y),
        dz = f32(p.z - target.z);
    final len = f32(
      math.sqrt(f32(f32(f32(dy * dy) + f32(dx * dx)) + f32(dz * dz))),
    );
    if (!(len > 0)) return;
    moveTo(a, target, f32(len / speed), applyToNode, gravity);
  }

  /// S2's PhysicsMoveAgent: stops the agent's move (no done callbacks),
  /// then a mover from the node's local position with velocity [vel] and
  /// acceleration [acc]; [mode] 0 ends after [duration], 1 runs until
  /// stopped or replaced (formats/s2/bindings.md "Physics moves").
  void moveFree(
    GameAgent a,
    Vec vel,
    Vec acc,
    bool applyToNode,
    int mode,
    double duration,
  ) {
    final p = a.localPos;
    stop(a);
    _take(a, p)
      ..vel = vel
      ..acc = acc
      ..mode = mode
      ..duration = mode == 0 ? duration : 0
      ..applyToNode = applyToNode;
  }

  /// The agent's mover set up afresh from [p] after the stop: the one its
  /// node has, which the stop did not reach when the agent was out of the
  /// moving list, or a new one, which alone joins the list and the
  /// Periodics.
  PhysicsMover _take(GameAgent a, Vec p) {
    var m = movers[a];
    if (m == null) {
      m = movers[a] = PhysicsMover._(a);
      moving.add(a);
      // A Periodic: prepended to the list (newest first).
      s.periodics.insert(0, PhysicsMover.snapPeriodic(m, s));
    }
    return m
      ..start = p
      ..pos = p
      ..vel = Vec.zero
      ..acc = Vec.zero
      ..last = s.clock
      ..elapsed = 0
      ..ground = -1
      ..t = 0
      ..done = false;
  }
}

/// The session's physics movers.
PhysicsWorld physicsOf(GameSession s) =>
    (s.physicsWorld ??= PhysicsWorld._(s)) as PhysicsWorld;

// alloc-setup: binds once; its closures are what the scripts call.
void bindCombatApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;

  int pushVec(LuaThread L, Vec v) {
    L.push(o.vectors.push(v.x, v.y, v.z));
    return 1;
  }

  /// LuaToVector2: a Vector's x, y; a table's x, y fields.
  (double, double) vector2(Object? v) {
    final u = o.vectors.of(v);
    if (u != null) return (u[0].toDouble(), u[1].toDouble());
    if (v is LuaTable) {
      double g(String k) => switch (v.get(k)) {
        final double d => d,
        final String str => stringToNumber(str) ?? 0,
        _ => 0,
      };
      return (g('x'), g('y'));
    }
    return (0, 0);
  }

  // AgentFacePos(agent, pos) (Node::FacePoint): the full look at pos,
  // written now; nothing without an agent.
  b('AgentFacePos', (L) {
    final a = ctx.toAgent(L.arg(1));
    final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
    L.setTop(0);
    if (a != null) facePoint(a, pos);
    return 0;
  });

  // PathAgentFaceAgent(a, target): a level look at target's world position
  // in a's own plane. Nothing unless both agents exist.
  b('PathAgentFaceAgent', (L) {
    final a = ctx.toAgent(L.arg(1)), t = ctx.toAgent(L.arg(2));
    L.setTop(0);
    if (a == null || t == null) return 0;
    facePointLevel(a, t.world.$1);
    return 0;
  });

  // AgentTurnTowards(agent, degPerSec, pos) → done: one frame's
  // turn about the agent's local up. The step is `deg·0.0174532924 ×
  // frame dt` (unscaled); the angle is atan2(x, z) of pos in the agent's
  // frame. Within one step it turns the whole angle and returns true; else
  // ±step (0 for a zero angle) and false. The yaw post-multiplies the local
  // rotation (local ⊗ yaw), unnormalised. No agent → false.
  b('AgentTurnTowards', (L) {
    final a = ctx.toAgent(L.arg(1));
    final pos = luaToVec(o, L.arg(3)) ?? Vec.zero;
    final step = f32(f32((L.toNumber(2) ?? 0) * degToRad) * f32(s.dt));
    L.setTop(0);
    var done = false;
    if (a != null) {
      final (ap, aq) = a.world;
      final l = aq.conj.rotate(pos - ap);
      final angle = f32(libm.atan2(l.x, l.z));
      final double turn;
      if (step > angle.abs()) {
        done = true;
        turn = angle;
      } else {
        turn = angle == 0
            ? 0
            : angle > 0
            ? step
            : f32(-step);
      }
      a.localQuat = a.localQuat * Quat.fromEuler(0, turn, 0);
    }
    L.push(done);
    return 1;
  });

  final physics = physicsOf(s);

  // PhysicsMoveAgentToByTime(agent, pos, time, applyToNode, gravity) and
  // ...BySpeed(agent, pos, speed, …): numbers as float, flags by
  // lua_toboolean; nothing returned.
  for (final bySpeed in [false, true]) {
    b(bySpeed ? 'PhysicsMoveAgentToBySpeed' : 'PhysicsMoveAgentToByTime', (L) {
      final a = ctx.toAgent(L.arg(1));
      final pos = luaToVec(o, L.arg(2)) ?? Vec.zero;
      final x = f32(L.toNumber(3) ?? 0);
      final node = _truthy(L.arg(4)), gravity = _truthy(L.arg(5));
      L.setTop(0);
      if (a == null) return 0;
      if (bySpeed) {
        physics.moveToBySpeed(a, pos, x, node, gravity);
      } else {
        physics.moveTo(a, pos, x, node, gravity);
      }
      return 0;
    });
  }

  // PhysicsMoveAgent(agent, velocity, acceleration, applyToNode, mode,
  // duration [, bounce, bounceFactor]): mode "time" is 0, "stopped" or
  // anything else 1; the duration as float; args 7 and 8 (a ground
  // bounce) only with 7+ and 8+ arguments, which the shipped Lua never
  // passes, so they are not modelled.
  b('PhysicsMoveAgent', (L) {
    final a = ctx.toAgent(L.arg(1));
    final vel = luaToVec(o, L.arg(2)) ?? Vec.zero;
    final acc = luaToVec(o, L.arg(3)) ?? Vec.zero;
    final node = _truthy(L.arg(4));
    final mode = L.toStr(5) == 'time' ? 0 : 1;
    final duration = f32(L.toNumber(6) ?? 0);
    L.setTop(0);
    if (a != null) physics.moveFree(a, vel, acc, node, mode, duration);
    return 0;
  });

  // PhysicsSetDoneMovingCallback(name): lua_tolstring of arg 1
  // ("" when not a string) appended to the done-moving callbacks.
  b('PhysicsSetDoneMovingCallback', (L) {
    final name = L.toStr(1) ?? '';
    L.setTop(0);
    physics.doneCallbacks.add(name);
    return 0;
  });

  // PhysicsStopMovingAgent(agent [, fireDone]):
  // arg 2 only with 2+ arguments.
  b('PhysicsStopMovingAgent', (L) {
    final n = L.getTop();
    final a = ctx.toAgent(L.arg(1));
    final fire = n > 1 && _truthy(L.arg(2));
    L.setTop(0);
    if (a != null) physics.stop(a, fireDone: fire);
    return 0;
  });

  // ControllerFadeIn(c, t [, eased]): with t > 0 and
  // a non-zero effective contribution (+0x1c, own × the parents'), the
  // contribution restarts at 0 and fades back to it over t; at 0 it is set
  // to 0 and any fade cancelled. Then, whatever t, the controller is
  // activated, fresh and unpaused (ControllerIsPlaying true).
  b('ControllerFadeIn', (L) {
    final c = ctx.toController(L.arg(1));
    final t = f32(L.toNumber(2) ?? 0);
    // Arg 3 (eased, +0x6c; read with 3+ arguments) isn't modelled: the
    // shipped Lua never passes it, and Controller.fadeTo has no eased mode.
    L.setTop(0);
    if (c == null) return 0;
    if (t > 0) {
      var target = c.ownContribution;
      for (var p = c.parent; p != null; p = p.parent) {
        target = f32(target * p.ownContribution);
      }
      if (target != 0) {
        c.ownContribution = 0;
        c.fadeTo(target, t);
      } else {
        c.fadeTo(0, 0);
      }
    }
    c.play();
    return 0;
  });

  // AgentIsUnderCursor(agent): the agent's Selectable (from the global
  // list) hit-tested at cursor 0's pixel through its scene's camera. No
  // hidden, scene or occlusion test. No agent, Selectable or camera → false.
  b('AgentIsUnderCursor', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final cam = a?.scene.camera;
    final box = a == null ? null : selectableBox(s, a);
    if (a == null || cam == null || box == null) {
      L.push(false);
      return 1;
    }
    final w = s.display.renderWidth, h = s.display.renderHeight;
    final px = (s.controls.cursor.x * w).truncate(),
        py = (s.controls.cursor.y * h).truncate();
    final f = screenFocal(s, cam);
    final (cp, cq) = cam.world;
    final dir = cq.rotate(Vec((w / 2 - px) / f, (h / 2 - py) / f, 1));
    L.push(rayBox(a, box, cp, dir) != null);
    return 1;
  });

  // ChoreGetBlockingKeysTable(chore, agentName): the chore's agent (none →
  // nil), its resource "<agent> blocking" (by Symbol among all the chore's resources; the exe creates an empty one
  // when missing, which yields nil here too), and for each value of kind 4
  // that is a KeyframedValue<Transform> one table of 9 numbers per key —
  // time, tangent mode, translation xyz, rotation xyzw — at 1-based
  // indices that continue across tables. The tables are all returned; nil
  // when no number was pushed.
  b('ChoreGetBlockingKeysTable', (L) {
    final file = choreFileOf(ctx, L.arg(1));
    final agent = L.toStr(2) ?? '';
    L.setTop(0);
    final d = file == null ? null : s.slice.chore(file);
    final ca = d?.agents
        .where((x) => x.name.toLowerCase() == agent.toLowerCase())
        .firstOrNull;
    if (d == null || ca == null) {
      L.push(null);
      return 1;
    }
    final want = '${ca.name} blocking'.toLowerCase();
    final crc = hex64(symbolOfLua(want));
    final res = d.resources
        .where(
          (r) =>
              r.name?.toLowerCase() == want || r.nameCrc.toLowerCase() == crc,
        )
        .firstOrNull;
    var index = 1;
    var pushed = 0;
    if (res != null) {
      // Plain controls in their order, then the walk paths (their order
      // among the controls isn't kept) [INF].
      final values = <Control>[
        for (final c in res.controls.values)
          if (c.kind == 4 && c.type == 'Transform') c,
        for (final p in res.paths)
          if (p.path.kind == 4) p.path,
      ];
      for (final c in values) {
        final t = LuaTable();
        final keys = c.values;
        for (var i = 0; i < keys.length; i++) {
          final v = keys.valueAt(i);
          if (v is! Trs) continue;
          List<double> pad(List<double> l, int n) => [
            for (var i = 0; i < n; i++) i < l.length ? l[i] : 0.0,
          ];
          for (final x in [
            f32(keys.timeAt(i)),
            keys.tangentAt(i).toDouble(),
            ...pad(v.translation, 3).map((x) => f32(x)),
            ...pad(v.rotation, 4).map((x) => f32(x)),
          ]) {
            t.setInt(index++, x);
          }
        }
        L.push(t);
        pushed++;
      }
    }
    if (index <= 1) {
      L.push(null);
      pushed++;
    }
    return pushed;
  });

  // AgentGetControllers(agent): the controllers in the agent's
  // AnimationManager (a std::set, so pointer order) as a 1-based table; {}
  // without an agent or manager. Chore::Play adds the chore's own controller
  // to each chore agent's manager, a resource-less agent's too; nested
  // chores' controllers are not in it, clips played by their own controllers
  // (PlayAnimation, the WalkAnimator's forward clip) are (see
  // formats/telltale/engine-api/combat.md, "AgentGetControllers"). Ours:
  // GameSession.agentControllers [INF order].
  b('AgentGetControllers', (L) {
    final a = ctx.toAgent(L.arg(1));
    L.setTop(0);
    final t = LuaTable();
    if (a != null) {
      var k = 1;
      for (final c in s.agentControllers(a.name, a)) {
        t.setInt(k++, ctx.controllerTable(c));
      }
    }
    L.push(t);
    return 1;
  });

  // WalkBoxesGetClickPos([wbox | _, scene]): one argument → that walk box
  // and the bottom scene; two → arg 1 ignored, the scene's own walk boxes;
  // else the bottom scene's. A ray from the scene camera's world position
  // through cursor 0's pixel (normalised) onto the boxes (radius 0, height
  // −1); (0, 0, 0) when they hold no tris. No walk boxes or scene → nil (see
  // formats/telltale/engine-api/walking.md, "Click position").
  b('WalkBoxesGetClickPos', (L) {
    final n = L.getTop();
    final GameScene? scene;
    String? wbName;
    if (n == 2) {
      scene = L.arg(2) is String
          ? s.scenes.scene(L.arg(2) as String)
          : ctx.toScene(L.arg(2));
      wbName = scene == null ? null : _sceneBoxes(s, scene);
    } else {
      scene = s.scenes.bottomScene;
      wbName = n == 1
          ? (o.handleOf(L.arg(1))?.file ?? L.toStr(1))
          : scene == null
          ? null
          : _sceneBoxes(s, scene);
    }
    L.setTop(0);
    final wb = wbName == null ? null : s.walkBoxesNamed(wbName);
    if (wb == null || scene == null) {
      L.push(null);
      return 1;
    }
    final cam = scene.camera;
    if (cam == null) return pushVec(L, Vec.zero);
    final w = s.display.renderWidth, h = s.display.renderHeight;
    final px = (s.controls.cursor.x * w).truncate().clamp(0, w);
    final py = (s.controls.cursor.y * h).truncate().clamp(0, h);
    final (cp, cq) = cam.world;
    final dir = cq
        .rotate(Vec(w / 2 - px, h / 2 - py, screenFocal(s, cam)))
        .normalized();
    return pushVec(L, wb.ray(cp, dir)?.$2 ?? Vec.zero);
  });

  // CameraGetWorldPosFromLogicalScreenPos(cam, pos, depth): depth (arg 3) raised to the near clip when below it, then
  // the camera-space point `(depth/f)·(W/2 − W·x, H/2 − H·y)`, depth placed
  // in the world. No agent or no Camera → (0, 0, 0).
  b('CameraGetWorldPosFromLogicalScreenPos', (L) {
    final cam = ctx.toAgent(L.arg(1));
    final (x, y) = vector2(L.arg(2));
    var depth = f32(L.toNumber(3) ?? 0);
    L.setTop(0);
    if (cam == null || !cam.isCamera) return pushVec(L, Vec.zero);
    final near = s.propsOf(cam).get(symbolOfLua('Clip Plane - Near'))?.value;
    if (near is num && !(f32(depth - near.toDouble()) >= 0)) {
      depth = f32(near.toDouble());
    }
    final w = s.display.renderWidth.toDouble(),
        h = s.display.renderHeight.toDouble();
    final k = f32(depth / f32(screenFocal(s, cam)));
    final v = Vec(
      f32(k * f32(f32(-w * f32(x)) + w / 2)),
      f32(k * f32(f32(-h * f32(y)) + h / 2)),
      depth,
    );
    final (cp, cq) = cam.world;
    return pushVec(L, cp + cq.rotate(v));
  });
}

/// The scene's walk boxes (its scene agent's "Walk Boxes").
String? _sceneBoxes(GameSession s, GameScene scene) {
  final v = s.agentProps(scene.name).get(symbolOfLua('Walk Boxes'))?.value;
  final name = switch (v) {
    {'file': final String f} => f,
    final String f => f,
    _ => null,
  };
  return name;
}
