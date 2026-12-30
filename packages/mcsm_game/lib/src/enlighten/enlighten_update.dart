// The S2 session's Enlighten update (formats/s2/enlighten.md "Where it
// runs"): Minecraft2.exe runs it in each drawn scene's render build, at the
// end of the main thread's frame, only for a scene whose `.enl` loaded and
// while render feature 11 (Enlighten) is enabled; it gathers the lights and
// starts the jobs, which run on the job threads while the frame goes on.
import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_look/mcsm_look.dart'
    show EnlightenDusterRequest, EnlightenMap;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../persist/recording.dart' show HostChange;
import '../scenes/scenes.dart';
import '../session/session.dart';
import 'enlighten_dusters.dart';
import 'enlighten_lights.dart';
import 'enlighten_materials.dart';
import 'enlighten_probes.dart';

final _updates = Expando<EnlightenUpdate>('enlighten');

/// [s]'s Enlighten update, made on first use.
EnlightenUpdate enlightenOf(GameSession s) => _updates[s] ?? _newUpdate(s);

// alloc-cold: once per session
EnlightenUpdate _newUpdate(GameSession s) => _updates[s] = EnlightenUpdate(s);

/// Ends [s]'s Enlighten solvers and their worker threads, if it has any. The
/// session must not step again.
void disposeEnlighten(GameSession s) {
  _updates[s]?.dispose();
  _updates[s] = null;
}

final _enlightenData = symbolOfLua('Render Scene Enlighten Data');

/// A scene with Enlighten data and its solver.
class EnlightenLive {
  EnlightenLive(this.scene, this.solver, this.materials, this.dusters);
  final GameScene scene;
  final EnlightenScene solver;
  final EnlightenMaterials materials;

  /// The duster pass's requests and results (the renderer's side of it).
  final EnlightenDusters dusters;

  /// The probe-lit agents' lookups, by name ([EnlightenUpdate.probeSH]).
  final probes = <String, EnlightenProbeLit>{};

  /// The probe file's SH set for the light quality level, when the slice
  /// has it (`probeMesh.sh` in the manifest).
  ProbeFileSet? probeFile;

  /// The scene's probe-lit agents (`Render Scene Enlighten Data` mFlags bit
  /// 0), and the agent count they were found among.
  List<GameAgent> probeLit = const [];
  int probeLitOf = -1;

  void dispose() {
    solver.dispose();
    for (final p in probes.values) {
      p.dispose();
    }
  }

  /// The lights' duster requests, kept by name, and this update's due ones
  /// ([EnlightenUpdate.dusterRequests]).
  final requests = <String, EnlightenDusterRequest>{};
  final due = <EnlightenDusterRequest>[];

  /// Each system's input points for the duster pass, read once.
  // alloc-cold: once per scene with a duster pass due
  late final List<Float32List> dusterPoints = [
    for (var i = 0; i < solver.systems.length; i++) solver.dusterPoints(i),
  ];

  /// Each system's map for the renderer ([EnlightenUpdate.maps]), changed
  /// in place each frame.
  late final List<EnlightenMap> maps = [
    for (final s in solver.systems)
      EnlightenMap(_hex16(s.name), s.width, s.height, Uint8List(0)),
  ];

  /// The solver's frame count at the last [EnlightenUpdate.maps], −1 for
  /// none since the scene's open or a snapshot's restore.
  int mapsAt = -1;
}

/// The last version given to an Enlighten map whose bytes changed.
int _mapVersions = 0;

/// A Symbol as the scene keys write it: 16 lower-case hex digits.
String _hex16(int v) =>
    (v >>> 32).toRadixString(16).padLeft(8, '0') +
    (v & 0xffffffff).toRadixString(16).padLeft(8, '0');

class EnlightenUpdate {
  EnlightenUpdate(this.session);

  final GameSession session;

  /// Worker threads per scene's jobs: two or more keep the biggest scene's
  /// update within its 4 ms budget (docs/areas/s2.md).
  static int threads = 2;

  /// Render feature 11's disabled bit (`RenderEnlighten(false)`): the
  /// update is skipped, so the solve stops where it was.
  bool disabled = false;

