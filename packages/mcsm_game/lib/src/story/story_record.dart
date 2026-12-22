// The key choices of an episode with their texts, and the option that a
// playthrough took at each. A key choice has an option after which the game
// shows its "will remember that" notification, or one that sets a logic key
// that a conditional reads (docs/formats/port/branches.md). The dialog
// executor logs each node it runs as "Executing Dialog Node" in the save
// slot's event log [SRC EventLog.lua, EventLog_GetLogName], and the first
// nodes that only one option leads to tell the option.
import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_paths/mcsm_paths.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../persist/event_log.dart';

/// An option of a [StoryChoice].
final class StoryOption {
  StoryOption({
    required this.index,
    required this.text,
    required this.note,
    required this.readers,
    required this.nodes,
  });

  final int index;

  /// The text on the button, empty for the silence of a timed choice.
  final String text;

  /// The name of the notification's node in `ui_episode`, or null.
  final String? note;

  /// The dialogs with a conditional that reads a key this option sets.
  final List<String> readers;

  /// The nodes that run after this option and after no other of the choice.
  final Set<int> nodes;
}

/// A choices node of a dialog.
final class StoryChoice {
  StoryChoice({
    required this.dialog,
    required this.node,
    required this.speaker,
    required this.question,
    required this.options,
  });

  final String dialog, node;

  /// The voice name and the text of the last line of the exchange before the
  /// choice, both empty without one.
  final String speaker, question;
  final List<StoryOption> options;

  String get id => '$dialog#$node';
}

/// The dialogs' key choices of one episode.
final class EpisodeStory {
  EpisodeStory(this.choices) {
    for (final c in choices) {
      for (final o in c.options) {
        for (final n in o.nodes) {
          _byNode[n] = (c.id, o.index);
        }
      }
    }
  }

  /// Reads the story of the episode [slice] from its dialogs and its branch
  /// table [branches], the JSON of `cooked/branches.json`.
  factory EpisodeStory.read(String slice, Map branches) {
    final keys = (branches['keys'] as Map).cast<String, Map>();
    final byDialog = <String, List<Map>>{};
    for (final c in (branches['choices'] as List).cast<Map>()) {
      (byDialog[c['dialog'] as String] ??= []).add(c);
    }
    final out = <StoryChoice>[];
    for (final f in sliceFiles(slice, 'flows')) {
      final name = f.baseName.replaceAll('.flow.json', '');
      final choices = byDialog[name];
      if (choices == null) continue;
      final raw = f.readAsString();
      final reads = choices.any((c) => _readersOf(c, keys).any(_any));
      if (!reads && !raw.contains('Notification_ShowChoice')) continue;
      final dialog = _Dialog(jsonDecode(raw) as Map);
      final kept = [
        for (final c in choices)
          if (dialog.choice(c['node'] as String) case final n?)
            (table: c, node: n, readers: _readersOf(c, keys)),
      ];
      final notes = dialog.notes();
      kept.removeWhere(
        (k) => !k.readers.any(_any) && !notes.containsKey(k.node['id']),
      );
      if (kept.isEmpty) continue;
      final lines = _lines(slice, name);
      for (final k in kept) {
        out.add(dialog.story(name, k.node, k.table, k.readers, notes, lines));
      }
    }
    return EpisodeStory(out);
  }

  final List<StoryChoice> choices;
  final _byNode = <int, (String, int)>{};

  /// The option taken at each choice by [StoryChoice.id], in the order of the
  /// playthrough's [log]. It is the newest run of the episode with the
  /// resource set [set], such as `Minecraft201`, and the [number] in its
  /// season. A choice made again keeps its last option.
  Map<String, int> taken(EventStore log, String set, int number) {
    // The first season logs the episode's set and the second its number.
    final symbol = symbolOfLua(set);
    bool isOwn(LoggedValue v) =>
        v.kind == 0 ? v.value == symbol : (v.value as num).toInt() == number;
    // A start at a prepared point logs no begin.
    var own = true;
    var done = <String, int>{}, run = <String, int>{};
    for (final e in log.events) {
      for (final (key, values) in e.data) {
        final v = values.firstOrNull;
        if (v == null) continue;
        if (key == _begin) {
          own = isOwn(v);
        } else if (key == _end) {
          if (isOwn(v) && run.isNotEmpty) done = run;
          run = {};
        } else if (key == _node && own && v.kind == 0) {
          final hit = _byNode[v.value];
          if (hit == null) continue;
          run.remove(hit.$1);
          run[hit.$1] = hit.$2;
        }
      }
    }
    return run.isEmpty ? done : run;
  }

  static final _node = symbolOfLua('Executing Dialog Node');
  static final _begin = symbolOfLua('Begin Episode');
  static final _end = symbolOfLua('End Episode');
}

bool _any(List<String> l) => l.isNotEmpty;

