// Footsteps2: the engine module that plays a character's footsteps from its
// feet (see formats/telltale/sound-runtime.md, "Footsteps (Footsteps2)").
// Made at agent setup for agents whose props inherit module_footsteps2.prop
// (AgentModules_Setup, just before the WalkAnimator); a Periodic, so it
// updates in the frame's Periodic step, newest first.
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart' show FootstepSound;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart' show Matrix4;

import '../lua/objects.dart' show hex64, symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart' show Vec;

/// One foot (a monitor: the foot node and whether it is down).
class _Foot {
  _Foot(this.node);

  /// The foot node's Symbol (a skeleton joint of the agent).
  final String node;

  /// A new monitor starts down, so a foot first has to rise
  /// above the max height.
  bool down = true;

  /// With [EngineRules.skeletonsMixWhenDrawn]: the foot node as it stands, its height and position in the
  /// agent's frame, which Minecraft2.exe's monitor reads: the pose of the
  /// last frame whose render step mixed the skeleton (none before one).
  /// Plain doubles, written in place (perf: a vector and boxed heights per
  /// foot a frame).
  bool hasNode = false;
  double nodeH = 0;
  final nodeT = Float64List(3);

  /// With [EngineRules.skeletonsMixWhenDrawn]: this frame's pose of the foot, which reaches the node if the
  /// render step mixes the skeleton.
  bool hasPend = false;
  double pendH = 0;
  final pendT = Float64List(3);
}

/// One agent's Footsteps2 (an object of 0x90 bytes).
class Footsteps2 {
  Footsteps2(this.session, this.agent) {
    agent.footsteps = this;
  }

  final GameSession session;
  final GameAgent agent;

  static final _minHeight = symbolOfLua('Footsteps2 - Min Height');
  static final _maxHeight = symbolOfLua('Footsteps2 - Max Height');
  static final _volume = symbolOfLua('Footsteps2 - Volume');
  static final _selected = symbolOfLua('Footsteps2 - Selected Footstep Bank');
  static final _footNodes = symbolOfLua('Footsteps2 - Foot Nodes');
  static final _defaultBank = symbolOfLua('Footsteps2 - Default Footstep Bank');
  static final _banks = symbolOfLua('Footsteps2 - Footstep Banks');

  /// A snapshot of the monitors.
  void snapWrite(SnapWriter w) {
    final lazy = session.runtime.engine.rules.skeletonsMixWhenDrawn;
    w.str(_nodesKey);
    void put(bool has, double h, Float64List t) {
      w
        ..f64OrNull(has ? h : null)
        ..boolean(has);
      if (has) {
        w
          ..f64(t[0])
          ..f64(t[1])
          ..f64(t[2]);
      }
    }

    w.list(_feet, (f) {
      w.str(f.node);
      w.boolean(f.down);
      if (lazy) {
        put(f.hasNode, f.nodeH, f.nodeT);
        put(f.hasPend, f.pendH, f.pendT);
      }
    });
  }

  void snapRead(SnapReader r) {
    final lazy = session.runtime.engine.rules.skeletonsMixWhenDrawn;
    _nodesKey = r.str();
    _nodesValue = _unset;
    // Height, then position: both or neither (update writes them together).
    bool take(void Function(double h) height, Float64List t) {
      final h = r.f64OrNull();
      final has = r.boolean();
      if (has) {
        t
          ..[0] = r.f64()
          ..[1] = r.f64()
          ..[2] = r.f64();
      }
      if (h != null) height(h);
      return has && h != null;
    }

    r.listInto(_feet, () {
      final f = _Foot(r.str())..down = r.boolean();
      if (lazy) {
        f.hasNode = take((h) => f.nodeH = h, f.nodeT);
        f.hasPend = take((h) => f.pendH = h, f.pendT);
      }
      return f;
    });
  }

  /// The Foot Nodes value the monitors were built from.
  String _nodesKey = '';

