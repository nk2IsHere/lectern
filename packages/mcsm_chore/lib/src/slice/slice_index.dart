import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_jobs/mcsm_jobs.dart';
import 'package:mcsm_math/libm.dart' as libm;
import 'package:mcsm_snap/mcsm_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../mix/mixer.dart';
import '../model/model.dart';
import '../model/symbol.dart';
import 'json_scan.dart';

final _origins = Expando<(SliceAgent, String, bool, List<Object>)>(
  'manifest value origin',
);

/// Where a container in a manifest entry's key values came from (the entry,
/// the key, whether it is a `localKeys` value, else a `keys` one, and its
/// path inside the value), or null: a property set holds such values as
/// they are, so a snapshot names them so (their reader holds the same
/// entry's own objects).
(SliceAgent, String, bool, List<Object>)? manifestValueOrigin(Object value) =>
    _origins[value];

/// A scene agent from the slice manifest.
class SliceAgent {
  SliceAgent(this.name, this.kind, this.skeleton, Map<String, Object?> json)
    : _json = json,
      scene = json['scene'] as String?,
      props = json['props'] as List? ?? const [],
      _scan = null,
      _start = 0,
      _end = 0 {
    _noteOrigins(json);
  }

  /// A manifest entry decoded when [json] is first read (perf4: an episode
  /// manifest holds tens of thousands of entries, ~180 MB of maps, lists
  /// and strings per isolate once decoded, most of them for scenes never
  /// loaded; the GC walked all of them).
  SliceAgent._lazy(
    this.name,
    this.kind,
    this.skeleton,
    this.scene,
    this.props,
    this._scan,
    this._start,
    this._end,
  );

  final String name, kind;

  /// The scene this entry belongs to (`json['scene']`); null for the main
  /// scene of a single-scene slice. Agents are (name, scene) as in the exe
  /// (runtime props keyed `<agent>:<scene>`, 0x4985e0/0x55d910).
  final String? scene;

  /// The skeleton's stem (`skM1_olivia`), or null for agents without one.
  final String? skeleton;

  /// `json['props']` (its prop files), or empty: read without decoding the
  /// entry (every agent's is read at the audio bridge's start).
  final List<Object?> props;

  /// The manifest entry (meshes, transform, props, keys).
  Map<String, Object?> get json => _json ??= _noteOrigins(
    _scan!.decode(_start, _end)! as Map<String, Object?>,
  );
  Map<String, Object?>? _json;

  /// Records where [json]'s key values come from ([manifestValueOrigin]),
  /// containers inside them too (by their path from the value).
  Map<String, Object?> _noteOrigins(Map<String, Object?> json) {
    void note(Object? v, String key, bool local, List<Object> path) {
      if (v is Map) {
        _origins[v] = (this, key, local, path);
        v.forEach((k, x) => note(x, key, local, [...path, k as Object]));
      } else if (v is List) {
        _origins[v] = (this, key, local, path);
        for (var i = 0; i < v.length; i++) {
          note(v[i], key, local, [...path, i]);
        }
      }
    }

    if (json['localKeys'] case final Map local) {
      local.forEach((k, v) {
        if (v is Map) note(v['value'], '$k', true, const []);
      });
    }
    if (json['keys'] case final Map keys) {
      keys.forEach((k, v) => note(v, '$k', false, const []));
    }
    return json;
  }

  /// The value [manifestValueOrigin] names: [key]'s value in the entry's
  /// `localKeys` ([local]) or `keys`, then along [path] inside it.
  Object manifestValue(
    String key,
    bool local, [
    List<Object?> path = const [],
  ]) {
    final j = json;
    Object? v = local
        ? ((j['localKeys']! as Map)[key]! as Map)['value']
        : (j['keys']! as Map)[key];
    for (final p in path) {
      v = v is List ? v[p! as int] : (v! as Map)[p];
    }
    if (v == null) throw StateError('no manifest value $name/$key$path');
    return v;
  }

  final JsonScan? _scan;
  final int _start, _end;

  /// The entry's place in [SliceIndex.allAgents] (a replica of the game's
  /// state names entries by it, perf plan C2).
  int index = -1;
}

class SkeletonJoint {
  SkeletonJoint(
    this.name,
    this.parent,
    this.rest,
    this.resourceGroups, [
    Vector3? animTranslationScale,
    this.mirror,
  ]) : animTranslationScale = animTranslationScale ?? Vector3(1, 1, 1);
  final String name;
  final int parent;

  /// The rest local transform (`localQuat`, `localPos`).
  final JointValue rest;

  /// Resource-group membership (`AG_*` → weight).
  final Map<String, double> resourceGroups;

  /// `mAnimTranslationScale` (A in visual.md).
  final Vector3 animTranslationScale;

  /// `mMirrorBoneIndex`: the joint a mirrored resource writes this joint's
  /// value to (−1: none, the value is dropped; 0x83c200, 0x843600). Null in
  /// skeletons sliced before it was written.
  final int? mirror;
}

/// The joint's bone S and R (visual.md "Animation → bone transforms"):
/// S = |localPos| (1 under 1e-6); R rotates m = normalize(n / A) onto
/// n = localPos / S, identity when they agree.
JointOps boneOps(SkeletonJoint j) {
  final p = j.rest.translation;
  final l = p.length;
  if (l <= 1e-6) return const JointOps();
  final n = p / l;
  final a = j.animTranslationScale;
  final m = Vector3(n.x / a.x, n.y / a.y, n.z / a.z)..normalize();
  final d = n.dot(m);
  if (d >= 1 - 1e-7) return JointOps(scale: l);
  final axis = m.cross(n);
  if (axis.length < 1e-9) return JointOps(scale: l);
  return JointOps(
    scale: l,
    adjust: quatAxisAngle(axis.normalized(), libm.acos(d.clamp(-1.0, 1.0))),
  );
}

final _restOrigins = Expando<(SkeletonData, int)>('skeleton rest origin');

/// The skeleton and joint whose rest value [v] is (a pose holds them as
/// they are), or null.
(SkeletonData, int)? skeletonRestOrigin(JointValue v) => _restOrigins[v];

