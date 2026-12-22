// The user store on disk: what S1 keeps in its <User> location — save bundles
// (their entries and default.save), the prefs and other saved .prop resources —
// read when a session opens and written by the exe's `Save(resource)`. The
// content is the exe's; the container is our typed JSON (the slice's
// `.prop.json` shape for property sets).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show replaceFile;
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../api/saveload.dart';
import '../lua/objects.dart' show hex64, symbolOfLua;
import '../session/session.dart';

/// A user store directory: `store.json` (the created resources, bundle
/// locations and sub-bundles), `bundles/<bundle>.json`,
/// `props/<name>.json` and `estores/<name>.json` (event stores: the save
/// slot's event log).
class UserStore {
  UserStore(this.dir, {this.writable = true});
  final String dir;

  /// False for a replay's snapshot: it loads, and `Save` writes nothing.
  final bool writable;

  /// Fills [s]'s store from disk; a missing directory is an empty store.
  void load(GameSession s) {
    final index = _read('$dir/store.json');
    if (index != null) {
      s.resources.createdResources.addAll(
        (index['created'] as List).cast<String>(),
      );
      s.resources.resourceLocations.addAll(
        (index['locations'] as Map).cast<String, String>(),
      );
      for (final e in (index['children'] as Map).entries) {
        s.resources.bundleChildren[e.key as String] = {
          ...(e.value as List).cast<String>(),
        };
      }
    }
    final bundles = Directory('$dir/bundles');
    if (bundles.existsSync()) {
      for (final f in bundles.listSync().whereType<File>()) {
        final j = _read(f.path);
        if (j == null) continue;
        final name = j['name'] as String;
        s.resources.snapStoreBundle(
          s.resources.bundles[name] = {
            for (final e in (j['entries'] as Map).entries)
              e.key as String: _set(s, 'bundle:$name/${e.key}', e.value as Map),
          },
        );
        if (j['save'] case final Map save) {
          s.resources.saveGames[name] = _save(save)..snapFromStore = name;
        }
      }
    }
    final estores = Directory('$dir/estores');
    if (estores.existsSync()) {
      for (final f in estores.listSync().whereType<File>()) {
        final j = _read(f.path);
        if (j == null) continue;
        final store = s.events.loadStore(
          j,
          origin: 'user:${f.uri.pathSegments.last}',
        );
        s.events.putStore(store.name, store);
      }
    }
    final props = Directory('$dir/props');
    if (props.existsSync()) {
      for (final f in props.listSync().whereType<File>()) {
        final j = _read(f.path);
        if (j == null) continue;
        final name = j['name'] as String;
        final set = name == 'prefs.prop'
            ? s.prefs
            : s.runtime.props.resource(name) ?? s.runtime.props.create(name);
        if (set == null) continue;
        // Own keys only (written without parents).
        s.runtime.props.fill(set, (j['set'] as Map).cast<Object?, Object?>());
      }
    }
  }

  // alloc-cold: a Save of a bundle, prop or event store (a checkpoint, the
  // prefs), not a steady frame
  /// `Save(resource)`: writes [name] (lower-case) — a bundle with its
  /// entries and default.save, or a .prop resource's own keys — and, with
  /// [index], the index. False for anything else.
  bool save(GameSession s, String name, {bool index = true}) {
    if (!writable) return false;
    final lower = name.toLowerCase();
    if (s.resources.bundles[lower] case final entries?) {
      _write(bundlePath(dir, lower), {
        'name': lower,
        'entries': {
          for (final e in entries.entries)
            e.key: propSetJson(e.value, embedded: (m) => s.embeddedSets[m]),
        },
        if (s.resources.saveGames[lower] case final save?)
          'save': _saveJson(save),
      });
    } else if (lower.endsWith('.prop')) {
      final set = lower == 'prefs.prop'
          ? s.prefs
          : s.runtime.props.resource(lower);
      if (set == null) return false;
      final json = propSetJson(
        set,
        parents: false,
        embedded: (m) => s.embeddedSets[m],
      );
      if (identical(set, s.prefs) && s.godMode) {
        // The debug god mode's own "Enable God Mode" write stays out.
        final god = hex64(symbolOfLua('Enable God Mode'));
        (json['props'] as List).removeWhere(
          (p) => ((p as Map)['key'] as Map)[r'$sym'] == god,
        );
      }
      _write('$dir/props/${_file(lower)}.json', {'name': lower, 'set': json});
    } else if (lower.endsWith('.estore')) {
      // An event store (EventLog_Save): its events, ids and last id.
      final store = s.events.store(lower);
      if (store == null) return false;
      _write('$dir/estores/${_file(lower)}.json', store.toJson());
    } else {
      return false;
    }
    if (!index) return true;
    _write('$dir/store.json', {
      'created': s.resources.createdResources.toList()..sort(),
      'locations': s.resources.resourceLocations,
      'children': {
        for (final e in s.resources.bundleChildren.entries)
          e.key: e.value.toList()..sort(),
      },
    });
    return true;
  }

  // alloc-cold: a deletion of saves from the menu, not a steady frame
  /// Removes the files of the resources [names] in lower case, each a bundle
  /// with its preview or an event store, and their entries in the index.
  /// The other resources stay as they are on disk.
  void remove(Set<String> names) {
    if (!writable || names.isEmpty) return;
    for (final name in names) {
      for (final path in [
        bundlePath(dir, name),
        previewPath(dir, name),
        _modsPath(dir, name),
        '$dir/estores/${_file(name)}.json',
      ]) {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      }
    }
    final index = _read('$dir/store.json');
    if (index == null) return;
    _write('$dir/store.json', {
      'created': [
        for (final n in (index['created'] as List).cast<String>())
          if (!names.contains(n)) n,
      ],
      'locations': {
        for (final e in (index['locations'] as Map).entries)
          if (!names.contains(e.key)) e.key: e.value,
      },
      'children': {
        for (final e in (index['children'] as Map).entries)
          if (!names.contains(e.key))
            e.key: [
              for (final c in (e.value as List).cast<String>())
                if (!names.contains(c)) c,
            ],
      },
    });
  }