  /// The value object [_nodesKey] was last checked against ([_unset]:
  /// none since a snapshot was read).
  Object? _nodesValue = _unset;
  static final _unset = Object();
  final _feet = <_Foot>[];

  Object? _get(int key) => session.propsOf(agent).get(key)?.value;

  double _float(int key, double fallback) => switch (_get(key)) {
    final num n => n.toDouble(),
    _ => fallback,
  };

  /// A Symbol value as 16 hex digits ('' for none).
  static String _sym(Object? v) => switch (v) {
    {r'$sym': final String h} => h,
    final String s when s.isEmpty => '',
    final String s when RegExp(r'^[0-9a-f]{16}$').hasMatch(s) => s,
    final String s => hex64(symbolOfLua(s)),
    final int i => hex64(i),
    _ => '',
  };

  /// The Periodic update: each monitor. False once the agent is gone (the
  /// module goes with it).
  bool update() {
    if (!agent.alive) {
      // The agent's link ends with the periodic. A snapshot holds neither.
      if (identical(agent.footsteps, this)) agent.footsteps = null;
      return false;
    }
    _syncFeet();
    if (_feet.isEmpty) return true;
    // Nothing while the frame's dt × the agent's scene time scale
    // (agent +0x54 → +0x20) is below 1e-6 (a paused scene).
    if (session.dt * agent.scene.timeScale < 1e-6) return true;
    final minH = _float(_minHeight, 0.05), maxH = _float(_maxHeight, 0.075);
    // Minecraft2.exe's monitor reads the foot node's world transform without
    // mixing the skeleton first, so it sees the pose of the last render step
    // that mixed it: last frame's for a drawn agent, an older one for an
    // agent off screen (formats/s2/sound-frame.md, "Footsteps";
    // formats/s2/frame.md "Skeletons mix only for drawn agents").
    // The world keeps one pose per name, the agent the name finds: another
    // open scene's agent of that name (the montage's hidden Petra beside
    // the Control Center's) is never mixed under its own skeleton, so its
    // feet stay where they are in Minecraft2.exe and it steps nothing.
    final lazy = session.runtime.engine.rules.skeletonsMixWhenDrawn;
    final mixed =
        !lazy ||
        (identical(session.scenes.findAgent(agent.name), agent) &&
            session.skeletonMixed(agent.name));
    for (final f in _feet) {
      // The foot's height in the agent's frame: its world position taken
      // into the agent node's world transform, i.e. the joint's
      // position under the agent root.
      // Into scratch, its translation read from storage, and the step's
      // world point made only when a step plays (perf: a matrix, vectors
      // and the agent's world per foot a frame).
      final m = session.runtime.world.jointLocal(
        agent.name,
        f.node,
        into: _joint,
      );
      if (m == null) continue;
      final st = m.storage;
      final tx = st[12], ty = st[13], tz = st[14];
      var h = ty;
      var lx = tx, ly = ty, lz = tz;
      if (lazy) {
        if (mixed && f.hasPend) {
          f
            ..hasNode = true
            ..nodeH = f.pendH
            ..nodeT.setAll(0, f.pendT);
        }
        f
          ..hasPend = true
          ..pendH = h;
        f.pendT
          ..[0] = tx
          ..[1] = ty
          ..[2] = tz;
        if (!f.hasNode) continue;
        h = f.nodeH;
        final t = f.nodeT;
        lx = t[0];
        ly = t[1];
        lz = t[2];
      }
      if (f.down) {
        if (h > maxH) f.down = false;
      } else if (minH > h) {
        f.down = true;
        // The node hangs under the agent's root node, which this frame's
        // Movers already placed.
        final (rp, rq) = agent.world;
        _play(f, rp + rq.rotate(Vec(lx, ly, lz)));
      }
    }
    return true;
  }

