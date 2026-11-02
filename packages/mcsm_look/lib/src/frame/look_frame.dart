import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import '../lighting/light.dart';
import '../lighting/light_keys.dart';
import '../lighting/lighting.dart';
import '../lighting/probes.dart';
import '../materials/agent_look.dart';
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

  // LookFrame.lightingVersion's record: the frame it was taken, what each
  // light of the group contributed, and the version.
  int _relFrame = -1;
  Int64List? _relSeq;
  int _relVersion = -1;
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
  /// none, only texture keys (UV keys, [AgentLook.isTextureTransformKey],
  /// their stems in [movedStems]; texture instance keys,
  /// [AgentLook.textureInstanceStem], theirs in [movedInstanceStems]; the
  /// record then takes them as read now), or others.
  LookReadsChange changed(String agent);

  /// The texture stems whose UV keys moved, as of the last [changed] that
  /// answered [LookReadsChange.textureKeys].
  Iterable<String> get movedStems;

  /// The texture stems whose instance keys (Alpha Mode, Alpha, Alpha Ref,
  /// Glow Intensity, Light Intensity, Light Intensity Emissive) moved, as of the last [changed] that
  /// answered [LookReadsChange.textureKeys].
  Iterable<String> get movedInstanceStems;
}

enum LookReadsChange { none, textureKeys, other }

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

  /// A light agent the game created at run time (Lua `AgentCreate` of a
  /// prop inheriting module_light: ReticleSelection.lua's `light_ui_dots`,
  /// the Local Ambient Light of the hint dots' group): it joins the scene's
  /// light list at its end, as the exe appends lights in creation order
  /// (0x4953f0). Its keys come from [valueOf] like the scene's lights'.
  void addLight(String name) {
    final lower = name.toLowerCase();
    if (lights.any((l) => l.name.toLowerCase() == lower)) return;
    lights.add(lightFromKeys(name, (k) => valueOf(name, k)));
    _lightsChanged();
  }

  /// A runtime light destroyed ([addLight]'s, or any light by [name]).
  void removeLight(String name) {
    final lower = name.toLowerCase();
    final before = lights.length;
    lights.removeWhere((l) => l.name.toLowerCase() == lower);
    if (lights.length == before) return;
    _lightVersions.remove(name);
    _lightsChanged();
  }

  /// The light list changed: the per-light caches (indexed by position) are
  /// rebuilt and every object re-solves.
  void _lightsChanged() {
    _lightIndex.clear();
    _lastPrints.clear();
    _lightVersions2.clear();
    _byGroup.clear();
    _solveReady = false;
  }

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
        l.shadowMaxDistance,
        l.shadowCascades.toDouble(),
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
    _solveReady = true;
    _solveFrame++;
    if (_lightIndex.length != lights.length) {
      _lightIndex.clear();
      for (var i = 0; i < lights.length; i++) {
        _lightIndex[lights[i]] = i;
      }
    }
    while (_lastPrints.length < prints.length) {
      _lastPrints.add(const []);
      _lightVersions2.add(++_versionCounter);
    }
    for (var i = 0; i < prints.length; i++) {
      if (!_sameList(prints[i], _lastPrints[i])) {
        _lastPrints[i] = prints[i];
        _lightVersions2[i] = ++_versionCounter;
      }
    }
    if (!_sameList(_scenePrint, _lastScenePrint)) {
      _lastScenePrint = _scenePrint;
      _sceneVersion2 = ++_versionCounter;
    }
  }

  // Each light's fingerprint this frame (as [beginSolve] lists them) and the
  // scene-wide lighting's.
  final _lightPrints = <List<double>>[];
  List<double> _scenePrint = const [];

  int _versionCounter = 0;

  /// [o]'s lighting version this frame: it moves only when a light of its
  /// group that can reach it, a non-point light of its group, whether a
  /// point light of its group is in reach, or the scene-wide lighting
  /// changed (inside a [beginSolve]'d frame; [o]'s centre and radius as
  /// set). A point or other light out of reach of the sphere, or off, adds
  /// nothing to [lightObject]'s result, so its own changes don't count
  /// (perf: flickering torches re-solved every object of their group).
  int lightingVersion(LookObject o) {
    if (o._relFrame == _solveFrame && _solveReady) return o._relVersion;
    o._relFrame = _solveFrame;
    if (_lightPrints.length != lights.length) {
      return o._relVersion = ++_versionCounter;
    }
    final group = _byGroup[o.group] ??= [
      for (final l in lights)
        if (l.groups.contains(o.group)) l,
    ];
    final n = group.length + 1;
    var same = o._relSeq != null && o._relSeq!.length == n;
    final seq = same ? o._relSeq! : (o._relSeq = Int64List(n));
    final radius = math.max(o.radius, 0);
    for (var i = 0; i < group.length; i++) {
      final l = group[i];
      final int v;
      switch (l.kind) {
        case LightKind.point || LightKind.other:
          final f = l.finalColor;
          if (!l.on || (f.x == 0 && f.y == 0 && f.z == 0 && f.w == 0)) {
            v = -1;
          } else if ((_reach
                        ..setFrom(o.center)
                        ..sub(l.position))
                      .length -
                  radius >
              l.maxDistance) {
            v = -2;
          } else {
            v = _lightVersions2[_lightIndex[l]!];
          }
        case LightKind.ignored:
          v = -3;
        default:
          v = _lightVersions2[_lightIndex[l]!];
      }
      if (seq[i] != v) {
        seq[i] = v;
        same = false;
      }
    }
    if (seq[group.length] != _sceneVersion2) {
      seq[group.length] = _sceneVersion2;
      same = false;
    }
    if (!same || o._relVersion < 0) o._relVersion = ++_versionCounter;
    return o._relVersion;
  }

  // Per light (by index in [lights]): its print's version, bumped when its
  // print differs from the last frame's; the scene print's likewise.
  final _lastPrints = <List<double>>[];
  final _lightVersions2 = <int>[];
  final _lightIndex = Map<TtLight, int>.identity();
  List<double> _lastScenePrint = const [];
  int _sceneVersion2 = 0;
  int _solveFrame = 0;
  static final _reach = Vector3.zero();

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
          case LookReadsChange.textureKeys:
            // Only its flipbooks moved (the fire's Move V every frame) or a
            // texture instance's keys (the Wither cube's Glow Intensity
            // pulse, clouds' Alpha): the look stays, those keys are read
            // again.
            _versions[name] = now;
            _agents[name]!
              ..dropTextureTransforms(r!.movedStems)
              ..dropTextureInstances(r.movedInstanceStems);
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
        a.lightEnv &&
        a.visible) {
      // One sample per render object, before its light groups (0x6a8570 from
      // 0x6acac0): every object of the agent shares it, lightmapped ones
      // included, so the walk's start follows the agent's history. That
      // runs in the render object's submit (0x6aa970), which a hidden agent
      // doesn't get: its sample, point and cell stay as they were until it
      // shows again [ORACLE 2026-10-29: Ep105's Cow taken under the ground
      // and back while visible comes back white (the walk stuck in cells
      // 42326/42328), the same trip hidden leaves it brown]. The port
      // sampled hidden agents too, so the Cow's hidden flight under
      // adv_newWorld left it white for the rest of the scene.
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
      lightingVersion(o),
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
