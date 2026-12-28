// The user store on disk: what S1 keeps in its <User> location — save bundles
// (their entries and default.save), the prefs and other saved .prop resources —
// read when a session opens and written by the exe's `Save(resource)`. The
// content is the exe's; the container is our typed JSON (the slice's
// `.prop.json` shape for property sets).
import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show replaceFile;
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../api/saveload.dart';
import '../lua/objects.dart' show hex64, symbolOfLua;
import '../session/session.dart';
import 'event_log.dart';
import 'slot_copy.dart' show forgetKept, keepSave;
import 'slot_log.dart';

/// A user store directory: `store.json` (the created resources, bundle
/// locations and sub-bundles), `bundles/<bundle>.json`,
/// `props/<name>.json` and `estores/<name>.json` (event stores: the save
/// slot's event log).
class UserStore {
  UserStore(this._dir, {bool writable = true, this.live})
    : _writable = writable;

  String get dir => _dir;
  String _dir;

  /// False for a replay's snapshot: it loads, and `Save` writes nothing.
  bool get writable => _writable;
  bool _writable;

  /// The store that a run saves in once its replay has ended ([goOn]), for a
  /// replay that opens a snapshot of that store. Null for a replay that does
  /// not save.
  final String? live;

  /// Whether [dir] can hold entries that this run did not load.
  bool _joined = false;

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
      for (final f in _files(bundles)) {
        final j = _readOne(s, f);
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
      for (final f in _files(estores)) {
        final j = _readOne(s, f);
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
      for (final f in _files(props)) {
        final j = _readOne(s, f);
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
    final file = _fileOf(s, name.toLowerCase());
    if (file == null) return false;
    final text = _write(file.$1, file.$2);
    if (index) _writeIndex(s);
    if (name.startsWith('_')) unawaited(keepSave(dir, name, text));
    return true;
  }

  // alloc-cold: a Save, as above
  /// The file of the resource [lower] with its content, or null for anything
  /// that the store does not keep.
  (String, Map<String, Object?>)? _fileOf(GameSession s, String lower) {
    if (s.resources.bundles[lower] case final entries?) {
      return (
        bundlePath(dir, lower),
        {
          'name': lower,
          'entries': {
            for (final e in entries.entries)
              e.key: propSetJson(e.value, embedded: (m) => s.embeddedSets[m]),
          },
          if (s.resources.saveGames[lower] case final save?)
            'save': _saveJson(save),
        },
      );
    } else if (lower.endsWith('.prop')) {
      final set = lower == 'prefs.prop'
          ? s.prefs
          : s.runtime.props.resource(lower);
      if (set == null) return null;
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
      return ('$dir/props/${_file(lower)}.json', {'name': lower, 'set': json});
    } else if (lower.endsWith('.estore')) {
      // An event store (EventLog_Save): its events, ids and last id.
      s.slotLog();
      final store = s.events.store(lower);
      if (store == null) return null;
      return ('$dir/estores/${_file(lower)}.json', store.toJson());
    }
    return null;
  }

  // alloc-cold: a Save, as above
  void _writeIndex(GameSession s) {
    final own = slotNames(s.saveSlot);
    bool other(Object? name) => !own.hasMatch('$name');
    final disk = _joined ? _read('$dir/store.json') : null;
    _write('$dir/store.json', {
      'created': {
        ...?(disk?['created'] as List?)?.where(other).cast<String>(),
        ...s.resources.createdResources,
      }.toList()..sort(),
      'locations': {
        for (final e in ((disk?['locations'] as Map?) ?? const {}).entries)
          if (other(e.key)) e.key as String: e.value,
        ...s.resources.resourceLocations,
      },
      'children': {
        for (final e in ((disk?['children'] as Map?) ?? const {}).entries)
          if (other(e.key)) e.key as String: e.value,
        for (final e in s.resources.bundleChildren.entries)
          e.key: e.value.toList()..sort(),
      },
    });
  }

  // alloc-cold: once at the end of a replay that the person plays on from
  /// Makes [live] the store that the run saves in, at the place that its
  /// replay has reached. The run's save slot there goes back to that place,
  /// as the game's Rewind takes a slot back to a checkpoint. The saves that
  /// the run made later are deleted and the event log ends
  /// [SRC SaveLoad.lua SaveLoad_Revert]. The other slots stay.
  void goOn(GameSession s) {
    final to = live;
    if (to == null || writable) return;
    _dir = to;
    _writable = _joined = true;
    final own = slotNames(s.saveSlot);
    final held = {
      for (final name in s.resources.bundles.keys)
        if (own.hasMatch(name)) name,
    };
    // Before its first save a slot has no files.
    final saved = held.any((n) => n.startsWith('_'));
    final log = s.slotLog();
    if (saved && log != null) held.add(log.name.toLowerCase());
    if (!saved) held.clear();
    if (log != null) _keepMarks(log);
    remove(_namesOf(own).difference(held));
    for (final name in held) {
      final file = _fileOf(s, name);
      if (file != null) _write(file.$1, file.$2, same: true);
    }
    if (saved) _writeIndex(s);
  }

  /// Takes the marks of the slot's log on disk into [log]. A replay that
  /// started at a snapshot did not pass the scripts before it.
  void _keepMarks(EventStore log) {
    final disk = _read('$dir/estores/${_file(log.name.toLowerCase())}.json');
    for (final e in ((disk?['scripts'] as Map?) ?? const {}).entries) {
      log.scripts.putIfAbsent('${e.key}', () => (e.value as num).toInt());
    }
  }

  /// Ends the saving of a run that another one replaces.
  void stop() => _writable = false;

  // alloc-cold: once at a jump to a scene
  /// Makes the save slot [to] a branch of [s]'s playthrough that starts again
  /// at [script]. It takes the values of the slot and its event log up to that
  /// script's last start, and no save. The slot loses what it held before.
  void branch(GameSession s, String to, String script) {
    if (!writable) return;
    final from = s.saveSlot;
    final log = s.slotLog()?.copy(slotLogName(to))
      ?..cutAt(s.scriptMark(script));
    final values = s.resources.bundles[from.toLowerCase()];
    final slot = '${slotStem(to)}.bundle';
    remove(_namesOf(slotNames(to)));
    forgetKept(dir, to);
    if (values == null) return;
    final latest = hex64(symbolOfLua('Latest Save'));
    final entries = {
      for (final e in values.entries)
        e.key: propSetJson(e.value, embedded: (m) => s.embeddedSets[m]),
    };
    for (final set in entries.values) {
      (set['props'] as List).removeWhere(
        (p) => ((p as Map)['key'] as Map)[r'$sym'] == latest,
      );
    }
    _write(bundlePath(dir, slot), {'name': slot, 'entries': entries});
    if (log != null) {
      _write('$dir/estores/${_file(log.name)}.json', log.toJson());
    }
    final disk = _read('$dir/store.json');
    _write('$dir/store.json', {
      'created': {
        ...?(disk?['created'] as List?)?.cast<String>(),
        ?log?.name,
      }.toList()..sort(),
      'locations': {
        ...?(disk?['locations'] as Map?),
        slot: '<user>',
        if (log != null) log.name: '<user>',
      },
      'children': (disk?['children'] as Map?) ?? const {},
    });
  }

  /// The names of the bundles and event logs on disk that [own] matches.
  Set<String> _namesOf(RegExp own) => {
    for (final sub in const ['bundles', 'estores'])
      if (Directory('$dir/$sub') case final d when d.existsSync())
        for (final f in d.listSync().whereType<File>())
          if (f.uri.pathSegments.last.replaceFirst(_json, '') case final name
              when own.hasMatch(name))
            name,
  };
  static final _json = RegExp(r'\.json$');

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

  /// The file of the event log [log] in the store [dir].
  static String logPath(String dir, String log) =>
      '$dir/estores/${_file(log.toLowerCase())}.json';

  // alloc-cold: a copy of a playthrough
  /// Adds the resources [names] to the index of the store [dir]. A name takes
  /// the entries of the resource that [from] matches and that [renamed] gives
  /// its name.
  static void addToIndex(
    String dir, {
    required RegExp from,
    required String Function(String) renamed,
    required Set<String> names,
  }) {
    final index = _read('$dir/store.json') ?? const {};
    final created = {...?(index['created'] as List?)?.cast<String>()};
    final locations = {
      ...?(index['locations'] as Map?)?.cast<String, Object?>(),
    };
    final children = {...?(index['children'] as Map?)?.cast<String, Object?>()};
    for (final n in [...created]) {
      if (from.hasMatch(n) && names.contains(renamed(n))) {
        created.add(renamed(n));
      }
    }
    for (final e in [...locations.entries]) {
      if (from.hasMatch(e.key) && names.contains(renamed(e.key))) {
        locations[renamed(e.key)] = e.value;
      }
    }
    for (final n in names) {
      locations[n] ??= '<user>';
    }
    for (final e in [...children.entries]) {
      if (!from.hasMatch(e.key) || !names.contains(renamed(e.key))) continue;
      children[renamed(e.key)] = [
        for (final c in (e.value! as List).cast<String>()) renamed(c),
      ];
    }
    _write('$dir/store.json', {
      'created': created.toList()..sort(),
      'locations': locations,
      'children': children,
    });
  }

  /// The file of [bundle] in the store [dir].
  static String bundlePath(String dir, String bundle) =>
      '$dir/bundles/${_file(bundle.toLowerCase())}.json';

  static String _file(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');

  /// The store's own files in [folder]. A copy made on a Mac has a hidden
  /// file beside each one, and a write that was cut leaves a `.tmp`.
  static Iterable<File> _files(Directory folder) =>
      folder.listSync().whereType<File>().where((f) {
        final name = f.uri.pathSegments.last;
        return !name.startsWith('.') && name.endsWith('.json');
      });

  /// The content of a file of the store, or null with a line in the log for
  /// one that is damaged: it costs its own save alone.
  static Map<String, Object?>? _readOne(GameSession s, File f) {
    try {
      return _read(f.path);
    } on Exception catch (e) {
      s.log('store: ${f.uri.pathSegments.last} cannot be read: $e');
      return null;
    }
  }

  static Map<String, Object?>? _read(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  }

  /// Atomic: a temporary file renamed over the old one. With [same] a file
  /// that has the same text already stays, with the time of its preview.
  /// Returns the text.
  static String _write(String path, Object json, {bool same = false}) {
    final f = File(path)..parent.createSync(recursive: true);
    final text = const JsonEncoder.withIndent(' ').convert(json);
    if (same && f.existsSync() && f.readAsStringSync() == text) return text;
    final tmp = File('$path.tmp')..writeAsStringSync(text);
    replaceFile(tmp.path, f.path);
    return text;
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
