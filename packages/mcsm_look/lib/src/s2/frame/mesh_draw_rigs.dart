part of 'mesh_draws.dart';

/// The frame's cinematic rigs by the Symbol `Render CinLight Rig` holds:
/// the rig agent's keys and its key, fill and rim light agents (each named
/// by a `CinRig - Light Agent …` Symbol). (formats/s2/lighting.md
/// "Cinematic light rigs")
S2CinRig? Function(Object?) _rigs(S2Frame f) {
  // Made on the first rig asked for (most agents name none), once a frame
  // for both collections.
  Map<String, S2SceneAgent> bySymbol() =>
      _bySymbol[f] ??= {for (final a in f.source.agents) _symbolOf(a.name): a};
  S2SceneAgent? find(Object? v) => switch (v) {
    {r'$sym': final String h} => bySymbol()[s2Hex64(h)],
    final String n => bySymbol()[_symbolOf(n)],
    _ => null,
  };
  final cache = <String, S2CinRig?>{};
  return (Object? v) {
    final rig = find(v);
    if (rig == null || !rig.visible) return null;
    return cache.putIfAbsent(rig.name, () {
      // The rig's light agents and whether each is on, read again only
      // when the agents' keys change (s2AgentMemo).
      final named = s2AgentMemo(
        f,
        rig,
        'cin rig lights',
        () => [for (final slot in _lightSlots) rig.keys(slot)],
      );
      // The rig's and its lights' keys as of now (S2CinRig.stamp).
      List<Object?>? stamp = [rig.keysSet, rig.keysVersion];
      S2CinLight? light(int i) {
        final a = find(named[i]);
        stamp?.addAll([a?.keysSet, a?.keysVersion]);
        if (a == null) return null;
        if (a.keysVersion == null) stamp = null;
        final on = s2AgentMemo(
          f,
          a,
          'cin light on',
          () => a.keys('CinLight - Enabled') != false,
        );
        return on ? S2CinLight.placed(a.keys, () => a.rotation) : null;
      }

      final key = light(0), fill = light(1), rim = light(2);
      if (rig.keysVersion == null) stamp = null;
      return S2CinRig(
        rig.keys,
        key,
        fill,
        rim,
        stamp: stamp,
        // Read again only when the rig's keys change.
        envIntensity: s2AgentMemo(
          f,
          rig,
          'cin rig env',
          () => ucrt.r32(s2Float(rig.keys, 'CinRig - Intensity EnvLight', 0)),
        ),
      );
    });
  };
}

const _lightSlots = [
  'CinRig - Light Agent Key',
  'CinRig - Light Agent Fill',
  'CinRig - Light Agent Rim',
];

final _bySymbol = Expando<Map<String, S2SceneAgent>>('s2 agents by symbol');

/// An agent name's Symbol, hashed once per name.
String _symbolOf(String name) =>
    _symbols[name] ??= s2SymbolConcat(_zero16, name);

final _symbols = <String, String>{};

/// The quality-0 entries of an agent's `Render Scene Lightmap Data` by
/// mesh file name.
Map<String, S2LightmapEntry> _lightmaps(S2KeyValue keys) {
  final v = keys('Render Scene Lightmap Data');
  if (v is! Map) return const {};
  final out = <String, S2LightmapEntry>{};
  for (final e in (v['mEntries'] as List? ?? const []).cast<Map>()) {
    if (e['mLightQuality'] != 0) continue;
    List<double> d(String k) => [
      for (final x in e[k] as List) (x as num).toDouble(),
    ];
    out[(e['mMeshName'] as Map)['name'] as String] = S2LightmapEntry(
      d('mTextureScale'),
      d('mTextureOffset'),
      e['mTexturePage'] as int,
    );
  }
  return out;
}

/// The scene's lightmap atlas of [page] at quality 0: its
/// T3LightSceneInternalData (scene key 196a7bbc07302422) page's texture.
String? _atlas(S2Frame f, int page) {
  final pages = _atlases[f] ??= {};
  return pages.containsKey(page)
      ? pages[page]
      : pages[page] = _atlasOf(f, page);
}

final _atlases = Expando<Map<int, String?>>('s2 lightmap atlases');

String? _atlasOf(S2Frame f, int page) {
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
