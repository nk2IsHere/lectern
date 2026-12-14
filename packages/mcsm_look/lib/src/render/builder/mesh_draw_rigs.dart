part of 'mesh_draws.dart';

/// The frame's cinematic rigs by the Symbol `Render CinLight Rig` holds:
/// the rig agent's keys and its key, fill and rim light agents (each named
/// by a `CinRig - Light Agent …` Symbol). (formats/s2/lighting.md
/// "Cinematic light rigs") One finder per view's caches, begun each frame
/// (perf: a set of closures and a map per view a frame).
final class _RigFinder {
  /// The frame it finds for ([begin]) and its rigs by name.
  BuildFrame? _f;
  final _cache = KeptMap<String, CinRig?>();

  /// The agents by Symbol, made again when the source's list is another (a
  /// source that keeps its agents gives the same list while its scene's
  /// entries hold).
  List<SceneAgent>? _listOf;
  final _bySymbol = <String, SceneAgent>{};

  /// The count of frames begun. [_rigAt] holds per rig agent number the
  /// frame that its rig in [_rigMade] was made or kept in ([_rigOfAgent]).
  int _frames = 0;
  // alloc: once per frame caches
  final _rigAt = <int>[];
  // alloc: once per frame caches
  final _rigMade = <CinRig?>[];

  void begin(BuildFrame f) {
    _f = f;
    _cache.clear();
    _frames++;
  }

  Map<String, SceneAgent> _agents() {
    final list = _f!.source.agents;
    if (!identical(list, _listOf)) {
      _listOf = list;
      _bySymbol.clear();
      for (var i = 0; i < list.length; i++) {
        _bySymbol[_symbolOf(list[i].name)] = list[i];
      }
    }
    return _bySymbol;
  }

  SceneAgent? find(Object? v) => switch (v) {
    {r'$sym': final String h} => _agents()[symbolHex(h)],
    final String n => _agents()[_symbolOf(n)],
    _ => null,
  };

  /// The rig the Symbol [v] names, made or kept once a frame per rig.
  CinRig? rigOf(Object? v) => _rigOfAgent(find(v));

  /// The rig of [k]'s agent ([rigOf] of its `Render CinLight Rig`), its rig
  /// agent found again only when the source gives another agent list.
  CinRig? rigOfKeys(_AgentKeys k) {
    final list = _f!.source.agents;
    if (!identical(k._rigList, list)) {
      k
        .._rigList = list
        .._rigAgent = find(k.rig);
    }
    return _rigOfAgent(k._rigAgent);
  }

  CinRig? _rigOfAgent(SceneAgent? rig) {
    if (rig == null || !rig.visible) return null;
    final id = rig.id;
    if (id < 0) {
      final had = _cache[rig.name];
      if (had != null || _cache.containsKey(rig.name)) return had;
      return _cache[rig.name] = _keptOrMake(rig);
    }
    if (id < _rigAt.length && _rigAt[id] == _frames) return _rigMade[id];
    if (id >= _rigAt.length) _grow(id);
    final made = _keptOrMake(rig);
    _rigAt[id] = _frames;
    _rigMade[id] = made;
    return made;
  }

  // alloc-cold: a rig agent's number past the lists' length
  void _grow(int id) {
    final n = id + 1 > _rigAt.length * 2 ? id + 1 : _rigAt.length * 2;
    _rigAt.addAll(List.filled(n - _rigAt.length, -1));
    _rigMade.length = n;
  }

  // Last frame's rig again while the rig and its lights are the same
  // agents with the same keys (perf: a rig, its lights, their closures and
  // stamp lists per rig a frame; a light reads its agent's rotation when
  // used, so a moved light needs no new rig).
  CinRig? _keptOrMake(SceneAgent rig) {
    final f = _f!;
    final kept = _keptRigs[f.memory] ??= {};
    final had = kept[rig.name];
    if (had != null && had.holds(rig, this, f.source.agents)) {
      // The same rig: its lights may have turned since.
      final r = had.rig;
      r.key?.reread();
      r.fill?.reread();
      r.rim?.reread();
      return r;
    }
    final found = List<SceneAgent?>.filled(3, null);
    final made = _make(f, rig, found);
    if (made != null && made.stamp != null) {
      kept[rig.name] = _KeptRig(rig, made, found).._list = f.source.agents;
    } else {
      kept.remove(rig.name);
    }
    return made;
  }

