// The menu's own record of a playthrough's consequential choices, the
// options after which the game shows its "will remember that" notification.
// A dialog shows it from a script node that calls Notification_ShowChoice
// with a node name of the episode's ui_episode dialog [SRC Notification.lua
// of both seasons]. The script node follows the option it answers, and the
// dialog executor logs each node it runs as "Executing Dialog Node" in the
// save slot's event log, `_<slot>_id` [SRC EventLog.lua,
// EventLog_GetLogName]. The log's "Begin Episode" and "End Episode" events
// give each node its episode.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_game/mcsm_game.dart'
    show EventStore, LoggedValue, hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';

import 'credits_data.dart' show landbTexts;

/// One consequential choice of a playthrough.
final class MenuMark {
  const MenuMark({
    required this.slot,
    required this.episode,
    required this.option,
    required this.note,
  });

  /// The save slot of the playthrough, such as `saveslot1.bundle`.
  final String slot;
  final int episode;

  /// The option's text, empty for the silence of a timed choice.
  final String option;

  /// The notification's text, such as "Petra will remember that".
  final String note;
}

/// An episode of the season with its number, its overlay and its resource
/// set, such as `Minecraft201`.
typedef MarkEpisode = ({int number, String path, String set});

/// Reads the marks of every slot whose log [store] holds, on a worker
/// isolate. Empty without a store.
Future<List<MenuMark>> readChoiceMarks(
  String? store,
  List<MarkEpisode> episodes,
) => store == null
    ? Future.value(const [])
    : Isolate.run(() => choiceMarks(store, episodes));

/// A notification node of a dialog with the notification's node name, the
/// option before it, the choices node that holds that option, the dialog's
/// name and the episodes whose overlays hold the dialog.
typedef _Note = ({
  String name,
  int? option,
  String choices,
  String flow,
  Set<int> episodes,
});

/// The marks of [store]'s slots in slot, episode and log order. An episode
/// played to its end more than once keeps its last finished run. A choice
/// made again in the same run keeps its last option. A notification
/// without its text in the season's dialogs is left out.
List<MenuMark> choiceMarks(String store, List<MarkEpisode> episodes) {
  final logs = _slotLogs(store);
  if (logs.isEmpty || episodes.isEmpty) return const [];
  final notes = <String, _Note>{};
  final held = <String, Set<int>>{};
  for (final e in episodes) {
    for (final f in sliceListing(e.path, 'flows').whereType<File>()) {
      final eps = held[f.path];
      if (eps != null) {
        eps.add(e.number);
      } else {
        _readNotes(f, held[f.path] = {e.number}, notes);
      }
    }
  }
  final texts = _Texts(episodes);
  final out = <MenuMark>[];
  for (final MapEntry(key: slot, value: log) in logs.entries) {
    final runs = _runs(log, notes, episodes);
    for (final ep in runs.keys.toList()..sort()) {
      final hits = runs[ep]!.values.toList()..sort((a, b) => a.$1 - b.$1);
      for (final (_, id) in hits) {
        final n = notes[id]!;
        final note = texts.note(ep, n.name);
        if (note.isEmpty) continue;
        out.add(
          MenuMark(
            slot: slot,
            episode: ep,
            option: n.option == null ? '' : texts.option(ep, n.flow, n.option!),
            note: note,
          ),
        );
      }
    }
  }
  return out;
}

/// The slots' logs of [store] by slot, `saveslot<n>.bundle`, in slot order.
Map<String, EventStore> _slotLogs(String store) {
  final dir = Directory('$store/estores');
  if (!dir.existsSync()) return const {};
  final logs = <(int, String, EventStore)>[];
  for (final f in dir.listSync().whereType<File>()) {
    final m = RegExp(
      r'^_(saveslot(\d+))_id\.estore',
    ).firstMatch(f.uri.pathSegments.last.toLowerCase());
    if (m == null) continue;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map;
      logs.add((int.parse(m[2]!), '${m[1]}.bundle', EventStore.fromJson(j)));
    } on Object {
      continue;
    }
  }
  logs.sort((a, b) => a.$1 - b.$1);
  return {for (final (_, slot, log) in logs) slot: log};
}

final _call = RegExp(r'Notification_ShowChoice\(\s*"([^"]+)"');
final _displayText = hex64(symbolOfLua('Choice Display Text'));

/// Adds the notification nodes of the dialog [f] that follow an option.
/// [episodes] grows with each episode that holds [f].
void _readNotes(File f, Set<int> episodes, Map<String, _Note> notes) {
  final raw = f.readAsStringSync();
  if (!raw.contains('Notification_ShowChoice')) return;
  final Map d;
  try {
    d = jsonDecode(raw) as Map;
  } on Object {
    return;
  }
  final flow = f.uri.pathSegments.last.replaceAll('.flow.json', '');
  final nodes = <String, Map>{};
  // The option or case a link points to, and the node that holds it.
  final options = <String, (Map, Map)>{};
  final parts = <String, Map>{};
  for (final n in (d['nodes'] as List).cast<Map>()) {
    nodes[n['id'] as String] = n;
    for (final v in n.values.whereType<List>()) {
      for (final c in v.whereType<Map>()) {
        if (c['id'] case final String id when c['kind'] != null) {
          parts[id] = n;
          if (c['kind'] == 'choice' && n['kind'] == 'choices') {
            options[id] = (n, c);
          }
        }
      }
    }
  }
  for (final n in nodes.values) {
    if (n['kind'] != 'script') continue;
    final m = _call.firstMatch(n['script'] as String? ?? '');
    if (m == null) continue;
    // Back along the links to the option the node answers. A case of a
    // conditional between them goes on from the conditional.
    var cur = n;
    for (var i = 0; i < 64; i++) {
      final to = (cur['prev'] as Map?)?['to'] as String?;
      if (to == null) break;
      if (options[to] case (final choices, final option)) {
        notes[n['id'] as String] = (
          name: m[1]!,
          option: _optionText(option),
          choices: choices['id'] as String,
          flow: flow,
          episodes: episodes,
        );
        break;
      }
      final next = parts[to] ?? nodes[to];
      if (next == null) break;
      cur = next;
    }
  }
}