class SkeletonData {
  SkeletonData(this.joints) {
    for (var i = 0; i < joints.length; i++) {
      _restOrigins[joints[i].rest] = (this, i);
    }
  }
  final List<SkeletonJoint> joints;

  /// Per joint, the ops that carry stored-space additive deltas onto the
  /// local pose.
  late final List<JointOps> jointOps = [for (final j in joints) boneOps(j)];

  late final Map<String, int> _index = {
    for (final (i, j) in joints.indexed) j.name: i,
  };
  int? indexOf(String joint) => _index[joint];

  /// The joint names in order.
  late final List<String> names = [for (final j in joints) j.name];

  /// No two joints share a name (every S1 skeleton).
  late final bool uniqueNames = _index.length == joints.length;

  /// Per joint, its mirror joint (−1: none), or null when the slice predates
  /// mirror indices (reslice) — mirrored resources then play unmirrored.
  late final List<int>? mirror = joints.every((j) => j.mirror != null)
      ? [for (final j in joints) j.mirror!]
      : null;

  late final Map<String, int> _bySymbol = {
    for (final (i, j) in joints.indexed)
      RegExp(r'^[0-9a-f]{16}$').hasMatch(j.name) ? j.name : symbolOf(j.name): i,
  };

  /// The joint whose name hashes to [crc] (16 hex): SkeletonPoseValue bone
  /// entries name bones by Symbol (0x83c200 → 0x68d8d0); slice joints are
  /// named or, when unresolved, 16-hex.
  int? indexOfSymbol(String crc) => _bySymbol[crc];
}

/// A voice line from the slice's language DBs.
class VoiceLine {
  VoiceLine(
    this.id,
    this.nameCrc,
    this.clip,
    this.speaker,
    this.text,
    this.flags, {
    String? voice,
  }) : voice = voice ?? '$id';
  final int id;

  /// The recording's stem (`audio/voice/<voice>.mp3`): the line's own
  /// `mhVoiceData` when set (a line can borrow another's recording, e.g. the
  /// narrator's 367346032 plays 367078220), else `<id>`.
  final String voice;

  /// crc64(`"<id>.lang"`): the chore LanguageRes resource name.
  final String nameCrc;

  /// The lipsync clip's stem: the line's own `mhAnimation` when set (a line can
  /// borrow another's recording), else `<id>`.
  final String clip;
  final String speaker, text;
  final int flags;
}

/// A converted slice on disk (`mcsm slice` output), with cached loads.
class SliceIndex {
  /// A missing or malformed manifest is a [FormatException] naming it.
  SliceIndex(this.root) {
    final f = File('$root/manifest.json');
    if (!f.existsSync()) {
      throw FormatException('$root/manifest.json: missing slice manifest');
    }
    // The agents' entries stay bytes until read (SliceAgent._lazy); every
    // other member decodes as before.
    final m = <String, Object?>{};
    try {
      final scan = JsonScan(f.readAsBytesSync());
      scan.members(0, (key, start, end) {
        if (key != 'agents') {
          m[key] = scan.decode(start, end);
          return;
        }
        scan.elements(start, (s, e) => _addManifestAgent(scan, s, e));
      });
    } on FormatException catch (e) {
      throw FormatException('${f.path}: malformed JSON ($e)');
    }
    sceneName = m['scene'] as String?;
    episodeSet = (m['profile'] as Map?)?['episodeSet'] as String?;
    season = m['season'] as String? ?? 's1';
    scenes = [
      for (final sc in (m['scenes'] as List? ?? const []).cast<Map>())
        (sc['name'] as String, (sc['renderPriority'] as num?)?.toInt()),
    ];
    sceneList = [
      for (final sc in (m['scenes'] as List? ?? const []).cast<Map>())
        SliceScene(
          sc['name'] as String,
          sc['kind'] as String?,
          sc['fscene'] as String?,
          (sc['renderPriority'] as num?)?.toInt(),
        ),
    ];
    for (final u in (m['unresolved'] as List? ?? const []).cast<Map>()) {
      if (u['ref'] case final String ref) {
        _unresolved.add(lowerName(ref));
        if ('${u['reason']}'.startsWith('exe cannot load')) {
          _exeCannotLoad.add(lowerName(ref));
        }
      }
    }
    for (final r in (m['references'] as List? ?? const []).cast<Map>()) {
      if (r['event'] case final String e) _events[r['ref'] as String] = e;
    }
    if (m['files'] case final Map files) {
      for (final names in files.values) {
        if (names is! List) continue;
        for (final n in names) {
          if (n is String) _files[n.toLowerCase()] = n;
        }
      }
    }
    if (m['setFiles'] case final Map sets) {
      for (final MapEntry(:key, :value) in sets.entries) {
        if (value is! List) continue;
        for (final n in value) {
          if (n is String) _setOf[n.toLowerCase()] = '$key';
        }
      }
    }
  }

  final String root;

  /// The manifest's `setFiles`: lower-cased file → the resource set it is
  /// held for (the main menu's files an episode's own boot doesn't have).
  final _setOf = <String, String>{};

  /// Whether a resource set is enabled now (the game's `ResourceSetEnabled`);
  /// null: every file the slice holds loads.
  bool Function(String set)? setEnabled;

  /// [file] (lower-cased) is held for a set that is off: the game can't
  /// load it now. Ep102–108 slices hold the main menu's crowd idles
  /// (adv_townFairHall_genericMaleA/B.chore, Minecraft101 only), which the
  /// Menu project's boot enables and the episodes' boots don't (Ep102's
  /// recap copy of adv_townFairHall names the same chores and plays none).
  bool unavailable(String file) {
    final set = _setOf[file];
    final on = setEnabled;
    return set != null && on != null && !on(set);
  }

