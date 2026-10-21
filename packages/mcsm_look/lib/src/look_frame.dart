import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import 'light.dart';
import 'lighting.dart';
import 'probes.dart';
import 'scene_look.dart';

/// One render object × light group: the exe keeps one light-env state and
/// BufferLights per pair (render object +0x2cc, stride 0xd0).
class LookObject {
  LookObject(this.agent, this.group, {required this.lightmapped});
  final String agent, group;
  final bool lightmapped;

  /// Telltale-frame bounding sphere this frame (state +0x98/+0xa4).
  Vector3 center = Vector3.zero();
  double radius = 0;

  /// Last frame's slot-0 light (×10 hysteresis).
  TtLight? previousSlot0;

  /// The agent's probe sample (shared by its objects; [LookFrame.solve]).
  _ProbeState? _probe;

  /// Whether the last [LookFrame.solve] returned the cached lighting (its
  /// inputs were unchanged; perf spec R3 A2).
  bool reused = false;
  _SolveKey? _key;
  ObjectLighting? _cached;

  /// The lighting the last [LookFrame.solve] returned (null before one).
  ObjectLighting? get lighting => _cached;

  /// The LightEnv probe sample in use: where it was taken and its cell
  /// (null without LightEnv).
  Vector3? get probePoint => _probe?.point;
  int get probeCell => _probe?.cell ?? 0;
}

/// A render object's LightEnv sample (0x6a8570): the point it was taken at
/// (+0x3f4), the cell the walk ended in (the walk's next start, +0x3c0 →
/// +0xa0; −1 at creation, read as 0 by 0x6cc21d) and the SH.
class _ProbeState {
  Vector3? point;
  int cell = -1;
  List<Vector3>? sh;
}

/// What an object's lighting depends on: the frame's light state, its
/// bounds, its LightEnv constants and its agent look (a re-read look is a
/// new instance).
class _SolveKey {
  _SolveKey(
    this.lights,
    this.center,
    this.radius,
    this.env,
    this.look,
    this.previousSlot0,
  );
  final int lights;

  /// Last frame's slot 0 (×10 hysteresis, lighting.dart): a switch changes
  /// the next frame's slots even when nothing else moved (review C1).
  final TtLight? previousSlot0;
  final Vector3 center;
  final double radius;
  final List<Vector3>? env;
  final AgentLook look;

