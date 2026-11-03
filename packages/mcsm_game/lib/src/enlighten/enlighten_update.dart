// The S2 session's Enlighten update (formats/s2/enlighten.md "Where it
// runs"): Minecraft2.exe runs it in each drawn scene's render build, at the
// end of the main thread's frame, only for a scene whose `.enl` loaded and
// while render feature 11 (Enlighten) is enabled; it gathers the lights and
// starts the jobs, which run on the job threads while the frame goes on.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import '../scenes/scenes.dart';
import '../session/session.dart';
import 'enlighten_lights.dart';

final _updates = Expando<EnlightenUpdate>('enlighten');

/// [s]'s Enlighten update, made on first use.
EnlightenUpdate enlightenOf(GameSession s) =>
    _updates[s] ??= EnlightenUpdate(s);

/// A scene with Enlighten data and its solver.
class EnlightenLive {
  EnlightenLive(this.scene, this.solver);
  final GameScene scene;
  final EnlightenScene solver;
}

class EnlightenUpdate {
  EnlightenUpdate(this.session);

  final GameSession session;

  /// Worker threads per scene's jobs: two or more keep the biggest scene's
  /// update within its 4 ms budget (docs/areas/s2.md).
  static int threads = 2;

  /// Render feature 11's disabled bit (`RenderEnlighten(false)`): the
  /// update is skipped, so the solve stops where it was.
  bool disabled = false;

  /// `RenderEnlightenTexture` and `RenderLightmaps` write flags no code
  /// reads (formats/s2/enlighten.md "Shader and Lua side"); kept for Lua.
  bool textureFlag = true, lightmapsFlag = true;

  final _live = <GameScene, EnlightenLive>{};
  final _none = <String>{};
  final _gone = <GameScene>[];

  /// Restored solver states for scenes whose solver isn't open yet, by
  /// lower-cased scene name.
  final _pending = <String, Uint8List>{};

  /// The scenes with Enlighten data now open, in open order.
  Iterable<EnlightenLive> get live => _live.values;

  /// [scene]'s solver, if it has Enlighten data and is open.
  EnlightenScene? solverOf(GameScene scene) => _live[scene]?.solver;

  /// The frame's Enlighten step, at the end of the session's render step:
  /// each drawn scene with Enlighten data waits for its last frame, gathers
  /// its lights and starts the next frame's jobs.
  void update() {
    _sync();
    if (disabled) return;
    for (final l in _live.values) {
      if (!l.scene.active || l.scene.hidden) continue;
      final s = l.solver
        ..wait()
        ..clearLights();
      gatherEnlightenLights(session, l.scene, s);
      s
        ..commitLights()
        ..begin();
    }
  }

  /// Opens a solver for each newly open scene the slice has Enlighten data
  /// for, as the exe loads `<scene>.enl` with the scene; drops closed ones.
  void _sync() {
    for (final sc in _live.keys) {
      if (!session.scenes.scenes.contains(sc)) _gone.add(sc);
    }
    for (final sc in _gone) {
      _live.remove(sc)!.solver.dispose();
    }
    _gone.clear();
    for (final sc in session.scenes.scenes) {
      if (_live.containsKey(sc) || _none.contains(sc.nameLower)) continue;
      final stem = sc.name.endsWith('.scene')
          ? sc.name.substring(0, sc.name.length - 6)
          : sc.name;
      final dir = '${session.slice.root}/enlighten/$stem';
      final s = File('$dir/manifest.json').existsSync()
          ? EnlightenScene.open(dir, threads: threads)
          : null;
      if (s == null) {
        _none.add(sc.nameLower);
      } else {
        if (_pending.remove(sc.nameLower) case final b?) s.loadState(b);
        _live[sc] = EnlightenLive(sc, s);
      }
    }
  }

  /// [scene]'s output texture of system [system] for the frame just drawn
  /// (both slices, RGBA8), after its jobs finished; null without data.
  Uint8List? output(GameScene scene, int system) {
    final s = _live[scene]?.solver;
    if (s == null) return null;
    s.wait();
    return s.output(system);
  }

  /// A snapshot of the update between frames: the switches and each open
  /// scene's solver state (each system's bounce, input lighting and last
  /// output: formats/s2/enlighten.md "The per-frame maths"), so a restored
  /// session's next frames are the bits the original's were.
  void snapWrite(SnapWriter w) {
    w
      ..boolean(disabled)
      ..boolean(textureFlag)
      ..boolean(lightmapsFlag)
      ..int_(_live.length + _pending.length);
    for (final l in _live.values) {
      w
        ..str(l.scene.nameLower)
        ..bytes(l.solver.saveState());
    }
    // States restored for scenes whose solver hasn't opened yet (a session
    // snapshotted again before its first frame writes what it read).
    for (final MapEntry(:key, :value) in _pending.entries) {
      w
        ..str(key)
        ..bytes(value);
    }
  }

  void snapRead(SnapReader r) {
    disabled = r.boolean();
    textureFlag = r.boolean();
    lightmapsFlag = r.boolean();
    _pending.clear();
    for (var n = r.int_(); n > 0; n--) {
      final name = r.str();
      final b = r.bytes();
      final live = _live.values.where((l) => l.scene.nameLower == name);
      if (live.isEmpty) {
        _pending[name] = b;
      } else {
        live.first.solver.loadState(b);
      }
    }
  }

  /// Ends every solver (the session is going).
  void dispose() {
    for (final l in _live.values) {
      l.solver.dispose();
    }
    _live.clear();
  }
}
