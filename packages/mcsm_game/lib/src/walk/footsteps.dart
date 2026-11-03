// Footsteps2: the engine module that plays a character's footsteps from its
// feet (see formats/telltale/sound-runtime.md, "Footsteps (Footsteps2)").
// Made at agent setup for agents whose props inherit module_footsteps2.prop
// (AgentModules_Setup, just before the WalkAnimator); a Periodic, so it
// updates in the frame's Periodic step, newest first.
import 'package:mcsm_runtime/mcsm_runtime.dart' show FootstepSound;
import 'package:mcsm_snap/mcsm_snap.dart';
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

  /// S2: the foot's height and world position in the last frame's pose,
  /// which Minecraft2.exe's monitor reads (null before the first frame).
  double? lastH;
  Vec? lastP;
}

/// One agent's Footsteps2 (an object of 0x90 bytes).
class Footsteps2 {
  Footsteps2(this.session, this.agent);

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
    final s2 = session.runtime.engine.minecraft2;
    w.str(_nodesKey);
    w.list(_feet, (f) {
      w.str(f.node);
      w.boolean(f.down);
      if (s2) {
        w.f64OrNull(f.lastH);
        final p = f.lastP;
        w.boolean(p != null);
        if (p != null) {
          w
            ..f64(p.x)
            ..f64(p.y)
            ..f64(p.z);
        }
      }
    });
  }

  void snapRead(SnapReader r) {
    final s2 = session.runtime.engine.minecraft2;
    _nodesKey = r.str();
    r.listInto(_feet, () {
      final f = _Foot(r.str())..down = r.boolean();
      if (s2) {
        f.lastH = r.f64OrNull();
        if (r.boolean()) f.lastP = Vec(r.f64(), r.f64(), r.f64());
      }
      return f;
    });
  }

  /// The Foot Nodes value the monitors were built from.
  String _nodesKey = '';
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
    if (!agent.alive) return false;
    _syncFeet();
    if (_feet.isEmpty) return true;
    // Nothing while the frame's dt × the agent's scene time scale
    // (agent +0x54 → +0x20) is below 1e-6 (a paused scene).
    if (session.dt * agent.scene.timeScale < 1e-6) return true;
    final minH = _float(_minHeight, 0.05), maxH = _float(_maxHeight, 0.075);
    // Minecraft2.exe's monitor reads the foot node's world transform without
    // mixing the skeleton first, so it sees the pose drawn last frame
    // (formats/s2/sound-frame.md, "Footsteps").
    final s2 = session.runtime.engine.minecraft2;
    for (final f in _feet) {
      // The foot's height in the agent's frame: its world position taken
      // into the agent node's world transform, i.e. the joint's
      // position under the agent root, from the last drawn pose.
      final m = session.runtime.world.jointLocal(agent.name, f.node);
      if (m == null) continue;
      var h = m.getTranslation().y;
      Vec? at;
      if (s2) {
        final now = h, p = _footWorld(m);
        final last = f.lastH;
        at = f.lastP;
        f
          ..lastH = now
          ..lastP = p;
        if (last == null) continue;
        h = last;
      }
      if (f.down) {
        if (h > maxH) f.down = false;
      } else if (minH > h) {
        f.down = true;
        _play(f, at ?? _footWorld(m));
      }
    }
    return true;
  }

  /// A foot joint's world position (its agent-local transform [m] under the
  /// agent node).
  Vec _footWorld(Matrix4 m) {
    final t = m.getTranslation();
    final (rp, rq) = agent.world;
    return rp + rq.rotate(Vec(t.x, t.y, t.z));
  }

  /// Foot Nodes' key callback: the monitors are rebuilt, each down, for the
  /// nodes the agent has.
  void _syncFeet() {
    final v = _get(_footNodes);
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
