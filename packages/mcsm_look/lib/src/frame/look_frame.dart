import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:vector_math/vector_math.dart';

import '../lighting/light.dart';
import '../lighting/light_keys.dart';
import '../lighting/lighting.dart';
import '../lighting/probes.dart';
import '../materials/agent_look.dart';
import 'look_reads.dart';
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
  /// inputs were unchanged).
  bool reused = false;
  _SolveKey? _key;

  // LookFrame.lightingVersion's record: the frame it was taken, what each
  // light of the group contributed, and the version.
  int _relFrame = -1;
  Int64List? _relSeq;
  int _relVersion = -1;
  ObjectLighting? _cached;

  /// Its group's stamp ([LookFrame.groupStamp]) at the last solve.
  int _groupStamp = -1;

  /// The lighting the last [LookFrame.solve] returned (null before one).
  ObjectLighting? get lighting => _cached;

  /// The LightEnv probe sample in use: where it was taken and its cell
  /// (null without LightEnv).
  Vector3? get probePoint => _probe?.point;
  int get probeCell => _probe?.cell ?? 0;
}

/// A light group's stamp and the versions of the lights it was made from,
/// −1 for a light outside the group, then the scene's version.
final class _GroupStamp {
  int frame = -1, stamp = -1, count = -1;
  // alloc: once per light group
  var versions = Int64List(0);
}