  bool same(_SolveKey o) {
    if (lights != o.lights ||
        radius != o.radius ||
        center != o.center ||
        !identical(look, o.look) ||
        !identical(previousSlot0, o.previousSlot0)) {
      return false;
    }
    final a = env, b = o.env;
    if (a == null || b == null) return a == null && b == null;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// What an agent's look read through [LookFrame.valueOf], recorded by the
/// value source: lets [LookFrame.refresh] keep a look whose agent's
/// properties moved but none of the values it read could have.
abstract interface class LookReads {
  /// Starts a new record of what [agent]'s look reads (it is being re-read).
  void begin(String agent);

  /// Whether a value [agent]'s look read since its [begin] can have changed:
  /// none, only texture UV keys ([AgentLook.isTextureTransformKey], which
  /// the record then takes as read now), or others.
  LookReadsChange changed(String agent);
}

enum LookReadsChange { none, textureTransforms, other }

/// One frame of S1's per-object lighting over the slice: the scene's light
/// agents (keys re-read each frame), the scene look, the agents' looks and
/// the LightEnv probes.
class LookFrame {
  LookFrame(
    this.slice,
    this.valueOf, {
    this.probes,
    this.versionOf,
    this.reads,
    this.sceneName,
  }) : lights = readLights(slice, valueOf, scene: sceneName),
       scene = SceneLook.read(slice, valueOf, scene: sceneName);

  /// The 3D scene this frame lights (episode slices); null: the main scene.
  final String? sceneName;

  /// [name]'s manifest entry in this frame's scene.
  SliceAgent? entry(String name) => slice.agent(name, scene: sceneName);

  /// An agent's property version (its sets' latest change, perf spec R3):
  /// a look is re-read only when it moved. Null: every agent's look is
  /// re-read each frame.
  final int Function(String agent)? versionOf;
  final _versions = <String, int>{};

  /// With [versionOf]: a look whose agent moved is still kept when none of
  /// the values it read can have changed (perf: chores key other properties
  /// of an agent every frame, and a re-read look sends every object of the
  /// agent down the look's slow path).
  final LookReads? reads;

  /// Agent looks [refresh] dropped (their properties moved) last frame.
  int agentsDropped = 0;
  String? _sceneAgent;
  int? _sceneVersion;

  final SliceIndex slice;
  final ValueOf valueOf;
  final ProbeSet? probes;
  final _probeStates = <String, _ProbeState>{};
  final List<TtLight> lights;
  SceneLook scene;
  final _agents = <String, AgentLook>{};

  AgentLook agent(String name) => _agents.putIfAbsent(name, () {
    if (versionOf case final v?) _versions[name] = v(name);
    reads?.begin(name);
    return AgentLook.read(name, valueOf);
  });

  bool _solveReady = false;

  /// Each light group's lights this frame, in [lights] order (filled as
  /// [solve] asks; cleared by [beginSolve]).
  final _byGroup = <String, List<TtLight>>{};

  /// Each light agent's property version when it was last read ([refresh]).
  final _lightVersions = <String, int>{};

  /// [_groupKeys] per groups set: a light keeps its set until it is re-read.
  final _groupKeyCache = Expando<List<double>>();

  /// Call once the lights' positions and directions are set for the frame:
  /// a changed light or scene-lighting state invalidates every object's
  /// cached lighting. Until it is called after a [refresh], [solve] reuses
  /// nothing.
  void beginSolve() {
    final prints = _lightPrints..clear();
    for (final l in lights) {
      prints.add(<double>[
        l.type.toDouble(),
        l.on ? 1 : 0,
        ...l.color.storage,
        ...l.colorDark.storage,
        l.intensity,
        l.dimmer,
        l.colorCorrection,
        l.diffuseIntensity,
        l.specularIntensity,
        l.minDistance,
        l.maxDistance,
        l.wrap,
        l.toonPriority,
        l.shadowBias,
        ...l.position.storage,
        ...l.direction.storage,
        l.dynamicOnLightmap ? 1 : 0,
        l.keyLight ? 1 : 0,
        // The groups themselves: Lua can swap a light's groups (review I1).
        l.groups.length.toDouble(),
        ...(_groupKeyCache[l.groups] ??= _groupKeys(l.groups).toList()),
      ]);
    }
    _scenePrint = <double>[
      ...scene.ambient.storage,
      scene.lightEnvEnabled ? 1 : 0,
      scene.lightEnvIntensity,
      scene.lightEnvSaturation,
      ...scene.lightEnvTint.storage,
    ];
    _byGroup.clear();
    _groupNow.clear();
    _solveReady = true;
  }

  // Each light's fingerprint this frame (as [beginSolve] lists them) and the
  // scene-wide lighting's.
  final _lightPrints = <List<double>>[];
  List<double> _scenePrint = const [];

  // Per light group: the fingerprint of what lights its objects (its
  // lights' prints in order, then the scene's) when its version was taken,
  // the version, and this frame's version once asked.
  final _groupPrint = <String, List<double>>{};
  final _groupVersion = <String, int>{};
  final _groupNow = <String, int>{};
  int _versionCounter = 0;

  /// [group]'s lighting version: it moves only when a light of that group
  /// or the scene-wide lighting changed (perf: a light keyed by a chore
  /// re-solved every object of every group, 47 ms in the recap).
  int _versionOf(String group) => _groupNow[group] ??= () {
    // Outside a [beginSolve]'d frame there are no prints: a version of its
    // own, which no later key matches.
    if (_lightPrints.length != lights.length) return ++_versionCounter;
    final print = <double>[
      for (var i = 0; i < lights.length; i++)
        if (lights[i].groups.contains(group)) ..._lightPrints[i],
      ..._scenePrint,
    ];
    final was = _groupPrint[group];
    if (was == null || !_sameList(print, was)) {
      _groupPrint[group] = print;
      _groupVersion[group] = ++_versionCounter;
    }
    return _groupVersion[group]!;
  }();

  /// A light's groups as numbers for the fingerprint: each Symbol's two
  /// 32-bit halves (exact as doubles), in sorted order; a name that isn't 16
  /// hex digits goes through its Symbol.
  static Iterable<double> _groupKeys(Set<String> groups) sync* {
    for (final g in groups.toList()..sort()) {
      final k = _isHex16(g)
          ? (int.parse(g.substring(0, 8), radix: 16) << 32) |
                int.parse(g.substring(8), radix: 16)
          : symbolKey(g);
      yield (k >>> 32).toDouble();
      yield (k & 0xFFFFFFFF).toDouble();
    }
  }

  static bool _isHex16(String s) {
    if (s.length != 16) return false;
    for (var i = 0; i < 16; i++) {
      final c = s.codeUnitAt(i) | 0x20;
      if (!((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66))) {
        return false;
      }
    }
    return true;
  }

  static bool _sameList(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Re-reads every light's keys, the scene look and the agents' looks (once
  /// per frame, before [solve]): chores key them (`Light Dimmer` in
  /// cs_treeHouse_1; fog and Render Diffuse Color in other treehouse chores).
  void refresh() {
    _solveReady = false;
    _byGroup.clear();
    // Until the next beginSolve, no group has this frame's version.
    _groupNow.clear();
    _lightPrints.clear();
    // A light whose properties didn't move since it was last read keeps
    // what it read (the same keys give the same values).
    final lv = versionOf;
    for (final l in lights) {
      if (lv != null) {
        final v = lv(l.name);
        if (_lightVersions[l.name] == v) continue;
        _lightVersions[l.name] = v;
      }
      refreshLight(l, (k) => valueOf(l.name, k));
    }
    // This frame's own scene agent: an episode slice holds several, and the
    // first one isn't this frame's. Its keys are re-read only when its
    // properties moved (the slice's values are fixed), as the lights' are.
    final sceneAgent = _sceneAgent ??=
        sceneName ?? slice.agents.firstWhere((a) => a.kind == 'scene').name;
    final sceneVersion = lv?.call(sceneAgent);
    if (sceneVersion == null || sceneVersion != _sceneVersion) {
      _sceneVersion = sceneVersion;
      scene = SceneLook.read(slice, valueOf, scene: sceneName);
    }
    // Agents' render keys too (fog override, colours, constant alpha, alpha
    // ref, LightEnv): chores key them. With versions, only the agents whose
    // properties changed are re-read.
    final v = versionOf;
    if (v == null) {
      _agents.clear();
    } else {
      final before = _agents.length;
      final r = reads;
      _agents.removeWhere((name, _) {
        final now = v(name);
        if (now == _versions[name]) return false;
        switch (r?.changed(name)) {
          case LookReadsChange.none:
            _versions[name] = now;
            return false;
          case LookReadsChange.textureTransforms:
            // Only its flipbooks moved (the fire's Move V every frame):
            // the look stays, its UV keys are read again.
            _versions[name] = now;
            _agents[name]!.dropTextureTransforms();
            return false;
          case LookReadsChange.other || null:
            return true;
        }
      });
      agentsDropped = before - _agents.length;
    }
  }

  /// [o]'s BufferLights this frame; [lightEnvPoint] is its `Render LightEnv
  /// Node` position (Telltale frame) when it has LightEnv.
  ObjectLighting solve(LookObject o, {Vector3? lightEnvPoint}) {
    final a = agent(o.agent);
    List<Vector3>? env;
    final p = probes;
    if (p != null &&
        lightEnvPoint != null &&
        scene.lightEnvEnabled &&
        a.lightEnv) {
      // One sample per render object, before its light groups (0x6a8570 from
      // 0x6acac0): every object of the agent shares it, lightmapped ones
      // included, so the walk's start follows the agent's history.
      final st = o._probe = _probeStates.putIfAbsent(o.agent, _ProbeState.new);
      final last = st.point;
      if (last == null ||
          (lightEnvPoint - last).length2 > 0.001 ||
          st.sh == null) {
        final s = p.sample(lightEnvPoint, start: st.cell);
        st
          ..point = lightEnvPoint.clone()
          ..cell = s.cell
          ..sh = s.sh;
      }
    }
    // The lightmapped BufferLights get no LightEnv: 0x69d2d0 passes the SH
    // pointer only to the unlightmapped one (0x69d505; 0x69d39e leaves the
    // lightmapped one's at 0).
    final st = o._probe;
    if (st != null &&
        st.sh != null &&
        !o.lightmapped &&
        lightEnvPoint != null &&
        scene.lightEnvEnabled &&
        a.lightEnv) {
      env = lightEnvConstants(
        st.sh!,
        intensity: scene.lightEnvIntensity,
        saturation: scene.lightEnvSaturation,
        tint: scene.lightEnvTint,
        agentIntensity: a.lightEnvIntensity,
      );
    }
    final key = _SolveKey(
      _versionOf(o.group),
      o.center.clone(),
      o.radius,
      env,
      a,
      o.previousSlot0,
    );
    if (_solveReady && o._cached != null && o._key!.same(key)) {
      o.reused = true;
      return o._cached!;
    }
    final r = lightObject(
      lights: _byGroup[o.group] ??= [
        for (final l in lights)
          if (l.groups.contains(o.group)) l,
      ],
      center: o.center,
      radius: math.max(o.radius, 0),
      lightmapped: o.lightmapped,
      previousSlot0: o.previousSlot0,
      sceneAmbient: scene.ambient,
      lightEnvSh: env,
    );
    o.previousSlot0 = r.slot0;
    o
      .._key = key
      .._cached = r
      ..reused = false;
    return r;
  }
}