  /// One manifest entry at [start, end) of [scan]: its name, kind, skeleton
  /// and scene read, the rest kept as bytes.
  void _addManifestAgent(JsonScan scan, int start, int end) {
    String? name, kind, skl, scene;
    List<Object?>? props;
    scan.members(start, (key, s, e) {
      switch (key) {
        case 'props':
          props = scan.decode(s, e) as List?;
        case 'name':
          name = scan.decode(s, e)! as String;
        case 'kind':
          kind = scan.decode(s, e) as String?;
        case 'skeleton':
          skl = scan.decode(s, e) as String?;
        case 'scene':
          scene = scan.decode(s, e) as String?;
      }
    });
    final agent = SliceAgent._lazy(
      name!,
      kind ?? '',
      skl == null ? null : _stem(skl!),
      scene,
      props ?? const [],
      scan,
      start,
      end,
    );
    // Names are unique per scene only: the first entry answers name-only
    // lookups; per scene, each answers its own; every entry stays in
    // [allAgents].
    _agents.putIfAbsent(lowerName(agent.name), () => agent);
    (_byScene[lowerName(agent.scene ?? '')] ??= {})[lowerName(agent.name)] =
        agent;
    _all.add(agent..index = _all.length);
  }

  /// Every install file the slice holds (the manifest's `files`, by type:
  /// scenes, props, chores, meshes, textures, skeletons, clips, …), by
  /// lower-case name.
  final _files = <String, String>{};

  /// [file] as the slice names it (any case), or null when the slice
  /// doesn't hold it.
  String? fileNamed(String file) {
    final key = file.toLowerCase();
    return unavailable(key) ? null : _files[key];
  }

  /// The main scene (`<name>.scene`), when the manifest names it.
  late final String? sceneName;

  /// The episode resource set the slice mounts (`profile.episodeSet`).
  late final String? episodeSet;

  /// The season the slice was cut from (the manifest's `season`; `s1` when
  /// it has none).
  late final String season;

  /// Whether this is an episode slice (its scenes have kinds, one `.fscene`
  /// per 3D scene; plan episode-m0a).
  bool get isEpisode => sceneList.any((s) => s.kind == '3d');

  /// The main scene and the added ones, with their `Scene Render Priority`
  /// (null when unset): the manifest's `scenes`.
  late final List<(String, int?)> scenes;

  /// The manifest's scenes with their kind (`3d`, `ui`, `logic`; null in
  /// older slices) and `.fscene`.
  late final List<SliceScene> sceneList;

  final _byScene = <String, Map<String, SliceAgent>>{};

  /// The game's live agent for a (lower-case) name, when one is active: a
  /// name lookup then answers that agent's own entry (its scene's).
  SliceAgent? Function(String lowerName)? get liveAgent => _liveAgent;
  set liveAgent(SliceAgent? Function(String lowerName)? f) {
    _liveAgent = f;
    liveAgentReportsChanges = false;
    agentEpoch++;
  }

  SliceAgent? Function(String lowerName)? _liveAgent;

  /// Set by [liveAgent]'s owner when it calls [liveAgentsChanged] whenever
  /// its answers may change (the player's game view): name lookups may then
  /// be cached per [agentEpoch] ([namesCacheable]).
  bool liveAgentReportsChanges = false;

  /// Bumped when a name may resolve to another entry: [addRuntimeAgent], a
  /// new [liveAgent], [liveAgentsChanged].
  int agentEpoch = 0;

  /// [liveAgent]'s answers may have changed.
  void liveAgentsChanged() => agentEpoch++;

  /// Whether [agent]'s answer for a name holds while [agentEpoch] does.
  bool get namesCacheable => _liveAgent == null || liveAgentReportsChanges;

  final _agents = <String, SliceAgent>{};
  final _unresolved = <String>{};
  final _exeCannotLoad = <String>{};

  /// Whether the manifest lists [ref] as a file GameApp.exe can't load (a
  /// class it has no description for): to the game it is missing.
  bool exeCannotLoad(String ref) => _exeCannotLoad.contains(lowerName(ref));

  /// Whether the manifest lists [ref] (a file name) as unresolved.
  bool isUnresolved(String ref) => _unresolved.contains(lowerName(ref));
  final _events = <String, String>{};
  final _skeletons = <String, SkeletonData?>{};
  final _chores = <String, ChoreData?>{};
  final _clips = <String, Clip?>{};

  // --- Prefetch (perf spec R4 B-b) -------------------------------------------

  /// The worker pool prefetches parse on; null: no prefetching.
  JobPool? jobs;

  /// Set once the slice's first scene is up: a synchronous load after it is a
  /// hitch (a frame waited on a file) and is reported to [onHitch].
  bool warm = false;
  void Function(String kind, String name, double ms)? onHitch;

  /// A prefetch stored its result, or found a synchronous load had stored
  /// it first: [chore] for a chore (its children are next; the preloader
  /// chains them at the same [priority]).
  void Function(
    String kind,
    String name,
    ChoreData? chore,
    JobPriority priority,
  )?
  onPrefetched;

  final _inflight = <String, Future<void>>{};

  /// Prefetched entries the game hasn't asked for yet (`<kind> <key>` →
  /// their file's bytes): what [evict] may drop. A synchronous getter's
  /// answer is the game's from then on and is never dropped.
  final _unused = <String, int>{};

  /// The bytes of the files behind the [_unused] entries (the preload
  /// budget's measure).
  int unusedBytes = 0;

  /// In-flight prefetches dropped before they landed.
  final _dropped = <String>{};

  void _used(String kind, String key) {
    if (_unused.isEmpty) return;
    final b = _unused.remove('$kind $key');
    if (b != null) unusedBytes -= b;
  }

  /// Drops the prefetched [kind] (`chore`, `clip`) entry [key] (as
  /// [choreKey] / [clipKey] / [propClipKey] give it) if the game never
  /// asked for it, so a later ask parses the file again (the same data):
  /// the preloader frees the branches a dialog didn't take. True when it
  /// was dropped (or its prefetch in flight will be).
  bool evict(String kind, String key) {
    final id = '$kind $key';
    if (_inflight.containsKey(id)) return _dropped.add(id);
    final b = _unused.remove(id);
    if (b == null) return false;
    unusedBytes -= b;
    (kind == 'chore' ? _chores : _clips).remove(key);
    return true;
  }

