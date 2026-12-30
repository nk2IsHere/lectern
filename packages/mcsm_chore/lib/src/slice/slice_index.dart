import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../clip/mouth_clips.dart';
import '../mix/mixer.dart';
import '../model/chore_changes.dart';
import '../model/line_fixes.dart';
import '../model/model.dart';
import '../model/symbol.dart';
import 'json_scan.dart';
import 'mapped_file.dart';
import 'voice_seconds.dart';

part 'slice_by_entry.dart';
part 'slice_cache.dart';
part 'slice_mesh_joints.dart';
part 'slice_records.dart';
part 'slice_skeletons.dart';
part 'slice_snap.dart';
part 'slice_types.dart';

/// A converted slice on disk (`mcsm slice` output), with cached loads.
class SliceIndex {
  /// A missing or malformed manifest is a [FormatException] naming it. Only a
  /// test gives [fixes] and [quickCuts].
  SliceIndex(this.root, {bool? fixes, bool? quickCuts})
    : fixes = fixes ?? PlayerMods.fixesOn(root),
      quickCuts = quickCuts ?? PlayerMods.quickCutsOn(root) {
    final f = sliceGameFile(root, 'manifest.json');
    if (f == null) {
      throw FormatException('$root/manifest.json: missing slice manifest');
    }
    // The agents' entries stay bytes until read (SliceAgent._lazy); every
    // other member decodes as before.
    final m = <String, Object?>{};
    var agentsRead = false;
    try {
      // Mapped, not read: the agents' entries stay bytes until read, and
      // the three isolates that index the slice share the file's pages.
      final scan = JsonScan(mappedFile(f));
      scan.members(0, (key, start, end) {
        // The symbols' names and the clip census are for tools.
        if (key == 'symbols' || key == 'audit') return;
        if (key != 'agents') {
          m[key] = scan.decode(start, end);
          return;
        }
        agentsRead = true;
        scan.elements(start, (s, e) => _addManifestAgent(scan, s, e));
      });
    } on FormatException catch (e) {
      throw FormatException('$f: malformed JSON ($e)');
    }
    // An episode of the game folder has its agents cooked from its records
    // (the cook's `cooked/agents.json`, as the manifest's `agents`).
    final cooked = sliceGameFile(root, 'cooked/agents.json');
    if (!agentsRead && cooked != null) {
      try {
        final scan = JsonScan(mappedFile(cooked));
        scan.elements(0, (s, e) => _addManifestAgent(scan, s, e));
      } on FormatException catch (e) {
        throw FormatException('$cooked: malformed JSON ($e)');
      }
    }
    sceneName = m['scene'] as String?;
    episodeSet = (m['profile'] as Map?)?['episodeSet'] as String?;
    resourceSets =
        (m['resourceSets'] ?? _recordFile('resource_sets.json')) as List? ??
        const [];
    engineApi = [
      for (final n
          in (m['engineApi'] ?? _recordFile('engine_api.json')) as List? ??
              const [])
        '$n',
    ];
    season = m['season'] as String? ?? sliceSeasonName(root);
    scenes = [
      for (final sc in (m['scenes'] as List? ?? const []).cast<Map>())
        (sc['name'] as String, (sc['renderPriority'] as num?)?.toInt()),
    ];
    sceneList = [
      for (final sc in (m['scenes'] as List? ?? const []).cast<Map>())
        SliceScene(
          sc['name'] as String,
          _artScenes.contains(lowerName(sc['name'] as String))
              ? '3d'
              : sc['kind'] as String?,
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
    } else {
      // An episode of the game folder: the files its walk reached, from
      // its assets.json (the entries with the walk's type).
      for (final e in sliceAssets(root)) {
        if (e['type'] == null) continue;
        if (e['source'] case final String n) _files[n.toLowerCase()] = n;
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

  /// Whether the mod Original Game Fixes applies to the slice, read as the
  /// index is made and the same for its whole life. The session and each view
  /// of the game make an index of their own as a session opens.
  final bool fixes;

  /// Whether that mod also lets a new shot show at once and not after the time
  /// for which the game holds the frame of the shot before. A recording and a
  /// snapshot give the value that they were made with before a chore loads.
  bool quickCuts;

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
    _keyEntry(agent, first: true);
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

  /// Every resource set description as this boot mounts it (the manifest's
  /// `resourceSets`).
  late final List<Object?> resourceSets;

  /// The Lua engine names the exe registers (the manifest's `engineApi`).
  late final List<String> engineApi;

  /// A record a slice made before the manifest held it kept in its own
  /// file ([manifestRecords]), decoded, or null.
  Object? _recordFile(String file) {
    final f = sliceGameFile(root, file);
    return f == null ? null : jsonDecode(f.readAsString());
  }

  /// The season the slice was cut from (the manifest's `season`; `s1` when
  /// it has none).
  late final String season;

  /// Whether this is an episode slice (its scenes have kinds, one `.fscene`
  /// per 3D scene).
  /// Read once (perf: a walk and a closure per ask, several a frame).
  late final bool isEpisode = sceneList.any((s) => s.kind == '3d');

  /// The main scene and the added ones, with their `Scene Render Priority`
  /// (null when unset): the manifest's `scenes`.
  late final List<(String, int?)> scenes;

  /// `MCSM_ART_SCENES=<scene>[,<scene>…]`: UI scenes read as 3D scenes, so
  /// a run shows one with its own camera when the game makes it the first
  /// drawn (offline renders of menu art from S1's `ui_diorama`). Never set
  /// in play.
  static final _artScenes = {
    for (final n in (Platform.environment['MCSM_ART_SCENES'] ?? '').split(','))
      if (n.trim().isNotEmpty) lowerName(n.trim()),
  };

  /// True in a run of `MCSM_ART_SCENES`, which renders layers of menu art.
  /// The shown 3D scene then leaves what it does not draw transparent, an
  /// agent whose `Render Color Write` is false draws depth only, and the
  /// window's picture keeps that alpha.
  static bool get artRender => _artScenes.isNotEmpty;

  /// The manifest's scenes with their kind (`3d`, `ui`, `logic`; null in
  /// older slices) and `.fscene`.
  late final List<SliceScene> sceneList;

  /// [scene]'s manifest entry whatever its case: the game and the lookahead
  /// name scenes in any case (a dialog's scene map, a script's `kScene`),
  /// while the slice's files keep the manifest's case, which a
  /// case-sensitive disk (Linux) requires.
  SliceScene? sceneEntry(String scene) => _sceneEntries[lowerName(scene)];
  late final Map<String, SliceScene> _sceneEntries = {
    for (final s in sceneList) lowerName(s.name): s,
  };

  final _byScene = <String, Map<String, SliceAgent>>{};

  /// The game's live agent for a (lower-case) name, when one is active: a
  /// name lookup then answers that agent's own entry (its scene's).
  SliceAgent? Function(int key)? get liveAgent => _liveAgent;
  set liveAgent(SliceAgent? Function(int key)? f) {
    _liveAgent = f;
    liveAgentReportsChanges = false;
    agentEpoch++;
  }

  SliceAgent? Function(int key)? _liveAgent;

  /// Set by [liveAgent]'s owner when it calls [liveAgentsChanged] whenever
  /// its answers may change (the player's game view): name lookups may then
  /// be cached per [agentEpoch] ([namesCacheable]).
  bool liveAgentReportsChanges = false;

  /// Bumped when a name may resolve to another entry: [addRuntimeAgent], a
  /// new [liveAgent], [liveAgentsChanged].
  int agentEpoch = 0;

  /// [liveAgent]'s answers may have changed.
  void liveAgentsChanged() => agentEpoch++;

  /// The snapshots read into the slice. A read sets [agentEpoch] back to
  /// the snapshot's.
  int snapReads = 0;

  /// Whether [agent]'s answer for a name holds while [agentEpoch] does.
  bool get namesCacheable => _liveAgent == null || liveAgentReportsChanges;

  final _agents = <String, SliceAgent>{};

  /// Each agent key's entry that a lookup by name answers, as [_agents]
  /// holds it, and whether [addRuntimeAgent] gave the key's name.
  final _keyEntries = <SliceAgent>[];
  final _runtimeKeys = <bool>[];
  final _keyOfLower = <String, int>{};
  final _keyOfExact = <String, int>{};
  bool _exactMisses = false;

  /// The number of agent keys.
  int get agentKeyCount => _keyEntries.length;

  /// The agent key of [name], equal for every name that lower-cases to the
  /// same string, or -1 when no entry has that name.
  int agentKey(String name) {
    final k = _keyOfExact[name];
    if (k != null) return k;
    return _agentKeyMiss(name);
  }

  int _agentKeyMiss(String name) {
    final k = _keyOfLower[lowerName(name)] ?? -1;
    if (k < 0) _exactMisses = true;
    return _keyOfExact[name] = k;
  }

  /// Gives [a] the key of its name, a new key for a new name. The first
  /// manifest entry of a name answers lookups by name, a run-time entry
  /// takes its name's lookups from the entries before it.
  void _keyEntry(SliceAgent a, {required bool first}) {
    final lower = lowerName(a.name);
    final k = _keyOfLower[lower];
    if (k == null) {
      a.key = _keyOfLower[lower] = _keyEntries.length;
      _keyEntries.add(a);
      _runtimeKeys.add(!first);
      // A name asked before it had an entry now has a key.
      if (_exactMisses) {
        _keyOfExact.clear();
        _exactMisses = false;
      }
      return;
    }
    a.key = k;
    if (!first) {
      _keyEntries[k] = a;
      _runtimeKeys[k] = true;
    }
  }

  /// Whether [addRuntimeAgent] made an agent whose name has [key].
  bool isRuntimeKey(int key) => _runtimeKeys[key];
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

  /// Clips let go at a shown scene's close ([loosenClips]), held weakly: one
  /// a running chore still holds is found again as itself; the rest go with
  /// the collector and are parsed again if asked for (a clip never changes
  /// once parsed). Each clip's last ask by the close count then.
  final _looseClips = <String, WeakReference<Clip>>{};

  /// Chores let go the same way ([loosenClips]), but those Lua changed
  /// ([ChoreData.edited]: game state on the object), and each chore's last
  /// ask by the close count.
  final _looseChores = <String, WeakReference<ChoreData>>{};
  final _choreAsked = <String, int>{};
  final _clipAsked = <String, int>{};
  int _clipEpoch = 0;

  // alloc-cold: a diagnostics line now and then.
  /// Its caches' sizes, for the player's memory census (MCSM_MEM_LOG).
  String get census =>
      'chores ${_chores.length} (+${_looseChores.length} let go, '
      '${_alive(_looseChores)} alive), clips ${_clips.length} '
      '(+${_looseClips.length} let go, ${_alive(_looseClips)} alive), '
      'skeletons '
      '${_skeletons.length}, agents ${_agents.length}, props ${_props.length}, '
      'records ${_records.length}, unused ${_unused.length} '
      '(${unusedBytes >> 20} MB)';

  // alloc-cold: the census's count.
  static int _alive(Map<String, WeakReference<Object>> m) =>
      m.values.where((w) => w.target != null).length;

  // --- Prefetch -------------------------------------------------------------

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

  /// The pool's future of each prefetch in [_inflight] that parses a chore
  /// or a clip, which a synchronous ask runs here while it waits.
  final _queuedRuns = <String, Future<Object?>>{};

  /// Prefetched entries the game hasn't asked for yet (`<kind> <key>` →
  /// their file's bytes): what [evict] may drop. A synchronous getter's
  /// answer is the game's from then on and is never dropped.
  final _unused = <String, int>{};

  /// Each [_unused] entry's prefetch, by the shown-scene close count then
  /// ([unusedBefore]).
  final _unusedAt = <String, int>{};

  /// The bytes of the files behind the [_unused] entries (the preload
  /// budget's measure).
  int unusedBytes = 0;

  /// In-flight prefetches dropped before they landed.
  final _dropped = <String>{};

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
      () => _find('json/chore', '$file.json'),
      _choreLoader(_changes[key], fixes: fixes, quickCuts: quickCuts),
      priority,
    );
  }

  /// The worker's closure, built outside any instance method: a closure
  /// made in one captures the method's context, and with it this index,
  /// which would be sent to the worker (and hangs).
  static T? Function() _job<T>(T? Function(GameFile f) load, GameFile f) =>
      () => load(f);

  // alloc-cold: once per chore that is prefetched.
  static ChoreData? Function(GameFile f) _choreLoader(
    List<ChoreChange>? changes, {
    required bool fixes,
    required bool quickCuts,
  }) =>
      (f) => ChoreData.load(
        f,
        changes: changes,
        fixes: fixes,
        quickCuts: quickCuts,
      );
  static Clip? _loadClip(GameFile f) => Clip.load(f);

  /// [SliceIndex.propClip]'s parse, named as it names the clip (built in a
  /// static method: the closure holds only the name).
  static Clip? Function(GameFile f) _propLoader(String name) => (f) {
    try {
      return Clip.sidecarOnly(
        name,
        jsonFromBytes(f.bytes()) as Map<String, Object?>,
      );
    } on Object catch (e) {
      throw FormatException('$f: bad prop clip ($e)');
    }
  };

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

  /// Agent lookup is case-insensitive ([INF]): [scene]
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
    if (scene != null) {
      final s = _byScene[lowerName(scene)]?[lowerName(name)];
      if (s != null) return s;
    }
    final k = agentKey(name);
    return k < 0 ? null : agentOfKey(k);
  }

  /// The entry that a lookup by a name of [key] answers, as [agent] does
  /// without a scene.
  SliceAgent? agentOfKey(int key) {
    final resolver = _liveAgent;
    final first = _keyEntries[key];
    if (resolver == null) return first;
    final live = resolver(key);
    if (live != null) return live;
    return _isThreeD(first.scene) ? null : first;
  }

  late final Set<String> _threeD = {
    for (final s in sceneList)
      if (s.kind == '3d') lowerName(s.name),
  };
  bool _isThreeD(String? scene) =>
      scene != null && _threeD.contains(lowerName(scene));

  /// An agent the game creates at run time (Lua `AgentCreate`, e.g. the
  /// look-at targets): [json] has the manifest entry's shape (`kind`,
  /// `attachAgent`, `translation`, `rotation`, `props`, `skeleton`: the
  /// stem of its prop's `Skeleton File`). It resolves like a scene agent
  /// from now on, so chores keep its tracks.
  SliceAgent addRuntimeAgent(String name, Map<String, Object?> json) {
    final a = SliceAgent(
      name,
      json['kind'] as String? ?? '',
      switch (json['skeleton']) {
        final String f => _stem(f),
        _ => null,
      },
      {...json, 'name': name},
    );
    _agents[lowerName(name)] = a;
    _keyEntry(a, first: false);
    (_byScene[lowerName(a.scene ?? '')] ??= {})[lowerName(name)] = a;
    _manifestCount ??= _all.length;
    _all.add(a..index = _all.length);
    agentEpoch++;
    return a;
  }

  // --- Snapshots ----------------------------------------------------------

  /// The chores the game made at run time ([putChore]), by key.
  final _putChores = <String>{};

  Map<ChoreData, String>? _choreKeys;
  Map<Clip, String>? _clipKeys;
  Map<SkeletonData, String>? _skeletonKeys;

  /// Whether [name] was added by [addRuntimeAgent] (no scene node).
  bool isRuntimeAgent(String name) {
    final k = agentKey(name);
    return k >= 0 && _runtimeKeys[k];
  }

  SkeletonData? skeleton(String stem) {
    // A hit allocates nothing: the loading closure lives in another method
    // (a closure capturing a local gives its whole function a context on
    // every call; read per agent per pass each frame).
    final hit = _skeletons[stem];
    if (hit != null || _skeletons.containsKey(stem)) return hit;
    return _skeletons[stem] = _loadSkeleton(stem);
  }

  SkeletonData? _loadSkeleton(String stem) =>
      _timed('skeleton', stem, () => _skeleton(stem));

  /// The agents of [scene] (its manifest entries and runtime ones).
  Iterable<SliceAgent> sceneAgents(String scene) =>
      _byScene[lowerName(scene)]?.values ?? const [];

  /// Every lazy load's cost: kind (`chore`, `clip`, `skeleton`, `prop`),
  /// name and ms. The player's profiler records them; loads during play are
  /// what preloading removes.
  void Function(String kind, String name, double ms)? onLoad;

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
    if (_choreAsked[key] != _clipEpoch) _choreAsked[key] = _clipEpoch;
    final had = _chores[key];
    if (had != null) return had;
    if (_chores.containsKey(key)) return null;
    return _chores[key] = _reviveChore(key) ?? _parseChore(file, key);
  }