  /// The render step mixed the skeleton after [update] read its held nodes
  /// ([EngineRules.skeletonsMixWhenDrawn]): the pending pose is the mixed
  /// one, which the nodes now hold.
  void repend() {
    for (final f in _feet) {
      final m = session.runtime.world.jointLocal(
        agent.name,
        f.node,
        into: _joint,
      );
      if (m == null || !f.hasPend) continue;
      final st = m.storage;
      f.pendH = st[13];
      f.pendT
        ..[0] = st[12]
        ..[1] = st[13]
        ..[2] = st[14];
    }
  }

  /// A foot joint's agent-local transform, written each frame.
  static final _joint = Matrix4.zero();

  /// Foot Nodes' key callback: the monitors are rebuilt, each down, for the
  /// nodes the agent has.
  void _syncFeet() {
    final v = _get(_footNodes);
    // The same value object as last frame: the same nodes (perf: a list
    // and a joined key a frame).
    if (identical(v, _nodesValue)) return;
    _nodesValue = v;
    final nodes = [for (final e in (v is List ? v : const [])) _sym(e)];
    final key = nodes.join(',');
    if (key == _nodesKey) return;
    _nodesKey = key;
    _feet.clear();
    for (final n in nodes) {
      if (n.isEmpty) continue;
      if (session.runtime.world.jointLocal(agent.name, n) == null) continue;
      _feet.add(_Foot(n));
    }
  }

  /// The footstep material under the agent: the scene's `Footstep Walk
  /// Boxes` (scene +0x138); when the nearest-point query from the agent's
  /// world position (radius 0.1, height −1) lands exactly on a tri, the
  /// material of the tri FindTri gives there; else 1 (the default).
  int _material() {
    final name = GameSession.handleFile(
      session.agentProps(agent.scene.name).get(_footstepBoxes)?.value,
    );
    final wb = name == null ? null : session.walkBoxesNamed(name);
    if (wb == null) return 1;
    final (exact, q) = wb.nearest(agent.world.$1, 0.1);
    if (!exact) return 1;
    final i = wb.findTri(q);
    return i < 0 ? 1 : wb.triMaterial(i);
  }

  static final _footstepBoxes = symbolOfLua('Footstep Walk Boxes');

  /// The selected bank when the bank map has it, else the default bank;
  /// with a material other than 1 the bank's `mMaterialMap` entry for it,
  /// else (material 1, or none in the map) the bank's own event. Ep105–108 scenes carry footstep walk boxes and banks with
  /// material entries (Ep107's lab: glass, material 17 → `fs_glass_Jesse`).
  void _play(_Foot f, Vec p) {
    final selected = _sym(_get(_selected));
    Object? bank;
    if (selected.isNotEmpty) {
      final map = _get(_banks);
      final entries = map is Map ? map[r'$map'] : null;
      for (final e in (entries is List ? entries : const [])) {
        if (e is List && e.length == 2 && _sym(e[0]) == selected) {
          bank = e[1];
          break;
        }
      }
    }
    bank ??= _get(_defaultBank);
    String eventOf(Object? name) => switch (name) {
      {'Baseclass_SoundEventNameBase': {'mEventGuid': final Object g}} => _sym(
        g,
      ),
      _ => '',
    };
    var event = '';
    final material = _material();
    if (material != 1 && bank is Map) {
      final map = bank['mMaterialMap'];
      final entries = map is Map ? map[r'$map'] : null;
      for (final e in (entries is List ? entries : const [])) {
        if (e is List &&
            e.length == 2 &&
            e[0] is Map &&
            (e[0] as Map)['mVal'] == material) {
          event = eventOf(e[1]);
          break;
        }
      }
    }
    if (event.isEmpty && bank is Map) event = eventOf(bank['mEventName']);
    if (event.isEmpty || event == '0000000000000000') return;
    final volume = _float(_volume, 1);
    session.runtime.footsteps.add(
      FootstepSound(agent.name, agent.scene.name, event, [
        p.x,
        p.y,
        p.z,
      ], volume),
    );
    session.runtime.log.add(session.runtime.time, 'footstep', {
      'agent': agent.name,
      'event': session.slice.eventPath(event) ?? event,
      'node': f.node,
      'volume': volume,
    });
  }
}