  // A rig's lights (the miss path). [found]: the light agents it found, by
  // slot.
  CinRig? _make(BuildFrame f, SceneAgent rig, List<SceneAgent?> found) {
    // The rig's light agents and whether each is on, read again only
    // when the agents' keys change (agentMemo).
    final named = agentMemo(
      f,
      rig,
      'cin rig lights',
      () => [for (final slot in _lightSlots) rig.keys(slot)],
    );
    // The rig's and its lights' keys as of now (CinRig.stamp).
    List<Object?>? stamp = [rig.keysSet, rig.keysVersion];
    CinLight? light(int i) {
      final a = found[i] = find(named[i]);
      stamp?.addAll([a?.keysSet, a?.keysVersion]);
      if (a == null) return null;
      if (a.keysVersion == null) stamp = null;
      final on = agentMemo(
        f,
        a,
        'cin light on',
        () => a.keys('CinLight - Enabled') != false,
      );
      return on ? CinLight.placed(a.keys, () => a.rotation) : null;
    }

    final key = light(0), fill = light(1), rim = light(2);
    if (rig.keysVersion == null) stamp = null;
    return CinRig(
      rig.keys,
      key,
      fill,
      rim,
      stamp: stamp,
      name: rig.name,
      // Read again only when the rig's keys change.
      envIntensity: agentMemo(
        f,
        rig,
        'cin rig env',
        () => ucrt.r32(keyFloat(rig.keys, 'CinRig - Intensity EnvLight', 0)),
      ),
    );
  }
}

/// The rigs as last made, by the frame memory and rig name.
final _keptRigs = Expando<Map<String, _KeptRig>>('kept cin rigs');

/// A rig as made with a [CinRig.stamp] (the rig's key set and version,
/// then each light's), from [agent] and the light agents [lights].
final class _KeptRig {
  _KeptRig(this.agent, this.rig, this.lights) : stamp = rig.stamp!;
  final SceneAgent agent;
  final CinRig rig;
  final List<SceneAgent?> lights;
  final List<Object?> stamp;

  /// The agent list that [lights] were last found in.
  Object? _list;

  /// Whether [now] and the light agents its keys give are the agents this
  /// was made from, their keys unchanged. The lights are found again only
  /// in another agent list [list]. The rig's keys, which give the lights'
  /// names, hold.
  bool holds(SceneAgent now, _RigFinder finder, Object list) {
    if (!identical(now, agent) ||
        now.keysVersion == null ||
        !identical(now.keysSet, stamp[0]) ||
        now.keysVersion != stamp[1]) {
      return false;
    }
    final found = identical(list, _list);
    for (var i = 0; i < 3; i++) {
      final a = found ? lights[i] : finder.find(now.keys(_lightSlots[i]));
      if (!identical(a, lights[i])) return false;
      if (a != null &&
          (a.keysVersion == null ||
              !identical(a.keysSet, stamp[2 + i * 2]) ||
              a.keysVersion != stamp[3 + i * 2])) {
        return false;
      }
    }
    _list = list;
    return true;
  }
}

const _lightSlots = [
  'CinRig - Light Agent Key',
  'CinRig - Light Agent Fill',
  'CinRig - Light Agent Rim',
];

/// An agent name's Symbol, hashed once per name.
String _symbolOf(String name) => _symbols[name] ??= symbolConcat(_zero16, name);

final _symbols = <String, String>{};

/// The quality-0 entries of an agent's `Render Scene Lightmap Data` by
/// mesh file name.
Map<String, LightmapEntry> _lightmaps(KeyValue keys) {
  final v = keys('Render Scene Lightmap Data');
  if (v is! Map) return const {};
  final out = <String, LightmapEntry>{};
  for (final e in (v['mEntries'] as List? ?? const []).cast<Map>()) {
    if (e['mLightQuality'] != 0) continue;
    List<double> d(String k) => [
      for (final x in e[k] as List) (x as num).toDouble(),
    ];
    out[(e['mMeshName'] as Map)['name'] as String] = LightmapEntry(
      d('mTextureScale'),
      d('mTextureOffset'),
      e['mTexturePage'] as int,
    );
  }
  return out;
}

/// The scene's lightmap atlas of [page] at quality 0: its
/// T3LightSceneInternalData (scene key 196a7bbc07302422) page's texture.
String? _atlas(BuildFrame f, int page) {
  final pages = _atlases[f] ??= {};
  return pages.containsKey(page)
      ? pages[page]
      : pages[page] = _atlasOf(f, page);
}

final _atlases = Expando<Map<int, String?>>('s2 lightmap atlases');

String? _atlasOf(BuildFrame f, int page) {
  final v = f.source.sceneKeys('196a7bbc07302422');
  if (v is! Map) return null;
  final q = v['mEntryForQuality[0]'];
  if (q is! Map) return null;
  final pages = q['mLightmapPages'] as List? ?? const [];
  if (page >= pages.length) return null;
  final file = ((pages[page] as Map)['mhTextureAtlas'] as Map?)?['file'];
  return file is String ? _stem(file) : null;
}

String _stem(String file) {
  final dot = file.lastIndexOf('.');
  return dot < 0 ? file : file.substring(0, dot);
}
