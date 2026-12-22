// The dialog nodes that later episodes ask for. Each episode's Episode.lua
// lists them with PersistentLogic_AddKey, a logic key with the GUIDs of its
// nodes, and the game sets the key from the save slot's event log [SRC
// PersistentLogic.lua, Episode.lua]. A node's id is the symbol of its GUID in
// braces.
import 'dart:convert';

import 'package:mcsm_paths/mcsm_paths.dart';

import '../lua/objects.dart' show symbolOfLua;

/// An episode with its id, such as `ep202`, its season and its folder.
typedef StoryEpisode = ({String id, int season, String slice});

final _add = RegExp(
  r'PersistentLogic_AddKey\(\s*"([^"]+)"\s*,\s*(\{.*?\}|"[^"]*")\s*\)',
  dotAll: true,
);
final _guid = RegExp(
  r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
  caseSensitive: false,
);

final _button = RegExp(
  r'DebugMenu_AddButton\(\s*\d+\s*,\s*"[^"]*"\s*,\s*"([^"]+)"',
);
final _get = RegExp(r'LogicGet\(\s*"([^"]+)"');

/// The start of the names of the recaps' dialogs and scripts. They show the
/// choices of the episodes before and are no part of the story.
const _recap = 'previouslyon';

/// The nodes that the episodes of [later], in story order, ask for, each with
/// the ids of the episodes. A key counts for an episode whose dialogs or
/// scenes read it, since the game adds some keys that nothing reads.
Map<int, List<String>> carriedNodes(List<StoryEpisode> later) {
  final out = <int, List<String>>{};
  // A key stays for the episodes after the one that adds it, in its season.
  final seasons = <int, Map<String, Set<int>>>{};
  for (final e in later) {
    final lua = sliceGameFile(
      e.slice,
      'scripts/view/Episode.lua',
    )?.readAsString();
    if (lua == null) continue;
    final keys = seasons[e.season] ??= {};
    for (final m in _add.allMatches(lua)) {
      (keys[m[1]!] ??= {}).addAll([
        for (final g in _guid.allMatches(m[2]!)) symbolOfLua('{${g[0]}}'),
      ]);
    }
    if (keys.isEmpty) continue;
    final read = _readKeys(e.slice, lua);
    for (final MapEntry(key: name, value: nodes) in keys.entries) {
      // A key with several values has this ending in the dialogs.
      if (!read.contains(name) && !read.contains('$name String')) continue;
      for (final n in nodes) {
        (out[n] ??= []).add(e.id);
      }
    }
  }
  return out;
}

/// The keys that the dialogs and the scenes of [slice] read. The scripts of a
/// season's scenes are shared, and the buttons of the debug menu in the
/// episode's [lua] tell which ones it plays.
Set<String> _readKeys(String slice, String lua) {
  final out = <String>{};
  if (sliceGameFile(slice, 'cooked/branches.json') case final f?) {
    final keys = (jsonDecode(f.readAsString()) as Map)['keys'] as Map;
    for (final MapEntry(key: name, value: k) in keys.entries) {
      final by = ((k as Map)['readBy'] as List).cast<String>();
      if (by.any((d) => !d.toLowerCase().startsWith('env_$_recap'))) {
        out.add(name as String);
      }
    }
  }
  final scenes = {for (final m in _button.allMatches(lua)) m[1]!};
  for (final s in scenes) {
    if (s.toLowerCase().startsWith(_recap)) continue;
    final f = sliceGameFile(
      slice,
      'scripts/view/${s.endsWith('.lua') ? s : '$s.lua'}',
    );
    if (f == null) continue;
    out.addAll([for (final m in _get.allMatches(f.readAsString())) m[1]!]);
  }
  return out;
}