  /// Whether the [kind] entry [key] was prefetched and the game hasn't
  /// asked for it yet.
  bool isUnused(String kind, String key) => _unused.containsKey('$kind $key');

  /// The cache keys [evict] takes.
  static String choreKey(String file) => lowerName(file);
  static String clipKey(String stem, String anm) => '$stem/${lowerName(anm)}';
  static String propClipKey(String anm) => '_props/${lowerName(anm)}';

  /// Parses [file] on a worker into the chore cache; the synchronous
  /// [chore] then finds it. A sync load that wins the race stays cached.
  Future<void> prefetchChore(
    String file, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = lowerName(file);
    if (_chores.containsKey(key)) return Future.value();
    return _prefetch(
      'chore',
      key,
      _chores,
      () => _find('json/chore', '$file.json')?.path,
      _loadChore,
      priority,
    );
  }

  /// [anm]'s clip for the skeleton [stem], parsed on a worker.
  Future<void> prefetchClip(
    String stem,
    String anm, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = '$stem/${lowerName(anm)}';
    if (_clips.containsKey(key)) return Future.value();
    return _prefetch(
      'clip',
      key,
      _clips,
      () => _find('animations/$stem', '${_stem(anm)}.glb')?.path,
      _loadClip,
      priority,
    );
  }

  /// [anm]'s prop clip (a skeleton-less agent's), parsed on a worker.
  Future<void> prefetchPropClip(
    String anm, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = '_props/${lowerName(anm)}';
    if (_clips.containsKey(key)) return Future.value();
    return _prefetch(
      'clip',
      key,
      _clips,
      () => _find('animations/_props', '${_stem(anm)}.json')?.path,
      _propLoader(_stem(anm)),
      priority,
    );
  }

  /// The worker's closure, built outside any instance method: a closure
  /// made in one captures the method's context, and with it this index,
  /// which would be sent to the worker (and hangs).
  static T? Function() _job<T>(T? Function(String path) load, String path) =>
      () => load(path);

  static ChoreData? _loadChore(String path) => ChoreData.load(path);
  static Clip? _loadClip(String path) => Clip.load(path);

  /// [SliceIndex.propClip]'s parse, named as it names the clip (built in a
  /// static method: the closure holds only the name).
  static Clip? Function(String path) _propLoader(String name) => (path) {
    try {
      return Clip.sidecarOnly(
        name,
        jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
      );
    } on Object catch (e) {
      throw FormatException('$path: bad prop clip ($e)');
    }
  };

  Future<void> _prefetch<T>(
    String kind,
    String key,
    Map<String, T?> cache,
    String? Function() resolve,
    T? Function(String path) load,
    JobPriority priority,
  ) {
    final pool = jobs;
    final id = '$kind $key';
    if (pool == null) return Future.value();
    final running = _inflight[id];
    if (running != null) return running;
    final path = resolve();
    if (path == null) return Future.value();
    final f = pool
        .run(_job(load, path), priority: priority, label: id)
        .then<void>(
          (r) {
            // A pool replaced or closed since (the session went), or
            // evicted while in flight: drop it.
            if (_dropped.remove(id)) return;
            if (!identical(jobs, pool)) return;
            if (cache.containsKey(key)) {
              // A synchronous load won the race: the game holds that entry
              // (never unused), but what it chains is still due, as if the
              // prefetch had stored it (perf: a recap chore Lua read early
              // never chained its nested chores, loaded at its play).
              final have = cache[key];
              onPrefetched?.call(
                kind,
                key,
                have is ChoreData ? have : null,
                priority,
              );
              return;
            }
            cache[key] = r;
            final bytes = _bytes(path);
            _unused[id] = bytes;
            unusedBytes += bytes;
            onPrefetched?.call(kind, key, r is ChoreData ? r : null, priority);
          },
          // A bad file caches nothing: the sync getter raises its error
          // where the game asks for it, as before.
          onError: (Object _) {},
        )
        .whenComplete(() {
          // (A block body: remove() returns this very future, and
          // whenComplete would wait on it.)
          _inflight.remove(id);
        });
    _inflight[id] = f;
    return f;
  }

  Map<String, VoiceLine>? _lines;

  Iterable<SliceAgent> get agents => _agents.values;

  /// Every manifest agent, same-named ones of different scenes included,
  /// then the runtime ones (a scene's agent list is built from these).
  Iterable<SliceAgent> get allAgents => _all;
  final _all = <SliceAgent>[];

  /// The manifest's entries in [allAgents] (run-time ones follow).
  int get manifestCount => _manifestCount ?? _all.length;
  int? _manifestCount;

  /// The entry at [index] of [allAgents].
  SliceAgent agentAt(int index) => _all[index];

  /// Agent lookup is case-insensitive (REPORT-chores §11, INFERRED): [scene]
  /// given, that scene's entry; else the live agent's ([liveAgent]); else the
  /// first entry — except, with a resolver set, an entry of a 3D scene of
  /// an episode slice: `Agent::Find` sees live agents only, so a 3D agent
  /// whose scene isn't open is nothing by name.
  SliceAgent? agent(String name, {String? scene}) {
    // By name, one lookup by the caller's string while names resolve the
    // same ([namesCacheable], [agentEpoch]; perf: the chore engine, the
    // world and the look-ats ask per agent per frame).
    if (scene == null && namesCacheable) {
      if (_byExactEpoch != agentEpoch) {
        _byExact.clear();
        _byExactEpoch = agentEpoch;
      }
      final hit = _byExact[name];
      if (hit != null) return identical(hit, _noAgent) ? null : hit;
      final a = _agent(name, null);
      _byExact[name] = a ?? _noAgent;
      return a;
    }
    return _agent(name, scene);
  }

  final _byExact = <String, SliceAgent>{};
  int _byExactEpoch = -1;
  static final _noAgent = SliceAgent('', '', null, const {});

