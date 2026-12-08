part of 'slice_job.dart';

/// An episode's scenes, from its data: the 3D
/// scenes of `logic_game_locations.prop` "Script to Scene Map" in map
/// order, the dialog → scene map, and the main scene (the scene of the
/// set config's "Episode - First Script").
class EpisodeScenes {
  EpisodeScenes(this.main, this.scenes, this.dialogs, [this.chainScenes]);
  final String main;
  final List<String> scenes;
  final Map<String, String> dialogs;

  /// Dialog → the scenes its node chains preload ("Preload - Scene for
  /// Node Chain", SceneLoader.lua): Ep102's recap adds the Ep101 scenes
  /// (adv_townFairHall101.scene, …) one chain at a time.
  final Map<String, List<String>>? chainScenes;
}

/// The String values of [key] in every PropertySet inside [o] (a dialog's
/// node user props), in stream order.
void _propStrings(Object? o, int key, List<String> out) {
  switch (o) {
    case final MetaPropertySet p:
      for (final g in p.groups) {
        for (final (k, v) in g.entries) {
          if (k == key && v is String) out.add(v);
          _propStrings(v, key, out);
        }
      }
      _propStrings(p.embedded, key, out);
    case final MetaObject m:
      for (final v in m.fields.values) {
        _propStrings(v, key, out);
      }
      for (final v in m.extra.values) {
        _propStrings(v, key, out);
      }
    case final List l:
      for (final v in l) {
        _propStrings(v, key, out);
      }
    case final MetaMap m:
      for (final (k, v) in m.entries) {
        _propStrings(k, key, out);
        _propStrings(v, key, out);
      }
  }
}

/// A String → String map of `logic_game_locations.prop` ([key]), through
/// its prop chain; null when the mount lacks the prop.
Map<String, String>? _locationMap(
  Object? Function(String name) root,
  String? Function(int crc) nameOf,
  String key,
) {
  final locations = root('logic_game_locations.prop');
  if (locations is! MetaPropertySet) return null;
  MetaPropertySet? load(int crc) {
    final n = nameOf(crc);
    final r = n == null ? null : root(n);
    return r is MetaPropertySet ? r : null;
  }

  return {
    if (PropChain(load).lookup(locations, key)?.value case final MetaMap m)
      for (final (k, v) in m.entries)
        if (k is String && v is String) k: v,
  };
}

/// The boot's "Dialog to Scene Map": each dialog's scene (empty when the
/// mount lacks the location map).
Map<String, String> dialogSceneMap(
  Object? Function(String name) root,
  String? Function(int crc) nameOf,
) => _locationMap(root, nameOf, 'Dialog to Scene Map') ?? const {};

/// [EpisodeScenes] of [set], or null when the mount lacks the location map.
EpisodeScenes? episodeScenes(
  Object? Function(String name) root,
  String? Function(int crc) nameOf,
  String set,
) {
  MetaPropertySet? load(int crc) {
    final n = nameOf(crc);
    final r = n == null ? null : root(n);
    return r is MetaPropertySet ? r : null;
  }

  final chain = PropChain(load);
  Map<String, String> mapOf(String key) =>
      _locationMap(root, nameOf, key) ?? const {};
  if (root('logic_game_locations.prop') is! MetaPropertySet) return null;
  final scripts = mapOf('Script to Scene Map');
  final scenes = <String>[];
  for (final s in scripts.values) {
    if (!scenes.any((x) => x.toLowerCase() == s.toLowerCase())) scenes.add(s);
  }
  if (scenes.isEmpty) return null;
  final config = root('$set.prop');
  final first = config is MetaPropertySet
      ? chain.lookup(config, 'Episode - First Script')?.value
      : null;
  final main = first is String
      ? scripts.entries
            .where((e) => e.key.toLowerCase() == first.toLowerCase())
            .map((e) => e.value)
            .firstOrNull
      : null;
  final dialogs = mapOf('Dialog to Scene Map');
  // Scenes a dialog's node chains preload and add (SceneLoader_Init reads
  // "Preload - Scene for Node Chain" off each "Cutscenes" chain head and
  // SceneAdds them in turn): 3D scenes of the episode too.
  final preloadKey = crc64OfName('Preload - Scene for Node Chain');
  final chainScenes = <String, List<String>>{};
  for (final d in dialogs.keys) {
    final named = <String>[];
    _propStrings(root(d), preloadKey, named);
    for (var n in named) {
      if (n.isEmpty) continue;
      if (!n.toLowerCase().endsWith('.scene')) n = '$n.scene';
      if (root(n) == null) continue;
      final list = chainScenes[d] ??= [];
      if (!list.any((x) => x.toLowerCase() == n.toLowerCase())) list.add(n);
      if (!scenes.any((x) => x.toLowerCase() == n.toLowerCase())) {
        scenes.add(n);
      }
    }
  }
  return EpisodeScenes(main ?? scenes.first, scenes, dialogs, chainScenes);
}

/// An episode slice's directory name, the name of its overlay in the game
/// folder: the declared episode slice of the set [set], else the set's name.
/// A slice with options takes the layer of the option of [options], else of
/// its default option, such as `ep101_female` or `ep101_male`.
String episodeSliceName(String set, {Set<String> options = const {}}) {
  final d = gameDeclarations();
  final slice = d.slices
      .where(
        (s) => s.isEpisode && s.episode!.toLowerCase() == set.toLowerCase(),
      )
      .firstOrNull;
  final name = slice?.name ?? set;
  if (slice == null) return name;
  final option = d.options
      .where(
        (o) =>
            !o.isDefault &&
            options.contains(o.option) &&
            slice.variants.contains(o.variant),
      )
      .firstOrNull;
  return option == null ? d.playableOf(slice) : option.overlayOf(name);
}
