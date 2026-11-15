part of 'mesh_draws.dart';

/// The frame's cinematic rigs by the Symbol `Render CinLight Rig` holds:
/// the rig agent's keys and its key, fill and rim light agents (each named
/// by a `CinRig - Light Agent …` Symbol). (formats/s2/lighting.md
/// "Cinematic light rigs")
CinRig? Function(Object?) _rigs(BuildFrame f) {
  // Made on the first rig asked for (most agents name none), by the agents
  // list: a source that keeps its agents gives the same list while its
  // scene's entries hold, and the map with it (perf).
  Map<String, SceneAgent> bySymbol() =>
      _bySymbol[f] ??= _byList[f.source.agents] ??= {
        for (final a in f.source.agents) _symbolOf(a.name): a,
      };
  SceneAgent? find(Object? v) => switch (v) {
    {r'$sym': final String h} => bySymbol()[symbolHex(h)],
    final String n => bySymbol()[_symbolOf(n)],
    _ => null,
  };
  final cache = <String, CinRig?>{};
  // A rig's lights, made once a frame per rig (a function made once, not a
  // closure per lookup: putIfAbsent's captured the rig, a context per call).
  CinRig? make(SceneAgent rig) {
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
      final a = find(named[i]);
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
      // Read again only when the rig's keys change.
      envIntensity: agentMemo(
        f,
        rig,
        'cin rig env',
        () => ucrt.r32(keyFloat(rig.keys, 'CinRig - Intensity EnvLight', 0)),
      ),
    );
  }

  return (Object? v) {
    final rig = find(v);
    if (rig == null || !rig.visible) return null;
    final had = cache[rig.name];
    if (had != null || cache.containsKey(rig.name)) return had;
    return cache[rig.name] = make(rig);
  };
}

const _lightSlots = [
  'CinRig - Light Agent Key',
  'CinRig - Light Agent Fill',
  'CinRig - Light Agent Rim',
];

final _bySymbol = Expando<Map<String, SceneAgent>>('s2 agents by symbol');
final _byList = Expando<Map<String, SceneAgent>>('s2 agents by symbol, list');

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