  /// Whether the renderer drew [GameAgent]'s meshes this frame: a mesh's
  /// material instances queue their Enlighten values when it is drawn
  /// (formats/s2/enlighten.md "Materials"). The S2 bindings set it to the
  /// render step's view test; a slice without mesh bounds counts every
  /// shown agent as drawn from its scene's first frame.
  bool Function(GameAgent) drawn = _shown;

  static bool _shown(GameAgent a) => !a.hidden;

  /// `RenderEnlightenTexture` and `RenderLightmaps` write flags no code
  /// reads (formats/s2/enlighten.md "Shader and Lua side"); kept for Lua.
  bool textureFlag = true, lightmapsFlag = true;

  final _live = <GameScene, EnlightenLive>{};
  final _none = <String>{};
  final _gone = <GameScene>[];

  /// Restored states (solver bytes, material table state) for scenes whose
  /// solver isn't open yet, by lower-cased scene name.
  final _pending =
      <
        String,
        (
          String,
          Uint8List,
          EnlightenMaterials,
          EnlightenDusters,
          Map<String, EnlightenProbeLit>,
        )
      >{};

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
      l.materials.flush(s);
      l.dusters
        ..watch(session, l.scene)
        ..committed.clear();
      gatherEnlightenLights(session, l.scene, s, l.dusters.committed);
      s.commitLights();
      l.dusters.update(s);
      s.begin();
      // The frame's draws come after its Enlighten update and queue their
      // material changes for the next one ([ORACLE2 adv_rivalTown]).
      l.materials.queue(session, l.scene, drawn);
    }
  }

  /// Opens a solver for each newly open scene the slice has Enlighten data
  /// for, as the exe loads `<scene>.enl` with the scene; drops closed ones.
  void _sync() {
    // The scene manager holds every scene of the slice from its start: once
    // each has a solver or none, nothing opens or closes until a snapshot's
    // read or the end.
    if (_synced) return;
    for (final sc in _live.keys) {
      if (!session.scenes.scenes.contains(sc)) _gone.add(sc);
    }
    for (final sc in _gone) {
      _live.remove(sc)!.dispose();
    }
    _gone.clear();
    for (final sc in session.scenes.scenes) {
      if (_live.containsKey(sc) || _none.contains(sc.nameLower)) continue;
      final manifest = _manifest(sc.name);
      final s = manifest != null
          ? EnlightenScene.open(manifest, threads: threads)
          : null;
      if (s == null) {
        _none.add(sc.nameLower);
      } else {
        var m = EnlightenMaterials.load(manifest);
        var d = EnlightenDusters();
        final restored = _pending.remove(sc.nameLower);
        if (restored case (_, final b, final pm, final pd, _)?) {
          s.loadState(b);
          m = pm;
          d = pd;
        }
        final l = _live[sc] = EnlightenLive(sc, s, m, d)
          ..probeFile = _probeFile(manifest!);
        if (restored != null) l.probes.addAll(restored.$5);
      }
    }
    _synced = true;
  }

  bool _synced = false;

  /// The scene's probe file SH set for the light quality level, from the
  /// manifest's `probeMesh` (null: none sliced).
  // alloc-cold: once per scene open
  static ProbeFileSet? _probeFile(GameFile manifest) {
    try {
      final m = jsonDecode(manifest.readAsString()) as Map<String, Object?>;
      final mesh = m['probeMesh'] as Map<String, Object?>?;
      final sh = mesh?['sh'] as List?;
      final name = sh == null || sh.length <= enlightenLightQuality
          ? null
          : sh[enlightenLightQuality] as String?;
      if (name == null) return null;
      final b = manifest.sibling(name)!.bytes();
      return (
        sh: b.buffer.asInt16List(b.offsetInBytes, b.length ~/ 2),
        tetrahedra: mesh!['tetrahedra'] as int,
      );
    } on Object {
      return null;
    }
  }

  /// The manifest of a scene's Enlighten data in the slice
  /// (`enlighten/<stem>/manifest.json`), or null.
  GameFile? _manifest(String scene) {
    final stem = scene.endsWith('.scene')
        ? scene.substring(0, scene.length - 6)
        : scene;
    return sliceGameFile(session.slice.root, 'enlighten/$stem/manifest.json');
  }

  /// [scene]'s systems with this frame's solve, for the renderer
  /// (formats/s2/enlighten.md "The renderer's contract"): each map's texels
  /// are a view of the solver's output, valid until the frame after the
  /// next begins. Empty without Enlighten data or while it is off: with
  /// render feature 11 disabled the exe's draws bind no map
  /// (formats/s2/enlighten.md "Mesh draws").
  List<EnlightenMap> maps(GameScene scene) {
    if (disabled) return const [];
    final l = _live[scene];
    if (l == null) return const [];
    final s = l.solver..wait();
    final out = l.maps;
    // A map keeps its version while the solver ran no frame since the last
    // call, or one frame whose output is the bytes of the frame before.
    final frames = s.frames, at = l.mapsAt;
    l.mapsAt = frames;
    for (var i = 0; i < out.length; i++) {
      final m = out[i]..texels = s.output(i);
      final same =
          at >= 0 &&
          m.version >= 0 &&
          (frames == at || (frames == at + 1 && s.outputSame(i)));
      if (!same) m.version = ++_mapVersions;
    }
    return out;
  }

  /// Probe-lit [agent]'s probe SH this frame, for the renderer
  /// (enlighten_probes.dart: the probe file's, then Enlighten's, which is
  /// zero while Enlighten is off); null when the scene has no probes or the
  /// agent's sample point is unknown.
  Float32List? probeSH(GameScene scene, String agent) {
    final l = _live[scene];
    final drawn = session.drawnAgents;
    if (l == null || drawn == null || !l.solver.hasProbes) return null;
    l.solver.wait();
    return probeShOf(
      l.solver,
      l.probes,
      drawn,
      agent,
      session.frame,
      file: l.probeFile,
      enlighten: !disabled,
    );
  }

  /// [scene]'s probe-lit agents' SH this frame for the draw answers, by
  /// entry index: the shown ones [drawn] says are drawn (their draws look
  /// the probes up), each a copy.
  Map<int, Float32List> probeSHs(
    GameScene scene,
    bool Function(String agent) drawn,
  ) {
    final l = _live[scene];
    if (l == null || !l.solver.hasProbes) return const {};
    if (l.probeLitOf != scene.agents.length) _findProbeLit(l, scene);
    Map<int, Float32List>? out;
    for (final a in l.probeLit) {
      if (!a.alive || a.hidden || !drawn(a.data.name)) continue;
      final sh = probeSH(scene, a.data.name);
      if (sh == null) continue;
      // alloc: the draw answers' copies, a few probe-lit agents a frame
      (out ??= {})[a.data.index] = Float32List.fromList(sh);
    }
    return out ?? const {};
  }

  // alloc-cold: once per scene and agent count
  void _findProbeLit(EnlightenLive l, GameScene scene) => l
    ..probeLitOf = scene.agents.length
    ..probeLit = [
      for (final a in scene.agents)
        if (_probeLit(a)) a,
    ];

  /// The property as the session has it. A script that makes an agent can set it
  /// in the same frame.
  bool _probeLit(GameAgent a) =>
      switch (session.propsOf(a).get(_enlightenData)?.value) {
        {'mFlags': final num f} => f.toInt() & 1 != 0,
        _ => false,
      };

  /// [scene]'s lights whose duster pass is due this update, for the
  /// renderer: those with per-light shadows (`EnvLight - Shadow Type` 2), the
  /// only ones a frame gives a moment-map layer; each stays due until its
  /// result comes back ([deliverDust]). Empty while Enlighten is off.
  List<EnlightenDusterRequest> dusterRequests(GameScene scene) {
    final l = _live[scene];
    if (l == null || disabled) return const [];
    if (!l.dusters.anyDue) return const [];
    final d = l.dusters, out = l.due..clear();
    for (var j = 0; j < d.committed.length; j++) {
      final a = d.committed[j];
      if (!d.isDue(a.data.name) || !_perLightShadow(a)) continue;
      out.add(
        (l.requests[a.data.name] ?? _newRequest(l, scene, a))..at = d.frame - 1,
      );
    }
    return out;
  }

  // alloc-cold: once per light whose duster pass comes due
  EnlightenDusterRequest _newRequest(
    EnlightenLive l,
    GameScene scene,
    GameAgent a,
  ) => l.requests[a.data.name] = EnlightenDusterRequest(
    scene.name,
    a.data.name,
    0,
    l.dusterPoints,
  );

  bool _perLightShadow(GameAgent a) =>
      switch (session.propsOf(a).get(_shadowType)?.value) {
        {'mVal': final num n} => n.toInt() == 2,
        final num n => n.toInt() == 2,
        _ => false,
      };

  static final _shadowType = symbolOfLua('EnvLight - Shadow Type');

  /// The renderer's duster pass result for [light] in [scene]'s system
  /// [system], dispatched at update [at]: it lights the solve from update
  /// [at] + 3 on (EnlightenDusters).
  void deliverDust(
    String scene,
    String light,
    int system,
    Uint8List words,
    int at,
  ) {
    // A route keeps it (the replay gives these words, not its renderer's).
    if (session.onHostChange case final record?) {
      // alloc: a route's record of the result
      record(HostChange.dust(scene, light, system, words, at));
    }
    for (final l in _live.values) {
      if (l.scene.name != scene || system >= l.dusterPoints.length) continue;
      // The read-back's rows may pad it: one bit per input point.
      final need = 4 * ((l.dusterPoints[system].length ~/ 8 + 31) >> 5);
      if (words.length < need) continue;
      l.dusters.deliverNamed(
        light,
        system,
        words.length == need ? words : Uint8List.sublistView(words, 0, need),
        at,
      );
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
  /// scene's solver state (each system's bounce, input lighting, last
  /// output and dynamic materials: formats/s2/enlighten.md "The per-frame
  /// maths", "Materials") with what its material instances have queued and
  /// its duster requests and visibility and its probe-lit agents' lookups,
  /// so
  /// a restored session's next frames are the bits the original's were.
  void snapWrite(SnapWriter w) {
    w
      ..boolean(disabled)
      ..boolean(textureFlag)
      ..boolean(lightmapsFlag)
      ..int_(_live.length + _pending.length);
    for (final l in _live.values) {
      w
        ..str(l.scene.nameLower)
        ..str(l.scene.name)
        ..bytes(l.solver.saveState());
      l.materials.snapWrite(w);
      l.dusters.snapWrite(w);
      snapWriteProbes(w, l.probes);
    }
    // States restored for scenes whose solver hasn't opened yet (a session
    // snapshotted again before its first frame writes what it read).
    for (final MapEntry(:key, :value) in _pending.entries) {
      w
        ..str(key)
        ..str(value.$1)
        ..bytes(value.$2);
      value.$3.snapWrite(w);
      value.$4.snapWrite(w);
      snapWriteProbes(w, value.$5);
    }
  }

  void snapRead(SnapReader r) {
    disabled = r.boolean();
    textureFlag = r.boolean();
    lightmapsFlag = r.boolean();
    _synced = false;
    _pending.clear();
    for (var n = r.int_(); n > 0; n--) {
      final name = r.str();
      final scene = r.str();
      final b = r.bytes();
      final live = _live.values.where((l) => l.scene.nameLower == name);
      if (live.isEmpty) {
        final m = EnlightenMaterials.load(_manifest(scene))..snapRead(r);
        final d = EnlightenDusters()..snapRead(r);
        _pending[name] = (scene, b, m, d, snapReadProbes(r));
      } else {
        final l = live.first;
        l.solver.loadState(b);
        l.mapsAt = -1;
        l.materials.snapRead(r);
        l.dusters.snapRead(r);
        for (final p in l.probes.values) {
          p.dispose();
        }
        l.probes
          ..clear()
          ..addAll(snapReadProbes(r));
      }
    }
  }

  /// Ends every solver (the session is going).
  void dispose() {
    for (final l in _live.values) {
      l.dispose();
    }
    _live.clear();
    _synced = false;
    for (final (_, _, _, _, probes) in _pending.values) {
      for (final p in probes.values) {
        p.dispose();
      }
    }
    _pending.clear();
  }
}
