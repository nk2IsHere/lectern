// Footsteps2: the engine module that plays a character's footsteps from its
// feet (docs/formats/audio.md "Footsteps"). Made at agent setup for agents
// whose props inherit module_footsteps2.prop (0x805810, AgentModules_Setup
// 0x56ea89, just before the WalkAnimator); a Periodic, so it updates in the
// frame's Periodic step, newest first (Update 0x804fb0).
import 'package:mcsm_runtime/mcsm_runtime.dart' show FootstepSound;
import 'package:mcsm_snap/mcsm_snap.dart';

import '../lua/objects.dart' show hex64, symbolOfLua;
import '../scenes/scenes.dart';
import '../session/session.dart';
import '../util/math3d.dart' show Vec;

/// One foot (0x804b10's monitor: the foot node and whether it is down).
class _Foot {
  _Foot(this.node);

  /// The foot node's Symbol (a skeleton joint of the agent).
  final String node;

  /// A new monitor starts down (0x8050fd), so a foot first has to rise
  /// above the max height.
  bool down = true;
}

/// One agent's Footsteps2 (object of 0x90 bytes, ctor 0x8051f0).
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
    w.str(_nodesKey);
    w.list(_feet, (f) {
      w.str(f.node);
      w.boolean(f.down);
    });
  }

  void snapRead(SnapReader r) {
    _nodesKey = r.str();
    r.listInto(_feet, () => _Foot(r.str())..down = r.boolean());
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

  /// The Periodic update (0x804fb0: each monitor, 0x804b10). False once the
  /// agent is gone (the module goes with it).
  bool update() {
    if (!agent.alive) return false;
    _syncFeet();
    if (_feet.isEmpty) return true;
    // 0x804b4b: nothing while the frame's dt × the agent's scene time scale
    // (agent +0x54 → +0x20) is below 1e-6 (a paused scene).
    if (session.dt * agent.scene.timeScale < 1e-6) return true;
    final minH = _float(_minHeight, 0.05), maxH = _float(_maxHeight, 0.075);
    for (final f in _feet) {
      // The foot's height in the agent's frame: its world position taken
      // into the agent node's world transform (0x4ebdf0), i.e. the joint's
      // position under the agent root, from the last drawn pose.
      final m = session.runtime.world.jointLocal(agent.name, f.node);
      if (m == null) continue;
      final h = m.getTranslation().y;
      if (f.down) {
        if (h > maxH) f.down = false;
      } else if (minH > h) {
        f.down = true;
        _play(f);
      }
    }
    return true;
  }

  /// Foot Nodes' key callback (0x804fe0): the monitors are rebuilt, each
  /// down, for the nodes the agent has (0x4eeed0).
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

  /// The footstep material under the agent (0x804940): the scene's
  /// `Footstep Walk Boxes` (scene +0x138, 0x805bd0); when the nearest-point
  /// query from the agent's world position (0x4eba70; 0x6c50b0 with radius
  /// 0.1 and height −1) lands exactly on a tri, the material of the tri
  /// FindTri (0x6c56a0) gives there; else 1 (the default).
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

  /// 0x804940 → 0x8046a0: the selected bank when the bank map has it, else
  /// the default bank; with a material other than 1 the bank's `mMaterialMap`
  /// entry for it, else (material 1, or none in the map) the bank's own
  /// event. Ep105–108 scenes carry footstep walk boxes and banks with
  /// material entries (Ep107's lab: glass, material 17 → `fs_glass_Jesse`).
  void _play(_Foot f) {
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
    final m = session.runtime.world.jointLocal(agent.name, f.node);
    if (m == null) return;
    final t = m.getTranslation();
    final (rp, rq) = agent.world;
    final p = rp + rq.rotate(Vec(t.x, t.y, t.z));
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