/// A render object's LightEnv sample (formats/telltale/visual/shading.md
/// "One sample per render object"): the point it was taken at (+0x3f4), the
/// cell the walk ended in (the walk's next start, +0x3c0 → +0xa0; −1 at
/// creation, read as 0) and the SH.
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

  /// Whether this key has the inputs given.
  bool holds(
    int lights,
    Vector3 center,
    double radius,
    List<Vector3>? env,
    AgentLook look,
    TtLight? previousSlot0,
  ) {
    if (lights != this.lights ||
        radius != this.radius ||
        center != this.center ||
        !identical(look, this.look) ||
        !identical(previousSlot0, this.previousSlot0)) {
      return false;
    }
    final a = env, b = this.env;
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
/// What S1's look reads of the frame's runtime, per scene: the look keys
/// (an agent's properties, then its static values through its entry in that
/// scene, where the slice tags them: an episode's agents share names across
/// scenes) and each agent's property version. The frame source of a frame
/// S1 draws gives it; the look passes keep each scene's [LookFrame].
abstract interface class LookSource {
  /// The slice the frame draws.
  SliceIndex get lookSlice;

  /// The look keys of [scene] (null: the main scene).
  ValueOf lookValues(String? scene);

  /// [agent]'s property version in [scene]: its sets' latest change.
  int lookVersion(String agent, String? scene);

  /// The key marks of the store that [lookValues] reads, or null when the
  /// source keeps none.
  KeyMarks? get lookKeyMarks;
}

/// [scene]'s look over [source]: its lights, keys and probes, an agent's
/// look re-read only when its property sets moved (the slice's values are
/// fixed).
LookFrame lookFrameOf(LookSource source, String? scene) {
  final slice = source.lookSlice;
  final raw = source.lookValues(scene);
  final reads = LookKeyReads(raw, () => source.lookKeyMarks, slice);
  final sceneReads = LookKeyReads(raw, () => source.lookKeyMarks, slice);
  final valueOf = reads.values;
  final peek = SceneLook.read(slice, raw, scene: scene);
  return LookFrame(
    slice,
    valueOf,
    reads: reads,
    sceneReads: sceneReads,
    sceneValueOf: sceneReads.values,
    versionOf: (agent) => source.lookVersion(agent, scene),
    sceneName: scene,
    probes: peek.probeFile == null
        ? null
        : ProbeSet.load(slice.root, peek.probeFile!),
  );
}

class LookFrame {
  LookFrame(
    this.slice,
    this.valueOf, {
    this.probes,
    this.versionOf,
    this.reads,
    this.sceneName,
    this.sceneReads,
    ValueOf? sceneValueOf,
  }) : _sceneValueOf = sceneValueOf ?? valueOf,
       lights = readLights(slice, valueOf, scene: sceneName),
       scene = _readScene(
         slice,
         sceneValueOf ?? valueOf,
         sceneReads,
         sceneName,
       );

  /// With [versionOf] the scene look is kept while every key it read reads
  /// the same. Its reads are recorded through [_sceneValueOf].
  final LookReads? sceneReads;
  final ValueOf _sceneValueOf;

  /// [scene]'s look read through [v], its reads begun in [reads].
  // alloc-cold: a scene look read anew.
  static SceneLook _readScene(
    SliceIndex slice,
    ValueOf v,
    LookReads? reads,
    String? scene,
  ) {
    reads?.begin(sceneAgentOf(slice, scene));
    return SceneLook.read(slice, v, scene: scene);
  }

  /// The agent that holds [scene]'s keys, the scene's own or else the
  /// slice's first scene agent.
  static String sceneAgentOf(SliceIndex slice, String? scene) =>
      scene ?? slice.agents.firstWhere((a) => a.kind == 'scene').name;

  /// The 3D scene this frame lights (episode slices); null: the main scene.
  final String? sceneName;

  /// [name]'s manifest entry in this frame's scene.
  SliceAgent? entry(String name) => slice.agent(name, scene: sceneName);

  /// An agent's property version (its sets' latest change):
  /// a look is re-read only when it moved. Null: every agent's look is
  /// re-read each frame.
  final int Function(String agent)? versionOf;
  final _versions = <String, int>{};

  /// With [versionOf]: a look whose agent moved is still kept when none of
  /// the values it read can have changed: chores key other properties of an
  /// agent every frame, and a re-read look sends every object of the agent
  /// down the look's slow path.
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
  /// (formats/telltale/engine-api/agents.md "AgentCreate"). Its keys come
  /// from [valueOf] like the scene's lights'.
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

  AgentLook agent(String name) => _agents[name] ?? _readAgent(name);

  // alloc-cold: an agent's look read anew.
  AgentLook _readAgent(String name) {
    if (versionOf case final v?) _versions[name] = v(name);
    reads?.begin(name);
    return _agents[name] = AgentLook.read(name, valueOf);
  }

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
    final n = lights.length;
    while (_lastPrints.length < n) {
      // alloc: once per light
      _lastPrints.add(Float64List(0));
      _lightVersions2.add(++_versionCounter);
    }
    for (var i = 0; i < n; i++) {
      final len = _lightPrint(lights[i]);
      if (_changed(_lastPrints, i, len)) {
        _lightVersions2[i] = ++_versionCounter;
      }
    }
    _printCount = n;
    final len = _scenePrintInto();
    if (_changed(_lastScenePrints, 0, len)) {
      _sceneVersion2 = ++_versionCounter;
    }
    _byGroup.clear();
    _solveReady = true;
    _solveFrame++;
    if (_lightIndex.length != lights.length) {
      _lightIndex.clear();
      for (var i = 0; i < lights.length; i++) {
        _lightIndex[lights[i]] = i;
      }
    }
  }

  /// Whether [_print]'s first [len] values differ from [last]'s entry [i];
  /// the entry takes them when they do.
  bool _changed(List<Float64List> last, int i, int len) {
    final had = last[i];
    if (had.length == len) {
      var same = true;
      for (var k = 0; k < len; k++) {
        if (had[k] != _print[k]) {
          same = false;
          break;
        }
      }
      if (same) return false;
      had.setRange(0, len, _print);
      return true;
    }
    // alloc: a print whose length changed (a light's groups)
    last[i] = Float64List.fromList(Float64List.sublistView(_print, 0, len));
    return true;
  }

  /// [l]'s fingerprint written into [_print]: what its lighting reads, the
  /// groups themselves too (Lua can swap a light's groups, review I1).
  /// Returns its length.
  int _lightPrint(TtLight l) {
    // alloc: once per set of groups
    final keys = _groupKeyCache[l.groups] ??= _groupKeys(l.groups).toList();
    _grow(64 + keys.length);
    final p = _print;
    var k = 0;
    p[k++] = l.type.toDouble();
    p[k++] = l.on ? 1 : 0;
    k = _putAll(l.color.storage, k);
    k = _putAll(l.colorDark.storage, k);
    p[k++] = l.intensity;
    p[k++] = l.dimmer;
    p[k++] = l.colorCorrection;
    p[k++] = l.diffuseIntensity;
    p[k++] = l.specularIntensity;
    p[k++] = l.minDistance;
    p[k++] = l.maxDistance;
    p[k++] = l.wrap;
    p[k++] = l.toonPriority;
    p[k++] = l.shadowBias;
    p[k++] = l.shadowMaxDistance;
    p[k++] = l.shadowCascades.toDouble();
    k = _putAll(l.position.storage, k);
    k = _putAll(l.direction.storage, k);
    p[k++] = l.dynamicOnLightmap ? 1 : 0;
    p[k++] = l.keyLight ? 1 : 0;
    p[k++] = l.groups.length.toDouble();
    for (var i = 0; i < keys.length; i++) {
      p[k++] = keys[i];
    }
    return k;
  }

  /// The scene-wide lighting's fingerprint written into [_print].
  int _scenePrintInto() {
    _grow(16);
    final p = _print;
    var k = _putAll(scene.ambient.storage, 0);
    p[k++] = scene.lightEnvEnabled ? 1 : 0;
    p[k++] = scene.lightEnvIntensity;
    p[k++] = scene.lightEnvSaturation;
    return _putAll(scene.lightEnvTint.storage, k);
  }

  int _putAll(Float32List v, int at) {
    for (var i = 0; i < v.length; i++) {
      _print[at + i] = v[i];
    }
    return at + v.length;
  }

  void _grow(int n) {
    // alloc: once the prints outgrow the scratch
    if (_print.length < n) _print = Float64List(n * 2);
  }

  /// The scratch a fingerprint is written into before it is compared.
  var _print = Float64List(128);

  // The lights' count when [beginSolve] last wrote their prints (-1 after a
  // [refresh]).
  int _printCount = -1;
  final _lastScenePrints = <Float64List>[Float64List(0)];

  int _versionCounter = 0;

  /// [o]'s lighting version this frame: it moves only when a light of its
  /// group that can reach it, a non-point light of its group, whether a
  /// point light of its group is in reach, or the scene-wide lighting
  /// changed (inside a [beginSolve]'d frame; [o]'s centre and radius as
  /// set). A point or other light out of reach of the sphere, or off, adds
  /// nothing to [lightObject]'s result, so its own changes don't count
  /// (a flickering torch would otherwise re-solve every object of its group).
  int lightingVersion(LookObject o) {
    if (o._relFrame == _solveFrame && _solveReady) return o._relVersion;
    o._relFrame = _solveFrame;
    if (_printCount != lights.length) {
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

  /// Returns [group]'s stamp in this frame. The stamp moves when a light
  /// joins or leaves the group, a light of the group changed its print or
  /// the scene's lighting changed since the last frame that asked.
  int groupStamp(String group) {
    // alloc: a light group's first stamp
    final g = _groupStamps[group] ??= _GroupStamp();
    if (g.frame == _solveFrame && _solveReady) return g.stamp;
    g.frame = _solveFrame;
    final n = lights.length;
    // alloc: once the group's lights outgrow the record
    if (g.versions.length < n + 1) g.versions = Int64List(n * 2 + 2);
    final v = g.versions;
    var same = g.count == n && _printCount == n;
    var k = 0;
    for (var i = 0; i < n; i++) {
      // A light outside the group counts as −1 at its place.
      final x = lights[i].groups.contains(group) ? _lightVersions2[i] : -1;
      if (v[k] != x) {
        v[k] = x;
        same = false;
      }
      k++;
    }
    if (v[k] != _sceneVersion2) {
      v[k] = _sceneVersion2;
      same = false;
    }
    g.count = n;
    if (!same || g.stamp < 0) g.stamp = ++_stamps;
    return g.stamp;
  }

  final _groupStamps = <String, _GroupStamp>{};

  /// The count that gives every frame's group stamps. An object solved in
  /// the frames of two scenes takes no other frame's stamp as its own.
  static int _stamps = 0;

  /// Whether [solve] of [o] this frame would give its last lighting again
  /// unread, with [look] as the look of [o]'s agent. Its key holds for its
  /// centre and radius as set, its group's stamp is the one it was solved
  /// under and its slot-0 light settled. The caller vouches that the LightEnv point
  /// that [solve] would get is the last one.
  bool solveHolds(LookObject o, AgentLook look) {
    final key = o._key;
    return _solveReady &&
        _printCount == lights.length &&
        o._cached != null &&
        key != null &&
        identical(key.look, look) &&
        identical(key.previousSlot0, o.previousSlot0) &&
        key.radius == o.radius &&
        key.center == o.center &&
        o._groupStamp == groupStamp(o.group);
  }

  // Per light (by index in [lights]): its print's version, bumped when its
  // print differs from the last frame's; the scene print's likewise.
  final _lastPrints = <Float64List>[];
  final _lightVersions2 = <int>[];
  final _lightIndex = Map<TtLight, int>.identity();
  int _sceneVersion2 = 0;
  int _solveFrame = 0;
  static final _reach = Vector3.zero(), _probeStep = Vector3.zero();

  // alloc-cold: once per set of groups, kept in [_groupKeyCache]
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

  /// Re-reads every light's keys, the scene look and the agents' looks (once
  /// per frame, before [solve]): chores key them (`Light Dimmer` in
  /// cs_treeHouse_1; fog and Render Diffuse Color in other treehouse chores).
  void refresh() {
    _solveReady = false;
    _byGroup.clear();
    _printCount = -1;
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
    final sceneAgent = _sceneAgent ??= sceneAgentOf(slice, sceneName);
    final sceneVersion = lv?.call(sceneAgent);
    if (sceneVersion == null || sceneVersion != _sceneVersion) {
      _sceneVersion = sceneVersion;
      if (sceneVersion == null ||
          sceneReads?.changed(sceneAgent) != LookReadsChange.none) {
        scene = _readScene(slice, _sceneValueOf, sceneReads, sceneName);
      }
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
      // One sample per render object, before its light groups: every object
      // of the agent shares it, lightmapped ones included, so the walk's
      // start follows the agent's history. A hidden agent isn't submitted,
      // so its sample, point and cell stay until it shows again
      // (formats/telltale/visual/shading.md "Hidden agents take no sample")
      // [ORACLE ep105 adv_newWorld Cow].
      final st = o._probe = _probeStates.putIfAbsent(o.agent, _ProbeState.new);
      final last = st.point;
      if (last == null ||
          (_probeStep
                    ..setFrom(lightEnvPoint)
                    ..sub(last))
                  .length2 >
              0.001 ||
          st.sh == null) {
        final s = p.sample(lightEnvPoint, start: st.cell);
        st
          ..point = lightEnvPoint.clone()
          ..cell = s.cell
          ..sh = s.sh;
      }
    }
    // The lightmapped BufferLights get no LightEnv: only the unlightmapped
    // one gets the SH (formats/telltale/visual/shading.md "Lightmapped sets
    // get no LightEnv").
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
    final version = lightingVersion(o);
    if (_solveReady && _printCount == lights.length) {
      o._groupStamp = groupStamp(o.group);
    }
    if (_solveReady &&
        o._cached != null &&
        o._key!.holds(version, o.center, o.radius, env, a, o.previousSlot0)) {
      o.reused = true;
      return o._cached!;
    }
    // alloc: an object whose lighting inputs moved
    final key = _SolveKey(
      version,
      o.center.clone(),
      o.radius,
      env,
      a,
      o.previousSlot0,
    );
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