  SliceAgent? _agent(String name, String? scene) {
    final n = lowerName(name);
    if (scene != null) {
      final s = _byScene[lowerName(scene)]?[n];
      if (s != null) return s;
    }
    final resolver = _liveAgent;
    if (resolver == null) return _agents[n];
    final live = resolver(n);
    if (live != null) return live;
    final first = _agents[n];
    return first != null && _isThreeD(first.scene) ? null : first;
  }

  late final Set<String> _threeD = {
    for (final s in sceneList)
      if (s.kind == '3d') lowerName(s.name),
  };
  bool _isThreeD(String? scene) =>
      scene != null && _threeD.contains(lowerName(scene));

  final _runtime = <String>{};

  /// An agent the game creates at run time (Lua `AgentCreate`, e.g. the
  /// look-at targets): [json] has the manifest entry's shape (`kind`,
  /// `attachAgent`, `translation`, `rotation`, `props`). It resolves like a
  /// scene agent from now on, so chores keep its tracks.
  SliceAgent addRuntimeAgent(String name, Map<String, Object?> json) {
    final a = SliceAgent(name, json['kind'] as String? ?? '', null, {
      ...json,
      'name': name,
    });
    _agents[lowerName(name)] = a;
    (_byScene[lowerName(a.scene ?? '')] ??= {})[lowerName(name)] = a;
    _manifestCount ??= _all.length;
    _all.add(a..index = _all.length);
    _runtime.add(lowerName(name));
    agentEpoch++;
    return a;
  }

  // --- Snapshots ----------------------------------------------------------

  /// The chores the game made at run time ([putChore]), by key.
  final _putChores = <String>{};

  /// A snapshot of what the game changed in the slice: the agents it made
  /// ([addRuntimeAgent]), the chores it made ([putChore]) and the lengths
  /// it set on loaded chores ([ChoreData.setLength]), the name epoch and
  /// the warm flag.
  void snapWrite(SnapWriter w) {
    final runtimeAgents = _manifestCount == null
        ? const <SliceAgent>[]
        : _all.sublist(_manifestCount!);
    w.noOrigins(
      () => w.list(runtimeAgents, (a) {
        w.str(a.name);
        w.value(a.json);
      }),
    );
    w.strs(_putChores);
    for (final k in _putChores) {
      final c = _chores[k]!;
      w.str(c.name);
      w.f64(c.length);
    }
    final changed = [
      for (final e in _chores.entries)
        if (e.value case final c? when !_putChores.contains(e.key))
          if (c.length != c.fileLength) (e.key, c.length),
    ];
    w.list(changed, (e) {
      w.str(e.$1);
      w.f64(e.$2);
    });
    w.int_(agentEpoch);
    w.boolean(warm);
  }

  void snapRead(SnapReader r) {
    final n = r.uint();
    for (var i = 0; i < n; i++) {
      final name = r.str();
      final json = r.value()! as Map<String, Object?>;
      final a = SliceAgent(name, json['kind'] as String? ?? '', null, json);
      _agents[lowerName(name)] = a;
      (_byScene[lowerName(a.scene ?? '')] ??= {})[lowerName(name)] = a;
      _manifestCount ??= _all.length;
      _all.add(a..index = _all.length);
      _runtime.add(lowerName(name));
    }
    for (final k in r.strs()) {
      final c = ChoreData.empty(r.str())..length = r.f64();
      _chores[k] = c;
      _putChores.add(k);
    }
    final m = r.uint();
    for (var i = 0; i < m; i++) {
      final key = r.str();
      final len = r.f64();
      final c = chore(key);
      if (c == null) throw SnapError('chore $key is not in the slice');
      c.length = len;
    }
    agentEpoch = r.int_();
    _byExactEpoch = -1;
    _byExact.clear();
    warm = r.boolean();
  }

  Map<ChoreData, String>? _choreKeys;
  Map<Clip, String>? _clipKeys;
  Map<SkeletonData, String>? _skeletonKeys;

  /// Forgets the reverse indexes [snapKeyOfChore] and the others build (at
  /// the start of each snapshot write).
  void snapResetKeys() {
    _choreKeys = null;
    _clipKeys = null;
    _skeletonKeys = null;
  }

  /// The cache key a loaded chore is held under, or null.
  String? snapKeyOfChore(ChoreData c) =>
      (_choreKeys ??= {for (final e in _chores.entries) ?e.value: e.key})[c];

  /// The cache key a loaded clip is held under, or null.
  String? snapKeyOfClip(Clip c) =>
      (_clipKeys ??= {for (final e in _clips.entries) ?e.value: e.key})[c];

  /// The stem a loaded skeleton is held under, or null.
  String? snapKeyOfSkeleton(SkeletonData s) => (_skeletonKeys ??= {
    for (final e in _skeletons.entries) ?e.value: e.key,
  })[s];

  /// The clip held under [key] ([snapKeyOfClip]), loading it if needed.
  Clip? snapClip(String key) {
    if (_clips[key] case final c?) return c;
    final i = key.indexOf('/');
    final stem = key.substring(0, i), anm = key.substring(i + 1);
    return stem == '_props' ? propClip(anm) : clip(stem, anm);
  }

  /// Whether [name] was added by [addRuntimeAgent] (no scene node).
  bool isRuntimeAgent(String name) => _runtime.contains(lowerName(name));

  SkeletonData? skeleton(String stem) {
    // A hit without putIfAbsent's capturing closure (perf4: read per agent
    // per pass each frame).
    final hit = _skeletons[stem];
    if (hit != null || _skeletons.containsKey(stem)) return hit;
    return _skeletons[stem] = _timed('skeleton', stem, () => _skeleton(stem));
  }

  SkeletonData? _skeleton(String stem) =>
      _parseSkeleton(_json('skeletons/$stem.json'));

  static SkeletonData? _loadSkeleton(String path) => _parseSkeleton(
    jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>,
  );

  /// The agents of [scene] (its manifest entries and runtime ones).
  Iterable<SliceAgent> sceneAgents(String scene) =>
      _byScene[lowerName(scene)]?.values ?? const [];

