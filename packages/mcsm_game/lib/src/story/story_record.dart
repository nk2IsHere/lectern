// The key choices of an episode with their texts, and the option that a
// playthrough took at each. A key choice has an option after which the game
// shows its "will remember that" notification or that of a new way in the
// story, or one that sets a logic key that a conditional reads (docs/formats/port/branches.md). The dialog
// executor logs each node it runs as "Executing Dialog Node" in the save
// slot's event log [SRC EventLog.lua, EventLog_GetLogName], and the first
// nodes that only one option leads to tell the option.
import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64, stripDirections;
import 'package:mcsm_paths/mcsm_paths.dart';

import '../lua/objects.dart' show symbolOfLua;
import '../persist/event_log.dart';
import 'story_carry.dart';

/// An option of a [StoryChoice].
final class StoryOption {
  StoryOption({
    required this.index,
    required this.text,
    required this.note,
    required this.readers,
    required this.episodes,
    required this.nodes,
  });

  final int index;

  /// The text on the button, empty for the silence of a timed choice.
  final String text;

  /// The text of the notification that the game shows after it, or null.
  final String? note;

  /// The dialogs with a conditional that reads a key this option sets.
  final List<String> readers;

  /// The later episodes that ask for this option, such as `ep202`.
  final List<String> episodes;

  /// The nodes that run after this option and after no other of the choice.
  final Set<int> nodes;
}

/// A choices node of a dialog.
final class StoryChoice {
  StoryChoice({
    required this.dialog,
    required this.node,
    required this.speaker,
    required this.color,
    required this.question,
    required this.options,
  });

  final String dialog, node;

  /// The voice name and the text of the last line of the exchange before the
  /// choice without its directions, both empty without one.
  final String speaker, question;

  /// The colour of the speaker's subtitles as `#rrggbb`, or null.
  final String? color;
  final List<StoryOption> options;

  String get id => '$dialog#$node';
}

/// What a playthrough did in an episode.
final class StoryRun {
  const StoryRun(
    this.taken,
    this.ran, {
    this.saves = const [],
    this.before = const {},
  });

  /// The option taken at each choice by [StoryChoice.id], in the order of
  /// play. A choice made again keeps its last option.
  final Map<String, int> taken;

  /// The dialog nodes that ran.
  final Set<int> ran;

  /// The numbers of the saves since the episode began, in the order of play,
  /// and how many of them came before each choice of [taken].
  final List<int> saves;
  final Map<String, int> before;

  /// The number of the last save before the choice [id] that [has] holds, or
  /// null.
  int? saveBefore(String id, bool Function(int save) has) {
    for (var i = (before[id] ?? 0) - 1; i >= 0; i--) {
      if (has(saves[i])) return saves[i];
    }
    return null;
  }
}

/// The dialogs' key choices of one episode.
final class EpisodeStory {
  EpisodeStory(this.choices, [this.carried = const {}]) {
    for (final c in choices) {
      for (final o in c.options) {
        for (final n in o.nodes) {
          _byNode[n] = (c.id, o.index);
        }
      }
    }
  }