  // alloc-cold: a chore's first ask, or one asked again after it went.
  ChoreData? _parseChore(String file, String key) => _timed('chore', key, () {
    if (_runHere<ChoreData>('chore $key') case (:final value)) {
      if (value != null) _landed(value);
      return value;
    }
    final f = _find('json/chore', '$file.json');
    if (f == null) return _choreOfLine(file);
    final chore = ChoreData.load(
      f,
      changes: _changes[key],
      fixes: fixes,
      quickCuts: quickCuts,
    );
    _landed(chore);
    return chore;
  });

  /// The changes of the player's mods to the chores and clips, by the file in
  /// lower case.
  late final Map<String, List<ChoreChange>> _changes = choreChangesOf(
    root,
    _logOnce,
  );

  // alloc-cold: a clip's load.
  /// Applies the changes of the player's mods to [clip], just parsed, whose
  /// key ends in its file.
  Clip? _changedClip(String key, Clip? clip) {
    if (clip == null || _changes.isEmpty) return clip;
    final changes = _changes[key.substring(key.indexOf('/') + 1)];
    if (changes != null) applyClipChanges(clip, changes).forEach(_logOnce);
    return clip;
  }

  /// Takes a line for each change of a mod that did not fit its chore and
  /// for each file of changes with a mistake.
  void Function(String line)? onLeftOut;
  final _logged = <String>{};