/// The dialogs that read a key of each option of the table's choice [c].
List<List<String>> _readersOf(Map c, Map<String, Map> keys) => [
  for (final o in (c['options'] as List).cast<Map>())
    {
      for (final s in (o['sets'] as List).cast<Map>())
        for (final r in (keys[s['key']]?['readBy'] as List? ?? const []))
          '$r'.split('#').first,
    }.toList()..sort(),
];

/// The voice name and the text of each line of the dialog [name].
Map<int, (String, String)> _lines(String slice, String name) {
  final f = sliceGameFile(
    slice,
    'json/landb/${name.toLowerCase()}_english.landb.json',
  );
  if (f == null) return const {};
  final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
  return {
    for (final e
        in ((root['mLanguageResources'] as Map)[r'$map'] as List).cast<List>())
      e[0] as int: switch ((e[1] as Map)['mResolvedLocalData']) {
        final Map d => ('${d['mPrefix'] ?? ''}', '${d['mText'] ?? ''}'),
        _ => ('', ''),
      },
  };
}

/// The nodes of a dialog and the links between them.
final class _Dialog {
  _Dialog(Map flow) {
    for (final n in (flow['nodes'] as List).cast<Map>()) {
      _nodes[n['id'] as String] = n;
      for (final v in n.values.whereType<List>()) {
        for (final c in v.whereType<Map>()) {
          if (c['id'] case final String id when c['kind'] != null) {
            _holder[id] = n;
          }
        }
      }
    }
  }

  static final _call = RegExp(r'Notification_ShowChoice\(\s*"([^"]+)"');

  final _nodes = <String, Map>{};

  /// The node that holds an option or a case.
  final _holder = <String, Map>{};

  Map? choice(String id) =>
      _nodes[id]?['kind'] == 'choices' ? _nodes[id] : null;

  static String? _to(Object? link) => (link as Map?)?['to'] as String?;

  /// The notification after each option, by the choices node and the option's
  /// place in it. An option of several notifications keeps the first.
  Map<String, Map<int, String>> notes() {
    final out = <String, Map<int, String>>{};
    for (final n in _nodes.values) {
      if (n['kind'] != 'script') continue;
      final name = _call.firstMatch(n['script'] as String? ?? '')?[1];
      if (name == null) continue;
      var cur = n;
      // A case of a conditional on the way goes on from the conditional.
      for (var i = 0; i < 64; i++) {
        final to = _to(cur['prev']);
        final at = _holder[to];
        if (at != null && at['kind'] == 'choices') {
          final k = _options(at).indexWhere((c) => c['id'] == to);
          (out[at['id'] as String] ??= {}).putIfAbsent(k, () => name);
          break;
        }
        final next = at ?? _nodes[to];
        if (next == null) break;
        cur = next;
      }
    }
    return out;
  }

  static List<Map> _options(Map choices) =>
      (choices['choices'] as List).cast<Map>();

  /// The ids of the nodes from [id] on, up to the next choice or conditional,
  /// with the conditional itself.
  Set<String> _chain(String? id) {
    final out = <String>{};
    while (id != null && !out.contains(id)) {
      final kind = _nodes[id]?['kind'];
      if (kind == null || kind == 'choices') break;
      out.add(id);
      if (kind == 'conditional') break;
      id = _to(_nodes[id]!['next']);
    }
    return out;
  }

  /// The language id of the last line of the exchange before [n], or null
  /// when another choice comes first.
  int? _question(Map n) {
    Map? cur = n;
    for (var i = 0; i < 20; i++) {
      final to = _to(cur!['prev']);
      final at = _holder[to];
      if (at?['kind'] == 'choices') return null;
      cur = at ?? _nodes[to];
      if (cur == null) return null;
      if (cur['kind'] != 'exchange') continue;
      final lines = (cur['lines'] as Map?)?['lines'] as List? ?? const [];
      if (lines.isEmpty) continue;
      return ((lines.last as Map)['langId'] as num?)?.toInt();
    }
    return null;
  }

  StoryChoice story(
    String name,
    Map node,
    Map table,
    List<List<String>> readers,
    Map<String, Map<int, String>> notes,
    Map<int, (String, String)> lines,
  ) {
    final chains = [for (final o in _options(node)) _chain(_to(o['link']))];
    final shared = <String, int>{};
    for (final id in chains.expand((c) => c)) {
      shared[id] = (shared[id] ?? 0) + 1;
    }
    final (speaker, question) = lines[_question(node)] ?? ('', '');
    final rows = (table['options'] as List).cast<Map>();
    return StoryChoice(
      dialog: name,
      node: node['id'] as String,
      speaker: speaker,
      question: question,
      options: [
        for (final (i, chain) in chains.indexed)
          StoryOption(
            index: i,
            text: lines[rows[i]['lineId']]?.$2 ?? '',
            note: notes[node['id']]?[i],
            readers: readers[i],
            nodes: {
              for (final id in chain)
                if (shared[id] == 1) parseHex64(id),
            },
          ),
      ],
    );
  }
}