  /// The file of [bundle]'s preview in the store [dir], a 480 by 270 PNG of
  /// the game's picture at its save.
  static String previewPath(String dir, String bundle) =>
      '$dir/previews/${_file(bundle.toLowerCase())}.png';

  static String _modsPath(String dir, String bundle) =>
      '$dir/mods/${_file(bundle.toLowerCase())}.json';

  // alloc-cold: a save of the game.
  /// Notes the titles of the player's mods that ran as the game saved
  /// [bundle]. A save without mods has no note.
  void noteMods(String bundle, List<String> titles) {
    final f = File(_modsPath(dir, bundle));
    if (titles.isNotEmpty) {
      _write(f.path, {'mods': titles});
    } else if (f.existsSync()) {
      f.deleteSync();
    }
  }

  /// The titles that [noteMods] kept for [bundle] in the store [dir].
  static List<String> modsOf(String dir, String bundle) {
    try {
      return switch (_read(_modsPath(dir, bundle))?['mods']) {
        final List l => [for (final m in l) '$m'],
        _ => const [],
      };
    } on FormatException {
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  /// The file of [bundle] in the store [dir].
  static String bundlePath(String dir, String bundle) =>
      '$dir/bundles/${_file(bundle.toLowerCase())}.json';

  static String _file(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');

  static Map<String, Object?>? _read(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  }

  /// Atomic: a temporary file renamed over the old one.
  static void _write(String path, Object json) {
    final f = File(path)..parent.createSync(recursive: true);
    final tmp = File('$path.tmp')
      ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(json));
    replaceFile(tmp.path, f.path);
  }

  static PropSet _set(GameSession s, String name, Map json) {
    final set = s.runtime.props.detached(name);
    s.runtime.props.fill(set, json.cast<Object?, Object?>());
    // As the store made it: a snapshot names it by its bundle entry until
    // the game changes it.
    return set..snapMarkPristine(['store', name]);
  }

  static SaveGame _save(Map j) => SaveGame()
    ..script = j['script'] as String
    ..locations.addAll([
      for (final l in (j['locations'] as List).cast<Map>())
        SavedLocation(
          l['name'] as String,
          [for (final v in l['position'] as List) (v as num).toDouble()],
          [for (final v in l['rotation'] as List) (v as num).toDouble()],
          parent: l['parent'] as String?,
          node: l['node'] as String?,
        ),
    ])
    ..runtimeSets.addAll((j['runtimeSets'] as Map).cast<String, String>())
    ..resourceSets.addAll((j['resourceSets'] as List).cast<String>());

  static Map<String, Object?> _saveJson(SaveGame g) => {
    'script': g.script,
    'locations': [
      for (final l in g.locations)
        {
          'name': l.name,
          'position': l.position,
          'rotation': l.rotation,
          'parent': ?l.parent,
          'node': ?l.node,
        },
    ],
    'runtimeSets': g.runtimeSets,
    'resourceSets': g.resourceSets,
  };
}

/// [set]'s own keys in the slice's `.prop.json` shape; with [parents], its
/// resource parents by file (a live runtime parent isn't a resource: a
/// loaded save restores own keys only). A PropertySet value (a key's, or a
/// container element's) is written from its live set when Lua reached it
/// ([embedded]: the session's embedded sets): Lua edits that set in place,
/// as the exe edits the embedded set itself, so its JSON alone is stale
/// (Build.lua's SaveData fills the slot value "Free Build - User Data"
/// through `SaveLoad_GetSlotValue`'s set) [LOCAL Build.lua, SaveLoad.lua].
Map<String, Object?> propSetJson(
  PropSet set, {
  bool parents = true,
  PropSet? Function(Map<Object?, Object?>)? embedded,
}) => {
  'flags': set.flags,
  'parents': [
    if (parents)
      for (final p in set.parents)
        if (!p.name.contains(':')) {'file': p.name},
  ],
  'props': _propsJson(set, embedded),
};

List<Object?> _propsJson(
  PropSet set,
  PropSet? Function(Map<Object?, Object?>)? embedded,
) => [
  for (final k in set.ownKeys)
    {
      'type': set.own(k)!.type,
      'key': {r'$sym': hex64(k)},
      'value': _valueJson(
        set.own(k)!.value,
        embedded,
        set: set.own(k)!.type == 'PropertySet',
      ),
    },
];

/// [v] with every PropertySet in it ([set]: [v] is one) taken from its
/// live set, if any.
Object? _valueJson(
  Object? v,
  PropSet? Function(Map<Object?, Object?>)? embedded, {
  bool set = false,
}) {
  if (embedded == null) return v;
  if (v is Map<Object?, Object?>) {
    if (set || v[r'$type'] == 'PropertySet') {
      if (embedded(v) case final live?) {
        return {
          for (final e in v.entries)
            if (e.key != 'props') e.key: e.value,
          'props': _propsJson(live, embedded),
        };
      }
    }
    return {for (final e in v.entries) e.key: _valueJson(e.value, embedded)};
  }
  if (v is List<Object?>) return [for (final e in v) _valueJson(e, embedded)];
  return v;
}