  /// [stem]'s skeleton parsed on a worker into the skeleton cache (perf: a
  /// scene's setup asks for its agents' skeletons).
  void prefetchSkeleton(
    String stem, {
    JobPriority priority = JobPriority.preload,
  }) {
    if (_skeletons.containsKey(stem)) return;
    final f = File('$root/skeletons/$stem.json');
    if (!f.existsSync()) return;
    _prefetchInto('skeleton $stem', f.path, _loadSkeleton, (r) {
      _skeletons.putIfAbsent(stem, () => r);
    }, priority);
  }

  /// Runs [load] of [path] on the pool and hands its result to [land]
  /// (nothing when the pool is gone or the load fails: the synchronous
  /// getter then loads it where the game asks).
  void _prefetchInto<T>(
    String id,
    String path,
    T? Function(String path) load,
    void Function(T? r) land,
    JobPriority priority,
  ) {
    final pool = jobs;
    if (pool == null || _inflight.containsKey(id)) return;
    final f = pool
        .run(_job(load, path), priority: priority, label: id)
        .then<void>((r) {
          if (identical(jobs, pool)) land(r);
        }, onError: (Object _) {})
        .whenComplete(() {
          _inflight.remove(id);
        });
    _inflight[id] = f;
  }

  /// The manifest entries of [agents] not decoded yet, decoded on a worker
  /// and kept (perf4: a scene's entries decode in 5–20 ms; ScenePreload asks
  /// for them ahead of the scene's setup). [then] runs once they have landed,
  /// or at once without a job pool or when there is nothing to decode. The
  /// entries are the same either way: an entry read before its decode lands
  /// decodes itself (and the landing keeps that one).
  /// [spawn]: without a job pool, a one-off isolate decodes them (a
  /// player's scene host, whose index has no pool).
  Future<void> prefetchAgentJson(
    Iterable<SliceAgent> agents, {
    JobPriority priority = JobPriority.preload,
    void Function()? then,
    bool spawn = false,
  }) {
    final pool = jobs;
    final pending = [
      for (final a in agents)
        if (a._json == null && a._scan != null) a,
    ];
    if ((pool == null && !spawn) || pending.isEmpty) {
      then?.call();
      return Future.value();
    }
    final job = _decodeJob([
      for (final a in pending)
        Uint8List.fromList(
          Uint8List.sublistView(a._scan!.bytes, a._start, a._end),
        ),
    ]);
    final run = pool == null
        ? Isolate.run(job, debugName: 'agent entries')
        : pool.run(job, priority: priority, label: 'agent entries');
    return run
        .then<void>((maps) {
          if (!identical(jobs, pool)) return;
          for (var i = 0; i < pending.length && i < maps.length; i++) {
            pending[i]._json ??= maps[i];
          }
        }, onError: (Object _) {})
        .whenComplete(() => then?.call());
  }

  /// The worker's half of [prefetchAgentJson] (static: it must not capture
  /// this index).
  static List<Map<String, Object?>> Function() _decodeJob(
    List<Uint8List> entries,
  ) =>
      () => [
        for (final e in entries)
          jsonDecode(utf8.decode(e)) as Map<String, Object?>,
      ];

  /// [agentValueOf] of each of [agents] for each of [keys], computed on a
  /// worker from the manifest entries and the prop files (perf: what a
  /// scene's setup will play, known before the game loads its props); null
  /// without a pool. Values are the slice's JSON, as [agentValueOf] gives.
  Future<List<List<Object?>>>? agentValuesOnWorker(
    List<SliceAgent> agents,
    List<String> keys, {
    JobPriority priority = JobPriority.preload,
  }) {
    final pool = jobs;
    if (pool == null) return null;
    final job = _agentValuesJob(
      root,
      [
        for (final a in agents)
          (
            (a.json['keys'] as Map?) ?? const {},
            [...(a.json['props'] as List? ?? const []).whereType<String>()],
          ),
      ],
      [for (final k in keys) (k, symbolOf(k))],
    );
    return pool.run(job, priority: priority, label: 'agent values');
  }

