// The user store on disk (docs/superpowers/specs/2026-10-14-save-load-
// design.md R1): what S1 keeps in its <User> location — save bundles (their
// entries and default.save), the prefs and other saved .prop resources —
// read when a session opens and written by the exe's `Save(resource)`. The
// content is the exe's; the container is our typed JSON (the slice's
// `.prop.json` shape for property sets).
import 'dart:convert';
import 'dart:io';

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

  /// `Save(resource)`: writes [name] (lower-case) — a bundle with its
  /// entries and default.save, or a .prop resource's own keys — and the
  /// index. False for anything else.
  bool save(GameSession s, String name) {
    if (!writable) return false;
    final lower = name.toLowerCase();
    if (s.resources.bundles[lower] case final entries?) {
      _write('$dir/bundles/${_file(lower)}.json', {
        'name': lower,
        'entries': {
          for (final e in entries.entries) e.key: propSetJson(e.value),
        },
        if (s.resources.saveGames[lower] case final save?)
          'save': _saveJson(save),
      });
    } else if (lower.endsWith('.prop')) {
      final set = lower == 'prefs.prop'
          ? s.prefs
          : s.runtime.props.resource(lower);
      if (set == null) return false;
      final json = propSetJson(set, parents: false);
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
    tmp.renameSync(f.path);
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
/// loaded save restores own keys only).
Map<String, Object?> propSetJson(PropSet set, {bool parents = true}) => {
  'flags': set.flags,
  'parents': [
    if (parents)
      for (final p in set.parents)
        if (!p.name.contains(':')) {'file': p.name},
  ],
  'props': [
    for (final k in set.ownKeys)
      {
        'type': set.own(k)!.type,
        'key': {r'$sym': hex64(k)},
        'value': set.own(k)!.value,
      },
  ],
};