/// The language id of an option's display text, null for an option
/// without one.
int? _optionText(Map option) {
  final props = ((option['props'] as Map?)?['user'] as Map?)?['props'];
  for (final p in (props as List? ?? const []).cast<Map>()) {
    final key = p['key'] as Map?;
    if (key?['name'] == 'Choice Display Text' ||
        key?[r'$sym'] == _displayText) {
      return ((p['value'] as Map?)?['mID'] as num?)?.toInt();
    }
  }
  return null;
}

final _node = symbolOfLua('Executing Dialog Node');
final _begin = symbolOfLua('Begin Episode');
final _end = symbolOfLua('End Episode');

/// The notification nodes of [log] by episode, each run's choices node
/// mapped to its event id and node. A run ends at an "End Episode" event.
/// A node's episode is the last "Begin Episode" when that episode holds the
/// node's dialog, else the first episode that holds it. A debug start logs
/// no begin.
Map<int, Map<String, (int, String)>> _runs(
  EventStore log,
  Map<String, _Note> notes,
  List<MarkEpisode> episodes,
) {
  final sets = {for (final e in episodes) symbolOfLua(e.set): e.number};
  int? episodeOf(LoggedValue v) =>
      v.kind == 0 ? sets[v.value] : (v.value as num).toInt();
  final done = <int, Map<String, (int, String)>>{};
  final loose = <int, Map<String, (int, String)>>{};
  var run = <int, Map<String, (int, String)>>{};
  int? ep;
  for (final e in log.events) {
    for (final (key, values) in e.data) {
      final v = values.firstOrNull;
      if (v == null) continue;
      if (key == _begin) {
        ep = episodeOf(v);
      } else if (key == _end) {
        // The ended episode's choices of the run replace its earlier ones.
        // The run's other episodes, such as a debug start's, count only for
        // an episode no run finished.
        final n = episodeOf(v);
        if (run.remove(n) case final hits?) done[n!] = hits;
        for (final MapEntry(key: k, value: hits) in run.entries) {
          (loose[k] ??= {}).addAll(hits);
        }
        run = {};
      } else if (key == _node && v.kind == 0) {
        final id = hex64(v.value as int);
        final note = notes[id];
        if (note == null) continue;
        final at = note.episodes.contains(ep)
            ? ep!
            : (note.episodes.toList()..sort()).first;
        (run[at] ??= {})[note.choices] = (e.id, id);
      }
    }
  }
  for (final MapEntry(key: k, value: hits) in run.entries) {
    (loose[k] ??= {}).addAll(hits);
  }
  for (final MapEntry(key: k, value: hits) in loose.entries) {
    done.putIfAbsent(k, () => hits);
  }
  return done;
}

/// The texts of the season's dialogs, each read once.
final class _Texts {
  _Texts(this.episodes);

  final List<MarkEpisode> episodes;
  final _landbs = <String, Map<int, String>>{};
  final _notes = <String, Map<String, int>>{};

  Map<int, String> _landb(String path) => _landbs.putIfAbsent(path, () {
    final f = File(path);
    if (!f.existsSync()) return const {};
    try {
      return landbTexts(jsonDecode(f.readAsStringSync()) as Map);
    } on Object {
      return const {};
    }
  });

  String _path(int episode) =>
      episodes.where((e) => e.number == episode).firstOrNull?.path ??
      episodes.last.path;

  /// The text of option [id] of dialog [flow] in [episode].
  String option(int episode, String flow, int id) =>
      _landb(
        sliceFile(
          _path(episode),
          'json/landb/${flow.toLowerCase()}_english.landb.json',
        ),
      )[id] ??
      '';

  /// The text of the ui_episode node [name] of [episode], or of the
  /// nearest other episode that has it.
  String note(int episode, String name) {
    final order = [_path(episode), for (final e in episodes.reversed) e.path];
    final sym = hex64(symbolOfLua(name));
    for (final p in order) {
      final flow = sliceFile(p, 'flows/ui_episode.flow.json');
      final id = _noteIds(flow)[sym];
      if (id == null) continue;
      final t = _landb(
        sliceFile(p, 'json/landb/ui_episode_english.landb.json'),
      );
      if (t[id] case final text?) return text;
    }
    return '';
  }

  /// The language id of the first text after each start node of the dialog
  /// at [path], by the start's name symbol.
  Map<String, int> _noteIds(String path) => _notes.putIfAbsent(path, () {
    final f = File(path);
    if (!f.existsSync()) return const {};
    final Map d;
    try {
      d = jsonDecode(f.readAsStringSync()) as Map;
    } on Object {
      return const {};
    }
    final nodes = {
      for (final n in (d['nodes'] as List).cast<Map>()) n['id'] as String: n,
    };
    final out = <String, int>{};
    for (final n in nodes.values) {
      if (n['kind'] != 'start') continue;
      final sym = (n['name'] as Map?)?[r'$sym'] as String?;
      var id = (n['next'] as Map?)?['to'] as String?;
      for (var i = 0; sym != null && id != null && i < 16; i++) {
        final t = nodes[id];
        if (t == null) break;
        if (t['kind'] == 'text') {
          if (t['langId'] case final num lang) out[sym] = lang.toInt();
          break;
        }
        id = (t['next'] as Map?)?['to'] as String?;
      }
    }
    return out;
  });
}