  /// The worker's half of [agentValuesOnWorker] (a static closure: it must
  /// not capture this index).
  static List<List<Object?>> Function() _agentValuesJob(
    String root,
    List<(Map<Object?, Object?>, List<String>)> agents,
    List<(String, String)> keys,
  ) => () {
    Map<String, String>? listing;
    final merged = <String, Map<String, Object?>?>{};
    File? find(String file) {
      final exact = File('$root/json/prop/$file.json');
      if (exact.existsSync()) return exact;
      listing ??= {
        for (final f in Directory(
          '$root/json/prop',
        ).listSync().whereType<File>())
          f.uri.pathSegments.last.toLowerCase(): f.path,
      };
      final path = listing!['$file.json'.toLowerCase()];
      return path == null ? null : File(path);
    }

    // [SliceIndex._prop]: the parents' keys, then the file's own.
    Map<String, Object?>? prop(String file, Set<String> seen) {
      if (!seen.add(file.toLowerCase())) return null;
      final f = find(file);
      if (f == null) return null;
      final set =
          (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map? ?? const {};
      final out = <String, Object?>{};
      for (final p in (set['parents'] as List? ?? const []).cast<Map>()) {
        if (p['file'] case final String parent when parent.isNotEmpty) {
          out.addAll(prop(parent, seen) ?? const {});
        }
      }
      for (final p in (set['props'] as List? ?? const []).cast<Map>()) {
        out[(p['key'] as Map)[r'$sym'] as String] = p['value'];
      }
      return out;
    }

    return [
      for (final (own, props) in agents)
        [
          for (final (key, sym) in keys)
            () {
              if (own.containsKey(key)) return own[key];
              if (own.containsKey(sym)) return own[sym];
              for (final file in props) {
                final p = merged[file.toLowerCase()] ??= prop(file, {});
                if (p != null && p.containsKey(sym)) return p[sym];
              }
              return null;
            }(),
        ],
    ];
  };

  static SkeletonData? _parseSkeleton(Map<String, Object?>? j) {
    if (j == null) return null;
    List<double> d(Object? v) => [
      for (final x in v as List) (x as num).toDouble(),
    ];
    return SkeletonData([
      for (final x in (j['joints'] as List).cast<Map<String, Object?>>())
        SkeletonJoint(
          x['name'] as String,
          x['parent'] as int,
          () {
            final q = d(x['localQuat']), t = d(x['localPos']);
            return JointValue(
              Quaternion(q[0], q[1], q[2], q[3]),
              Vector3(t[0], t[1], t[2]),
            );
          }(),
          {
            for (final MapEntry(:key, :value)
                in ((x['resourceGroups'] as Map?) ?? const {}).entries)
              key as String: (value as num).toDouble(),
          },
          x['animTranslationScale'] == null
              ? null
              : () {
                  final a = d(x['animTranslationScale']);
                  return Vector3(a[0], a[1], a[2]);
                }(),
          x['mirror'] as int?,
        ),
    ]);
  }

  /// Every lazy load's cost: kind (`chore`, `clip`, `skeleton`, `prop`),
  /// name and ms. The player's profiler records them; loads during play are
  /// what preloading removes (perf spec R4).
  void Function(String kind, String name, double ms)? onLoad;

  T _timed<T>(String kind, String name, T Function() load) {
    final f = onLoad, h = warm ? onHitch : null;
    if (f == null && h == null) return load();
    final sw = Stopwatch()..start();
    final r = load();
    final ms = sw.elapsedMicroseconds / 1000;
    f?.call(kind, name, ms);
    h?.call(kind, name, ms);
    return r;
  }

  /// [file]'s chore if it is loaded (never loads; the preloader's audio
  /// asks of chores already parsed).
  ChoreData? cachedChore(String file) => _chores[lowerName(file)];

  /// Registers a chore the game builds at run time under [file], so it plays
  /// by name like a sliced one (a dialog Exchange's generated chore).
  void putChore(String file, ChoreData chore) {
    _chores[lowerName(file)] = chore;
    _putChores.add(lowerName(file));
  }

  /// A chore by file name (`json/chore/<file>.json`); null when the slice
  /// doesn't hold it (outside the boot, unresolved). A master cut's name
  /// ([masterCutOwner]) gives that embedded chore.
  ChoreData? chore(String file) {
    if (file.startsWith('(')) {
      final owner = masterCutOwner(file);
      return owner == null ? null : chore(owner)!.masterCut.$1;
    }
    final key = lowerName(file);
    if (unavailable(key)) return null;
    _used('chore', key);
    return _chores.putIfAbsent(
      key,
      () => _timed('chore', key, () {
        final f = _find('json/chore', '$file.json');
        return f == null ? null : ChoreData.load(f.path);
      }),
    );
  }

  /// The chore file whose master cut is named [name], else null. A master
  /// cut is an embedded chore (`Chore::GetMasterCut` 0x6ec000): the exe
  /// plays it for its file and `ControllerGetChore` answers it, a chore of
  /// its own that `ResourceGetName` can't name and whose
  /// `ChoreGetBaseChore` is the file [ORACLE 2026-10-31, Wine oracle: Ep106
  /// freerun_tilingStageOne]. The port names it by its `mName`, which in
  /// every S1 chore is `(<pass>) <file>` (e.g. "(Action Timing Pass)
  /// env_creepyMansionSwampTile_action_freerun_tilingStageOne_1.chore").
  String? masterCutOwner(String name) {
    if (!name.startsWith('(')) return null;
    final owner = name.substring(name.lastIndexOf(' ') + 1);
    if (owner.startsWith('(')) return null;
    final d = chore(owner);
    if (d == null) return null;
    final cut = d.masterCut.$1;
    return !identical(cut, d) && lowerName(cut.name) == lowerName(name)
        ? owner
        : null;
  }

  /// [anm]'s clip for the skeleton [stem] (`animations/<stem>/<clip>.glb`).
  Clip? clip(String stem, String anm) {
    final key = '$stem/${lowerName(anm)}';
    _used('clip', key);
    return _clips.putIfAbsent(
      key,
      () => _timed('clip', key, () {
        final f = _find('animations/$stem', '${_stem(anm)}.glb');
        return f == null ? null : Clip.load(f.path);
      }),
    );
  }

  /// [anm]'s prop clip (`animations/_props/<clip>.json`, sidecar only): the
  /// clip of a skeleton-less agent.
  Clip? propClip(String anm) {
    final key = '_props/${lowerName(anm)}';
    _used('clip', key);
    return _clips.putIfAbsent(
      key,
      () => _timed('clip', key, () => _propClip(anm)),
    );
  }

  Clip? _propClip(String anm) {
    final f = _find('animations/_props', '${_stem(anm)}.json');
    if (f == null) return null;
    try {
      return Clip.sidecarOnly(
        _stem(anm),
        jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
      );
    } on Object catch (e) {
      throw FormatException('${f.path}: bad prop clip ($e)');
    }
  }

  /// The voice line whose `mResName` is [nameCrc] (16-hex).
  VoiceLine? line(String nameCrc) => _allLines()[nameCrc];

  Map<String, VoiceLine> _allLines() {
    return _lines ??= () {
      final out = <String, VoiceLine>{};
      final dir = Directory('$root/json/landb');
      if (!dir.existsSync()) return out;
      for (final f in dir.listSync().whereType<File>()) {
        final r = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
        for (final e
            in ((r['mLanguageResources'] as Map)[r'$map'] as List)
                .cast<List>()) {
          final v = e[1] as Map;
          final crc = (v['mResName'] as Map)[r'$sym'] as String;
          final id = v['mID'] as int;
          final anim = (v['mhAnimation'] as Map?)?['file'] as String? ?? '';
          final wav = (v['mhVoiceData'] as Map?)?['file'] as String? ?? '';
          final local = (v['mResolvedLocalData'] as Map?) ?? const {};
          out[crc] = VoiceLine(
            id,
            crc,
            anim.isEmpty ? '$id' : _stem(anim),
            local['mPrefix'] as String? ?? '',
            local['mText'] as String? ?? '',
            v['mFlags'] as int? ?? 0,
            voice: wav.isEmpty ? null : _stem(wav),
          );
        }
      }
      return out;
    }();
  }

  final _props = <String, Map<String, Object?>?>{};

  /// The typed record (the PropertySet root: version, flags, parents,
  /// typed props) of `.prop` [file], or null when the slice doesn't have it.
  /// A record [prefetchPropRecord] parsed is handed over (once; the same
  /// data a read gives).
  Map<String, Object?>? propRecord(String file) {
    final key = lowerName(file);
    _recordsAsked.add(key);
    if (_records.remove(key) case final r?) return r.cast<String, Object?>();
    return _timed('prop', key, () => _propRecord(file));
  }

  Map<String, Object?>? _propRecord(String file) {
    final f = _find('json/prop', '$file.json');
    if (f == null) return null;
    return (_json(f.path.substring(root.length + 1))!['root'] as Map)
        .cast<String, Object?>();
  }

  /// Records parsed ahead and not asked for yet, and the records asked for.
  final _records = <String, Map<Object?, Object?>>{};
  final _recordsAsked = <String>{};

  /// [file]'s record parsed on a worker for [propRecord], then its parents'
  /// (perf: a scene's setup reads every agent's props).
  void prefetchPropRecord(
    String file, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = lowerName(file);
    if (_recordsAsked.contains(key) || _records.containsKey(key)) return;
    final f = _find('json/prop', '$file.json');
    if (f == null) return;
    _prefetchInto('prop $key', f.path, _loadPropRecord, (r) {
      // Asked meanwhile: the game read it itself.
      if (r == null || _recordsAsked.contains(key)) return;
      _records[key] = r;
      for (final p in (r['parents'] as List? ?? const [])) {
        if (p case {'file': final String parent} when parent.isNotEmpty) {
          prefetchPropRecord(parent, priority: priority);
        }
      }
    }, priority);
  }

  static Map<Object?, Object?>? _loadPropRecord(String path) =>
      (jsonDecode(File(path).readAsStringSync()) as Map)['root'] as Map?;

  /// A `.prop`'s values by key Symbol (16 hex), its parents merged under its
  /// own keys; null when the slice doesn't have it. Values are the slice's
  /// JSON (a handle is `{$handle, file}`, a range `{min, max}`).
  Map<String, Object?>? prop(String file) =>
      _props.putIfAbsent(lowerName(file), () => _prop(file, {}));

  Map<String, Object?>? _prop(String file, Set<String> seen) {
    if (!seen.add(lowerName(file))) return null;
    final f = _find('json/prop', '$file.json');
    if (f == null) return null;
    final set = _json(f.path.substring(root.length + 1))!['root'] as Map;
    final out = <String, Object?>{};
    for (final p in (set['parents'] as List? ?? const []).cast<Map>()) {
      if (p['file'] case final String parent when parent.isNotEmpty) {
        out.addAll(_prop(parent, seen) ?? const {});
      }
    }
    for (final p in (set['props'] as List? ?? const []).cast<Map>()) {
      out[(p['key'] as Map)[r'$sym'] as String] = p['value'];
    }
    return out;
  }

  /// [agent]'s value for property [key]: the scene's own keys for it, then
  /// its props in order (each with its parents).
  Object? agentValue(String agent, String key) {
    final a = this.agent(agent);
    return a == null ? null : agentValueOf(a, key);
  }

  /// The value of [key] from the entry [a] itself (no name lookup).
  Object? agentValueOf(SliceAgent a, String key) {
    final keys = (a.json['keys'] as Map?) ?? const {};
    final sym = symbolOf(key);
    if (keys.containsKey(key)) return keys[key];
    if (keys.containsKey(sym)) return keys[sym];
    for (final file in (a.json['props'] as List? ?? const []).cast<String>()) {
      final p = prop(file);
      if (p != null && p.containsKey(sym)) return p[sym];
    }
    return null;
  }

  /// The voice line with landb id [id].
  VoiceLine? lineById(int id) {
    for (final l in _allLines().values) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// The FMOD event path of a SoundEventData/Snapshot resource name.
  String? eventPath(String nameCrc) => _events[nameCrc];

  Map<String, Object?>? _json(String path) {
    final f = File('$root/$path');
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    } on Object catch (e) {
      throw FormatException('${f.path}: malformed JSON ($e)');
    }
  }

  /// [name] in [dir], exact or case-insensitive (Telltale names ignore case).
  /// A miss consults the folder's listing, read once per folder (a chore or
  /// animation folder holds thousands of files on the data drive).
  File? _find(String dir, String name) {
    final exact = File('$root/$dir/$name');
    if (exact.existsSync()) return exact;
    final index = _dirIndex[dir] ??= () {
      final d = Directory('$root/$dir');
      if (!d.existsSync()) return const <String, String>{};
      return {
        for (final f in d.listSync().whereType<File>())
          lowerName(f.uri.pathSegments.last): f.path,
      };
    }();
    final path = index[lowerName(name)];
    return path == null ? null : File(path);
  }

  final _dirIndex = <String, Map<String, String>>{};

  /// The slice's chore files (`x.chore`) whose lower-case names start with
  /// [prefix] (lower case), from the folder's listing (read once).
  List<String> choresWithPrefix(String prefix) {
    _find('json/chore', '');
    return [
      for (final MapEntry(:key, :value) in _dirIndex['json/chore']!.entries)
        if (key.startsWith(prefix) && key.endsWith('.chore.json'))
          File(value).uri.pathSegments.last.replaceFirst(
            RegExp(r'\.json$', caseSensitive: false),
            '',
          ),
    ];
  }

  static int _bytes(String path) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  static String _stem(String file) {
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }
}

/// A manifest scene entry.
class SliceScene {
  const SliceScene(this.name, this.kind, this.fscene, this.renderPriority);
  final String name;

  /// `3d`, `ui` or `logic` (null in single-scene slices before M0).
  final String? kind;

  /// `scenes/<stem>.fscene` for a 3D scene.
  final String? fscene;
  final int? renderPriority;
}