  /// Reads the story of the episode [slice] from its dialogs and its branch
  /// table [branches], the JSON of `cooked/branches.json`. [later] are the
  /// episodes after it in story order. A choice that one of them asks for is
  /// a key choice too.
  factory EpisodeStory.read(
    String slice,
    Map branches, {
    List<StoryEpisode> later = const [],
  }) {
    final carried = carriedNodes(later);
    final keys = (branches['keys'] as Map).cast<String, Map>();
    final byDialog = <String, List<Map>>{};
    for (final c in (branches['choices'] as List).cast<Map>()) {
      (byDialog[c['dialog'] as String] ??= []).add(c);
    }
    final out = <StoryChoice>[];
    final noteText = _noteTexts(slice);
    final colors = _Colors(slice);
    for (final f in sliceFiles(slice, 'flows')) {
      final name = f.baseName.replaceAll('.flow.json', '');
      final choices = byDialog[name];
      if (choices == null) continue;
      final raw = f.readAsString();
      final reads = choices.any((c) => _readersOf(c, keys).any(_any));
      if (!reads && carried.isEmpty && !raw.contains('Notification_Show')) {
        continue;
      }
      final dialog = _Dialog(jsonDecode(raw) as Map, carried);
      final kept = [
        for (final c in choices)
          if (dialog.choice(c['node'] as String) case final n?)
            (table: c, node: n, readers: _readersOf(c, keys)),
      ];
      final notes = dialog.notes(noteText);
      kept.removeWhere(
        (k) =>
            !k.readers.any(_any) &&
            !notes.containsKey(k.node['id']) &&
            !dialog.asked(k.node),
      );
      if (kept.isEmpty) continue;
      final lines = _lines(slice, name);
      for (final k in kept) {
        out.add(
          dialog.story(name, k.node, k.table, k.readers, notes, lines, colors),
        );
      }
    }
    return EpisodeStory(out, carried);
  }

  final List<StoryChoice> choices;

  /// The nodes that later episodes ask for, with the episodes' ids. They can
  /// be of any episode before those.
  final Map<int, List<String>> carried;
  final _byNode = <int, (String, int)>{};

  /// The newest run in the playthrough's [log] of the episode with the
  /// resource set [set], such as `Minecraft201`, and the [number] in its
  /// season.
  StoryRun run(EventStore log, String set, int number) {
    // The first season logs the episode's set and the second its number.
    final symbol = symbolOfLua(set);
    bool isOwn(LoggedValue v) =>
        v.kind == 0 ? v.value == symbol : (v.value as num).toInt() == number;
    // A start at a prepared point logs no begin.
    var own = true;
    StoryRun fresh() => StoryRun({}, {}, saves: [], before: {});
    var done = fresh(), run = fresh();
    for (final e in log.events) {
      for (final (key, values) in e.data) {
        final v = values.firstOrNull;
        if (v == null) continue;
        if (key == _begin) {
          own = isOwn(v);
          run.saves.clear();
          run.before.clear();
        } else if (key == _end) {
          if (isOwn(v) && run.taken.isNotEmpty) done = run;
          run = fresh();
        } else if (key == _save && own && v.kind != 0) {
          run.saves.add((v.value as num).toInt());
        } else if (key == _node && own && v.kind == 0) {
          final node = v.value as int;
          run.ran.add(node);
          final hit = _byNode[node];
          if (hit == null) continue;
          run.taken.remove(hit.$1);
          run.taken[hit.$1] = hit.$2;
          run.before[hit.$1] = run.saves.length;
        }
      }
    }
    return run.taken.isEmpty ? done : run;
  }

  /// The run whose dialog nodes are [nodes], each at the place where it ran
  /// last.
  StoryRun runOf(Iterable<int> nodes) {
    final run = StoryRun({}, {});
    for (final n in nodes) {
      run.ran.add(n);
      if (_byNode[n] case (final id, final option)) {
        run.taken.remove(id);
        run.taken[id] = option;
      }
    }
    return run;
  }

  static final _node = symbolOfLua('Executing Dialog Node');
  static final _begin = symbolOfLua('Begin Episode');
  static final _end = symbolOfLua('End Episode');
  static final _save = symbolOfLua('Save Serial');
}

