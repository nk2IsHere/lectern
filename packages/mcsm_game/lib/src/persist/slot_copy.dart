// A playthrough as it was at one of its saves, made into a new one. The game
// does the same with a new slot in SaveLoad_Revert [SRC SaveLoad.lua], for the
// saves that a slot still has. The second season writes each save over the one
// before, thus the store keeps a small copy of every save.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart' show replaceFile;

import '../lua/objects.dart' show hex64, symbolOfLua;
import 'event_log.dart';
import 'slot_log.dart';
import 'user_store.dart';

final _serial = hex64(symbolOfLua('Saved Game Serial'));
final _episode = hex64(symbolOfLua('Saved Game Episode'));
final _slotValues = (
  latest: hex64(symbolOfLua('Latest Save')),
  serial: hex64(symbolOfLua('Latest Serial')),
  episode: hex64(symbolOfLua('Episode in Progress')),
  finished: hex64(symbolOfLua('Last Episode Finished')),
);

/// The value of the key [key] in the text of a save's file. The save's own
/// values are its first entry.
int? _valueIn(String text, String key) {
  final at = text.indexOf(key);
  if (at < 0) return null;
  final m = RegExp(
    r'"value"\s*:\s*(\d+)',
  ).firstMatch(text.substring(at, (at + 200).clamp(0, text.length)));
  return m == null ? null : int.parse(m[1]!);
}

/// The first part of a save's file, which has the save's own values.
String _headOf(File f) {
  final r = f.openSync();
  try {
    return utf8.decode(r.readSync(16384), allowMalformed: true);
  } finally {
    r.closeSync();
  }
}

/// A save that a playthrough can go back to: its number in the playthrough,
/// the name of its bundle, or null for a kept copy, and its preview.
typedef SlotSave = ({int serial, String? bundle, String preview});

Directory _keptDir(String dir, String slot) =>
    Directory('$dir/kept/${slotStem(slot)}');

/// The preview of the kept save number [save] of [slot].
String keptPreview(String dir, String slot, int save) =>
    '${_keptDir(dir, slot).path}/$save.png';

/// The saves of the playthrough [slot] in the store [dir] by their numbers,
/// the slot's own and the kept ones.
Map<int, SlotSave> slotSaves(String dir, String slot) {
  final out = <int, SlotSave>{};
  final kept = _keptDir(dir, slot);
  if (kept.existsSync()) {
    for (final f in kept.listSync().whereType<File>()) {
      final n = int.tryParse(
        f.uri.pathSegments.last.replaceFirst('.json.gz', ''),
      );
      if (n == null) continue;
      out[n] = (serial: n, bundle: null, preview: keptPreview(dir, slot, n));
    }
  }
  final own = slotNames(slot);
  final bundles = Directory('$dir/bundles');
  if (!bundles.existsSync()) return out;
  for (final f in bundles.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last.replaceFirst(_json, '');
    if (!name.startsWith('_') || !own.hasMatch(name)) continue;
    final n = _valueIn(_headOf(f), _serial);
    if (n == null) continue;
    out[n] = (
      serial: n,
      bundle: name,
      preview: UserStore.previewPath(dir, name),
    );
  }
  return out;
}

final _json = RegExp(r'\.json$');
final _saveName = RegExp(r'^_(saveslot\d+)_.*\.bundle$');

// alloc-cold: a save of the game
/// Keeps a compressed copy of the save [bundle] that the store [dir] just
/// wrote with the content [text]. It works on another isolate, as a save falls
/// into the play. A failure keeps no copy and is no failure of the save.
Future<void> keepSave(String dir, String bundle, String text) async {
  final slot = _saveName.firstMatch(bundle.toLowerCase())?[1];
  if (slot == null) return;
  try {
    await Isolate.run(() {
      final n = _valueIn(text, _serial);
      if (n == null) return;
      final to = File('${_keptDir(dir, slot).path}/$n.json.gz')
        ..parent.createSync(recursive: true);
      final tmp = File('${to.path}.tmp')
        ..writeAsBytesSync(gzip.encode(utf8.encode(text)));
      replaceFile(tmp.path, to.path);
    });
  } on FileSystemException {
    return;
  }
}

/// Deletes the kept saves of the playthrough [slot].
void forgetKept(String dir, String slot) {
  final kept = _keptDir(dir, slot);
  if (kept.existsSync()) kept.deleteSync(recursive: true);
}

/// Puts the preview [png] of the save [bundle] beside the copy that
/// [keepSave] made of it.
void keepPreview(String dir, String bundle, String png) {
  final slot = _saveName.firstMatch(bundle.toLowerCase())?[1];
  final f = File(UserStore.bundlePath(dir, bundle));
  if (slot == null || !f.existsSync()) return;
  final n = _valueIn(_headOf(f), _serial);
  if (n == null) return;
  final kept = _keptDir(dir, slot);
  if (kept.existsSync()) File(png).copySync('${kept.path}/$n.png');
}