  void _logOnce(String line) {
    if (_logged.add(line)) onLeftOut?.call(line);
  }

  // alloc-cold: a chore's load.
  /// Finishes [chore], just parsed here or on a worker.
  void _landed(ChoreData chore) {
    chore.leftOut.forEach(_logOnce);
    if (fixes) giveLinesTheirRecordings(chore, _spokenSeconds);
  }

  /// The chore file whose master cut is named [name], else null. A master
  /// cut is an embedded chore (`Chore::GetMasterCut`): the exe plays it for
  /// its file and `ControllerGetChore` answers it, a chore of its own that
  /// `ResourceGetName` can't name and whose `ChoreGetBaseChore` is the file
  /// [ORACLE ep106 freerun_tilingStageOne]. It is named by its `mName`, which
  /// in every S1 chore is `(<pass>) <file>` (e.g. "(Action Timing Pass)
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
    _askClip(key);
    final had = _clips[key];
    if (had != null || _clips.containsKey(key)) return had;
    return _clips[key] =
        _reviveClip(key) ??
        _changedClip(key, _parseClip(stem, anm, key) ?? _mouthClip(anm));
  }

  /// The mouths of the player's mods by the number of the voice line.
  late final Map<int, ModMouth> _mouths = mouthsOf(root, _logOnce);

  // alloc-cold: once per voice line without a clip of its own.
  /// The mouth that a mod gives the voice line of [anm], if any.
  Clip? _mouthClip(String anm) => switch (int.tryParse(_stem(anm))) {
    final line? when _mouths[line] != null => mouthClip(_mouths[line]!),
    _ => null,
  };

  // alloc-cold: a clip's first ask, or one asked again after it went.
  Clip? _parseClip(String stem, String anm, String key) =>
      _timed('clip', key, () {
        if (_runHere<Clip>('clip $key') case (:final value)) {
          return value?..settle();
        }
        final f = _find('animations/$stem', '${_stem(anm)}.glb');
        return f == null
            ? _retargetedClip(stem, anm)
            : Clip.load(f, native: true);
      });

  // alloc-cold: once per (clip, skeleton) the slice lacks, then cached.
  /// [anm]'s clip for [stem] made from its copy for another skeleton, when
  /// the slice converted none for [stem]: the exe plays an animation on any
  /// skeleton, by bone name, so a chore the slicer bound elsewhere (one the
  /// Lua plays on an agent it picks) still plays. The copy whose skeleton
  /// held the most of [stem]'s bones the animation moves is taken; null when
  /// no copy moves a joint of [stem].
  Clip? _retargetedClip(String stem, String anm) {
    final sk = skeleton(stem);
    if (sk == null) return null;
    Clip? best;
    var missing = 0;
    for (final dir in _clipFolders()) {
      if (lowerName(dir) == lowerName(stem)) continue;
      final f = _find('animations/$dir', '${_stem(anm)}.glb');
      if (f == null) continue;
      final c = Clip.load(f);
      if (!c.pose.keys
          .followedBy(c.additive.keys)
          .any((j) => sk.indexOf(j) != null)) {
        continue;
      }
      final m = c.unboundBones.where((b) => sk.indexOf(b) != null).length;
      if (best != null && m >= missing) continue;
      best = c;
      missing = m;
      if (m == 0) break;
    }
    if (best == null) return null;
    final out = retargetClip(
      best,
      sk.names,
      [for (final j in sk.joints) j.rest],
      [for (final j in sk.joints) j.animTranslationScale],
    );
    if (missing > 0) retargetGaps['$stem/${lowerName(anm)}'] = missing;
    return out..settle();
  }

  // alloc-cold: once per slice.
  /// The skeletons that have clips. The session reads them in its boot frames,
  /// as a later step must not read a folder ([readClipFolders]).
  List<String> _clipFolders() => _clipDirs ??= () {
    final out = <String>[];
    for (final e in sliceEntries(root, 'animations')) {
      if (e.file != null) continue;
      final n = e.rel.substring(e.rel.lastIndexOf('/') + 1);
      if (n != '_props') out.add(n);
    }
    return out..sort();
  }();

  List<String>? _clipDirs;

  /// Reads ahead what a clip that is not there asks for.
  void readClipFolders() => _clipFolders();

  /// Clips made by [_retargetedClip] from a copy whose skeleton lacked some
  /// of the target's bones the animation moves: `<stem>/<anm>` → how many.
  final retargetGaps = <String, int>{};

  /// [anm]'s prop clip (`animations/_props/<clip>.json`, sidecar only): the
  /// clip of a skeleton-less agent.
  Clip? propClip(String anm) {
    final key = '_props/${lowerName(anm)}';
    _used('clip', key);
    _askClip(key);
    final had = _clips[key];
    if (had != null || _clips.containsKey(key)) return had;
    return _clips[key] =
        _reviveClip(key) ?? _changedClip(key, _parsePropClip(anm, key));
  }

  // alloc-cold: a prop clip's first ask, or one asked again after it went.
  Clip? _parsePropClip(String anm, String key) => _timed('clip', key, () {
    if (_runHere<Clip>('clip $key') case (:final value)) {
      return value?..settle();
    }
    return _propClip(anm);
  });

  /// The voice line whose `mResName` is [nameCrc] (16-hex).
  VoiceLine? line(String nameCrc) => _allLines()[nameCrc];

  final _props = <String, Map<String, Object?>?>{};

  /// Records parsed ahead and not asked for yet, and the records asked for.
  final _records = <String, Map<Object?, Object?>>{};
  final _recordsAsked = <String>{};

  /// A `.prop`'s values by key Symbol (16 hex), its parents merged under its
  /// own keys; null when the slice doesn't have it. Values are the slice's
  /// JSON (a handle is `{$handle, file}`, a range `{min, max}`).
  Map<String, Object?>? prop(String file) {
    final key = lowerName(file);
    final p = _props[key];
    if (p != null || _props.containsKey(key)) return p;
    return _props[key] = _readProp(file);
  }

  // alloc-cold: a prop's first read.
  Map<String, Object?>? _readProp(String file) => _prop(file, {});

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
    final props = a.json['props'] as List? ?? const [];
    for (var i = 0; i < props.length; i++) {
      final p = prop(props[i] as String);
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

  /// The FMOD event path of a SoundEventData/Snapshot resource name: the
  /// manifest's references where a slice still has them, else the strings
  /// bank's table (`audio/event_symbols.json`, which holds every one).
  String? eventPath(String nameCrc) =>
      _events[nameCrc] ?? _eventSymbols[nameCrc.toLowerCase()];

  late final Map<String, String> _eventSymbols = () {
    final f = sliceGameFile(root, 'audio/event_symbols.json');
    if (f == null) return const <String, String>{};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(f.readAsString()) as Map).entries)
        '$key'.toLowerCase(): '$value',
    };
  }();

  /// A voice recording's file name in `audio/voice/` for its stem: S1's
  /// slices hold `<stem>.mp3`, S2's (whose voice bank remuxes to Ogg)
  /// `<stem>.ogg`; the one the slice has, `.mp3` when neither is there.
  String voiceFile(String stem) => _voiceFiles[stem] ??=
      sliceGameFile(root, 'audio/voice/$stem.mp3') != null ||
          sliceGameFile(root, 'audio/voice/$stem.ogg') == null
      ? '$stem.mp3'
      : '$stem.ogg';
  final _voiceFiles = <String, String>{};

  /// Whether the slice holds a recording for the voice [stem].
  bool hasVoice(String stem) => _hasVoice[stem] ??=
      sliceGameFile(root, 'audio/voice/$stem.mp3') != null ||
      sliceGameFile(root, 'audio/voice/$stem.ogg') != null;
  final _hasVoice = <String, bool>{};

  Map<String, Object?>? _json(String path) =>
      _jsonAt(sliceGameFile(root, path));

  /// The JSON object in [f] (found already: [_find]), or null.
  Map<String, Object?>? _jsonAt(GameFile? f) {
    if (f == null) return null;
    try {
      return jsonDecode(f.readAsString()) as Map<String, Object?>;
    } on Object catch (e) {
      throw FormatException('$f: malformed JSON ($e)');
    }
  }

  /// [name] in [dir], or null. Telltale names ignore case, and so does the lookup
  /// in each overlay. A name that is not there needs no listing of the folder,
  /// which takes up to 0.3 s for the thousands of files of one.
  GameFile? _find(String dir, String name) => sliceGameFile(root, '$dir/$name');

  /// The files of `json/chore` by lower-cased name ([choresWithPrefix]).
  Map<String, GameFile>? _choreFiles;

  /// [SliceIndexMeshJoints.meshJoints] per agent entry, with the skeleton it
  /// was made for, and the meshes' bone lists by lower-cased stem.
  final _meshJoints = Expando<(SkeletonData, List<bool>?)>('mesh joints');
  final _meshBoneSets = <String, Set<String>>{};

  static String _stem(String file) {
    final dot = file.lastIndexOf('.');
    return dot < 0 ? file : file.substring(0, dot);
  }
}