/// The dialog nodes of [log] since the last episode began, each once at the
/// place where it ran last.
List<int> episodeNodes(EventStore log) {
  final out = <int>[], seen = <int>{};
  for (final e in log.events.reversed) {
    if (e.valuesOf(EpisodeStory._begin) != null) break;
    for (final v in e.valuesOf(EpisodeStory._node) ?? const <LoggedValue>[]) {
      if (v.kind == 0 && seen.add(v.value as int)) out.add(v.value as int);
    }
  }
  return out.reversed.toList();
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

/// The texts of the notifications by the symbol of the start node in the
/// episode's `ui_episode` dialog, each the first text after the start.
Map<int, String> _noteTexts(String slice) {
  final f = sliceGameFile(slice, 'flows/ui_episode.flow.json');
  if (f == null) return const {};
  final lines = _lines(slice, 'ui_episode');
  final nodes = {
    for (final n
        in ((jsonDecode(f.readAsString()) as Map)['nodes'] as List).cast<Map>())
      n['id'] as String: n,
  };
  final out = <int, String>{};
  for (final n in nodes.values) {
    final name = (n['name'] as Map?)?[r'$sym'] as String?;
    if (n['kind'] != 'start' || name == null) continue;
    var id = _Dialog._to(n['next']);
    for (var i = 0; id != null && i < 16; i++) {
      final t = nodes[id];
      if (t?['kind'] == 'text') {
        final text = lines[(t!['langId'] as num?)?.toInt()]?.$2 ?? '';
        if (text.isNotEmpty) out[parseHex64(name)] = text;
        break;
      }
      // The first case stands for a note whose name depends on the story.
      final cases = t?['cases'] as List?;
      id = _Dialog._to(
        (cases?.firstOrNull as Map? ?? t)?[cases == null ? 'next' : 'link'],
      );
    }
  }
  return out;
}

/// The subtitle colours of an episode's characters.
final class _Colors {
  _Colors(String slice) {
    for (final f in sliceFiles(slice, 'json/prop')) {
      final name = f.baseName.toLowerCase();
      if (name.startsWith('skm1_')) {
        _files[name.replaceAll('.prop.json', '').substring(5)] = f;
      }
    }
  }

  static final _key = symbolOfLua('Speaker - Subtitle Color');

  final _files = <String, GameFile>{};
  final _known = <String, String?>{};

  /// The colour of the character with the voice [speaker], of whom a season
  /// can have several bodies, such as `petra` and `petraArmored201`.
  String? of(String speaker) => _known.putIfAbsent(speaker, () {
    final voice = speaker.toLowerCase();
    if (voice.isEmpty) return null;
    final names = _files.keys.where((n) => n.startsWith(voice)).toList()
      ..sort((a, b) => a.length - b.length);
    for (final n in names) {
      final root = (jsonDecode(_files[n]!.readAsString()) as Map)['root'];
      for (final p in ((root as Map)['props'] as List? ?? const [])) {
        if (parseHex64((p as Map)['key'][r'$sym'] as String) != _key) continue;
        return '#${[for (final c in (p['value'] as List).take(3)) ((c as num).clamp(0, 1) * 255).round().toRadixString(16).padLeft(2, '0')].join()}';
      }
    }
    return null;
  });
}

/// The nodes of a dialog and the links between them.
final class _Dialog {
  _Dialog(Map flow, this._carried) {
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

  static final _call = RegExp(
    r'Notification_Show(?:Choice|Branch)\s*\(\s*"([^"]+)"',
  );

  final Map<int, List<String>> _carried;
  final _nodes = <String, Map>{};

  /// The node that holds an option or a case.
  final _holder = <String, Map>{};

  Map? choice(String id) =>
      _nodes[id]?['kind'] == 'choices' ? _nodes[id] : null;

  static String? _to(Object? link) => (link as Map?)?['to'] as String?;

  /// The notification after each option, by the choices node and the option's
  /// place in it, with the text that [text] has for its name. An option of
  /// several notifications keeps the first.
  Map<String, Map<int, String>> notes(Map<int, String> text) {
    final out = <String, Map<int, String>>{};
    for (final n in _nodes.values) {
      if (n['kind'] != 'script') continue;
      final name = _call.firstMatch(n['script'] as String? ?? '')?[1];
      final note = name == null ? null : text[symbolOfLua(name)];
      if (note == null) continue;
      var cur = n;
      // A case of a conditional on the way goes on from the conditional.
      for (var i = 0; i < 64; i++) {
        final to = _to(cur['prev']);
        final at = _holder[to];
        if (at != null && at['kind'] == 'choices') {
          final k = _options(at).indexWhere((c) => c['id'] == to);
          (out[at['id'] as String] ??= {}).putIfAbsent(k, () => note);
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

  /// The voice name and the text of the last line of the exchange before [n],
  /// both empty when another choice comes first. A shout such as "Augh!" gives
  /// way to the line before it.
  (String, String) _question(Map n, Map<int, (String, String)> lines) {
    const none = ('', '');
    Map? cur = n;
    for (var i = 0; i < 20; i++) {
      final to = _to(cur!['prev']);
      final at = _holder[to];
      if (at?['kind'] == 'choices') return none;
      cur = at ?? _nodes[to];
      if (cur == null) return none;
      if (cur['kind'] != 'exchange') continue;
      // The entries have the order of play. The lines have that of their making.
      final byKey = {
        for (final l in (cur['lines'] as Map?)?['lines'] as List? ?? const [])
          (l as Map)['key']: (l['langId'] as num?)?.toInt(),
      };
      final said = [
        for (final e in (cur['entries'] as List? ?? const []).cast<Map>())
          if (lines[e['type'] == 1 ? byKey[e['id']] : null] case (
            final who,
            final text,
          ) when stripDirections(text).trim().isNotEmpty)
            (who, stripDirections(text).trim()),
      ];
      if (said.isEmpty) continue;
      return said.lastWhere((l) => l.$2.length >= 12, orElse: () => said.last);
    }
    return none;
  }

  /// The nodes that each option of [choices] alone leads to.
  List<Set<int>> _own(Map choices) {
    final chains = [for (final o in _options(choices)) _chain(_to(o['link']))];
    final shared = <String, int>{};
    for (final id in chains.expand((c) => c)) {
      shared[id] = (shared[id] ?? 0) + 1;
    }
    return [
      for (final c in chains)
        {
          for (final id in c)
            if (shared[id] == 1) parseHex64(id),
        },
    ];
  }

  /// The later episodes that ask for one of [nodes], in story order.
  List<String> _askers(Set<int> nodes) =>
      {for (final n in nodes) ...?_carried[n]}.toList()..sort();

  /// A later episode asks for an option of [choices].
  bool asked(Map choices) => _own(choices).any((n) => _askers(n).isNotEmpty);

  /// The language id of the text that an option [o] without one takes from
  /// the first case or sequence element after it that has a text
  /// (docs/formats/telltale/dialog-choices.md, "Evaluation B").
  int? _textAfter(Map o) {
    for (final id in _chain(_to(o['link']))) {
      for (final v in _nodes[id]!.values.whereType<List>()) {
        for (final c in v.whereType<Map>()) {
          final props = ((c['props'] as Map?)?['user'] as Map?)?['props'];
          for (final p in (props as List? ?? const []).cast<Map>()) {
            if (parseHex64((p['key'] as Map)[r'$sym'] as String) != _text) {
              continue;
            }
            if ((p['value'] as Map?)?['mID'] case final num n) return n.toInt();
          }
        }
      }
    }
    return null;
  }

  static final _text = symbolOfLua('Choice Display Text');

  StoryChoice story(
    String name,
    Map node,
    Map table,
    List<List<String>> readers,
    Map<String, Map<int, String>> notes,
    Map<int, (String, String)> lines,
    _Colors colors,
  ) {
    final own = _own(node);
    final (speaker, question) = _question(node, lines);
    final rows = (table['options'] as List).cast<Map>();
    return StoryChoice(
      dialog: name,
      node: node['id'] as String,
      speaker: speaker,
      color: colors.of(speaker),
      question: question,
      options: [
        for (final (i, nodes) in own.indexed)
          StoryOption(
            index: i,
            text:
                lines[rows[i]['lineId'] ?? _textAfter(_options(node)[i])]?.$2 ??
                '',
            note: notes[node['id']]?[i],
            readers: readers[i],
            episodes: _askers(nodes),
            nodes: nodes,
          ),
      ],
    );
  }
}