/// Makes the free slot [to] of the store [dir] the playthrough [from] as it
/// was at its save number [save], with the saves and the choices up to it.
/// Returns the name of that save in the new slot. The playthrough [from]
/// stays as it is. A save that is gone throws a [StateError].
String copyPlaythrough(
  String dir, {
  required String from,
  required String to,
  required int save,
}) {
  final old = slotStem(from), stem = slotStem(to);
  final names = RegExp('$old(?=[_.])', caseSensitive: false);
  String renamed(String text) => text.replaceAll(names, stem);
  final saves = slotSaves(dir, from);
  final wanted = saves[save];
  if (wanted == null) throw StateError('the save $save of $from is gone');
  forgetKept(dir, to);
  final made = <String>[];
  late final String bundle;
  late final int? episode;
  for (final s in saves.values) {
    final own = s.bundle;
    if (s.serial > save || own == null && s.serial != save) continue;
    final text = own != null
        ? File(UserStore.bundlePath(dir, own)).readAsStringSync()
        : utf8.decode(
            gzip.decode(
              File(
                '${_keptDir(dir, from).path}/$save.json.gz',
              ).readAsBytesSync(),
            ),
          );
    final name = renamed(own ?? (jsonDecode(text) as Map)['name'] as String);
    _write(UserStore.bundlePath(dir, name), renamed(text));
    if (File(s.preview) case final p when p.existsSync()) {
      p.copySync(UserStore.previewPath(dir, name));
    }
    if (own != null) {
      final mods = UserStore.modsOf(dir, own);
      if (mods.isNotEmpty) UserStore(dir).noteMods(name, mods);
    }
    made.add(name);
    if (s.serial == save) {
      bundle = name;
      episode = _valueIn(text, _episode);
    }
  }
  final kept = _keptDir(dir, from);
  if (kept.existsSync()) {
    final into = _keptDir(dir, to)..createSync(recursive: true);
    for (final f in kept.listSync().whereType<File>()) {
      final file = f.uri.pathSegments.last;
      final n = int.tryParse(file.split('.').first);
      if (n != null && n <= save) f.copySync('${into.path}/$file');
    }
  }
  final log = _logAt(dir, from, to, save);
  final slot = '$stem.bundle';
  final values = renamed(
    File(UserStore.bundlePath(dir, '$old.bundle')).readAsStringSync(),
  );
  _write(
    UserStore.bundlePath(dir, slot),
    _encoder.convert(
      _slotAt(jsonDecode(values) as Map, bundle, save, episode, log),
    ),
  );
  UserStore.addToIndex(
    dir,
    from: slotNames(from),
    renamed: renamed,
    names: {slot, ...made, if (log != null) log.name},
  );
  return bundle;
}

const _encoder = JsonEncoder.withIndent(' ');

/// The event log of [from] up to the save number [save] as the one of [to],
/// written to the store [dir], or null for a playthrough without one.
EventStore? _logAt(String dir, String from, String to, int save) {
  final f = File(UserStore.logPath(dir, slotLogName(from)));
  if (!f.existsSync()) return null;
  final log = EventStore.fromJson(
    jsonDecode(f.readAsStringSync()) as Map,
  ).copy(slotLogName(to));
  log.deleteAfter(
    symbolOfLua('Save Serial'),
    LoggedValue.number(save.toDouble()),
  );
  final last = log.events.lastOrNull?.id ?? 0;
  log.scripts.removeWhere((_, id) => id > last);
  _write(UserStore.logPath(dir, log.name), _encoder.convert(log.toJson()));
  return log;
}

/// The values of a slot at its save [bundle], as updateMetadataAfterDelete
/// sets them [SRC SaveLoad.lua].
Map _slotAt(Map slot, String bundle, int save, int? episode, EventStore? log) {
  final sets = (slot['entries'] as Map).cast<String, Object?>();
  final props = (sets['metadata_slot.prop'] as Map?)?['props'] as List?;
  final ended = log?.events
      .map((e) => e.valuesOf(symbolOfLua('End Episode'))?.firstOrNull)
      .nonNulls
      .lastOrNull;
  void put(String key, String type, Object value) {
    final at = props?.indexWhere(
      (p) => ((p as Map)['key'] as Map)[r'$sym'] == key,
    );
    if (at == null) return;
    if (at >= 0) {
      (props![at] as Map)['value'] = value;
    } else {
      props!.add({
        'type': type,
        'key': {r'$sym': key},
        'value': value,
      });
    }
  }

  put(_slotValues.latest, 'String', bundle);
  put(_slotValues.serial, 'int32', save);
  if (episode != null) put(_slotValues.episode, 'int32', episode);
  if (ended?.value case final num n) {
    put(_slotValues.finished, 'String', '${n.toInt()}');
  } else {
    // A playthrough without a finished episode does not have it.
    props?.removeWhere(
      (p) => ((p as Map)['key'] as Map)[r'$sym'] == _slotValues.finished,
    );
  }
  return slot;
}

void _write(String path, String text) {
  final tmp = File('$path.tmp')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  replaceFile(tmp.path, path);
}
