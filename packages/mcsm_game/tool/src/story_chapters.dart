// The chapter files of the flowchart (mods/examples/flowchart/story), read
// for the tool that makes their first version and for their test, with the
// sources of an episode's order: its prepared points, the dialogs of their
// scenes and the save logs of recorded runs.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_lua_native/prismarine_lua_native.dart';

/// The episodes of both seasons.
const storyEpisodes = [
  'ep101', 'ep102', 'ep103', 'ep104', 'ep105', 'ep106', 'ep107', 'ep108', //
  'ep201', 'ep202', 'ep203', 'ep204', 'ep205',
];

/// The slice of [episode] that the tools read. The dialogs of both Jesses
/// have the same nodes.
String storySlice(String episode) => convertedSlice(
  '${episode}_male',
  season: episode.startsWith('ep2') ? 's2' : 's1',
);

/// An entry of a chapter: a [ChapterChoice] or the [ChapterWays] of a split.
sealed class ChapterItem {}

final class ChapterChoice extends ChapterItem {
  ChapterChoice(this.id, {this.labels = const [], this.question});

  /// The choice, of the form `dialog#node`.
  final String id;

  /// Our own words for the options without a text, in their order.
  final List<String> labels;
  final String? question;

  String get dialog => id.split('#').first;
}

final class ChapterWays extends ChapterItem {
  ChapterWays(this.ways);
  final List<ChapterWay> ways;
}

final class ChapterWay {
  ChapterWay({
    required this.title,
    required this.when,
    required this.after,
    required this.point,
    required this.choices,
  });

  final String title;

  /// Nodes of the form `dialog#node`. A log with one of them has gone this way.
  final List<String> when;

  /// The key choice and its option, counted from 1, that lead here.
  final (String, int)? after;
  final int? point;
  final List<ChapterChoice> choices;
}

final class StoryChapter {
  StoryChapter({
    required this.title,
    required this.act,
    required this.point,
    required this.items,
  });

  final String title;
  final int act;
  final int? point;
  final List<ChapterItem> items;

  /// The choices in their order, those of each way after one another.
  Iterable<ChapterChoice> get choices => items.expand(
    (i) => switch (i) {
      ChapterChoice() => [i],
      ChapterWays() => i.ways.expand((w) => w.choices),
    },
  );

  Iterable<ChapterWay> get ways =>
      items.whereType<ChapterWays>().expand((w) => w.ways);

  /// The dialogs of the choices and of the nodes that tell the ways.
  Set<String> get dialogs => {
    for (final c in choices) c.dialog,
    for (final w in ways)
      for (final n in w.when) n.split('#').first,
  };
}

/// The chapters of the Lua file [f]. Throws a [FormatException] for a value
/// or a field that the format lacks.
List<StoryChapter> readChapters(File f) {
  final vm = LuaVm(
    config: LuaProfile.minecraft2,
    compiler: const NativeLuaCompiler(mode: LuaNumberMode.float32),
  );
  final chunk = vm.load(
    Uint8List.fromList(f.readAsBytesSync()),
    '=${f.uri.pathSegments.last}',
  );
  final out = vm.call(chunk, const []);
  return [
    for (final c in _list(out.first, 'the file'))
      () {
        final t = _table(c, 'a chapter', const [
          'title', 'act', 'point', 'choices', //
        ]);
        final title = _text(t, 'title')!;
        return StoryChapter(
          title: title,
          act: _number(t, 'act')!,
          point: _number(t, 'point'),
          items: [for (final i in _list(t.getStr('choices'), title)) _item(i)],
        );
      }(),
  ];
}

ChapterItem _item(Object? v) {
  if (v is LuaTable && v.getStr('ways') != null) {
    _table(v, 'a split', const ['ways']);
    return ChapterWays([
      for (final w in _list(v.getStr('ways'), 'ways')) _way(w),
    ]);
  }
  return _choice(v);
}

ChapterChoice _choice(Object? v) {
  if (v is! LuaTable) return ChapterChoice(luaText(v));
  final t = _table(v, 'a choice', const ['id', 'labels', 'question']);
  return ChapterChoice(
    _text(t, 'id')!,
    labels: _texts(t, 'labels'),
    question: _text(t, 'question', needed: false),
  );
}

ChapterWay _way(Object? v) {
  final t = _table(v, 'a way', const [
    'title', 'when', 'after', 'point', 'choices', //
  ]);
  final after = t.getStr('after');
  return ChapterWay(
    title: _text(t, 'title')!,
    when: _texts(t, 'when'),
    after: after == null
        ? null
        : switch (_list(after, 'after')) {
            [final id, final num option] => (luaText(id), option.toInt()),
            _ => throw const FormatException('after: { id, option }'),
          },
    point: _number(t, 'point'),
    choices: [
      for (final c in _list(t.getStr('choices') ?? LuaTable(), 'choices'))
        _choice(c),
    ],
  );
}

/// The text of the Lua string [v], whose bytes are UTF-8.
String luaText(Object? v) => v is String
    ? utf8.decode(latin1.encode(v))
    : throw FormatException('a string and not $v');

LuaTable _table(Object? v, String what, List<String> fields) {
  if (v is! LuaTable) throw FormatException('$what is a table and not $v');
  for (var e = v.next(null); e != null; e = v.next(e.$1)) {
    if (!fields.contains(e.$1)) {
      throw FormatException('$what has no field ${e.$1}');
    }
  }
  return v;
}

List<Object?> _list(Object? v, String what) => v is LuaTable
    ? [for (var i = 1; i <= v.length(); i++) v.getInt(i)]
    : throw FormatException('$what: a list and not $v');

String? _text(LuaTable t, String key, {bool needed = true}) {
  final v = t.getStr(key);
  return v == null && !needed ? null : luaText(v);
}

List<String> _texts(LuaTable t, String key) => [
  for (final v in _list(t.getStr(key) ?? LuaTable(), key)) luaText(v),
];

int? _number(LuaTable t, String key) => (t.getStr(key) as num?)?.toInt();

/// The prepared points of [slice] in the order that numbers them, down each
/// column of the debug menu from the left one. Headings count.
List<DebugMenuEntry> storyPoints(String slice) {
  final session = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
  try {
    return session.debugMenuEntries()..sort(
      (a, b) => a.column != b.column ? a.column - b.column : a.row - b.row,
    );
  } finally {
    session.dispose();
  }
}

final _dialogName = RegExp(r'\\?"(env_\w+?)(?:\.dlog)?\\?"');
final _sceneName = RegExp(r'"(adv_\w+)');

/// The dialogs, in lower case, that the prepared [point] can play. They are
/// those that its command, its scene script and its scenes' files mention, the
/// one with the scene's name and those that these dialogs go on to.
Set<String> sceneDialogs(String slice, DebugMenuEntry point) {
  final script = point.script!;
  final name = script.endsWith('.lua')
      ? script.substring(0, script.length - 4)
      : script;
  final lua = sliceGameFile(slice, 'scripts/view/$name.lua')?.readAsString();
  if (lua == null) return const {};
  final out = <String>{};
  void add(String? text) {
    for (final m in _dialogName.allMatches(text ?? '')) {
      out.add(m[1]!.toLowerCase());
    }
  }

  add(lua);
  add(point.command?.replaceAll("'", '"'));
  for (final m in _sceneName.allMatches(lua)) {
    final scene = m[1]!;
    out.add('env_${scene.substring(4)}'.toLowerCase());
    add(sliceGameFile(slice, 'json/scene/$scene.scene.json')?.readAsString());
    add(sliceGameFile(slice, 'json/prop/$scene.prop.json')?.readAsString());
  }
  for (final f in sliceFiles(slice, 'flows')) {
    final dialog = f.baseName.replaceAll('.flow.json', '').toLowerCase();
    if (out.contains(dialog)) add(f.readAsString());
  }
  return out;
}

final _saveLog = RegExp(r'_saveslot\d_id\.estore\.json$');

/// The event logs of playthroughs, each with its reader. They are the logs
/// that the game ships for episodes that nobody played and those of the save
/// slots below the folders [roots] of the data folder.
List<({String name, String Function() read})> storyLogs([
  List<String> roots = const ['corpus/runs', 'evidence', 'saves'],
]) => [
  // The last episode of the first season and any of the second hold them.
  for (final e in const ['ep108', 'ep201'])
    for (final f in sliceFiles(storySlice(e), 'estores'))
      (name: f.baseName, read: f.readAsString),
  for (final r in roots)
    if (Directory(mcsmPath(r)) case final d when d.existsSync())
      for (final f in d.listSync(recursive: true, followLinks: false))
        // An autopilot presses what a player cannot reach.
        if (f is File &&
            _saveLog.hasMatch(f.path) &&
            !slashed(f.path).contains('/probe/'))
          (name: f.path, read: f.readAsStringSync),
];

/// A run of an episode in a save log: the ids of its dialog nodes in order.
/// A run without an [end] was left early or started late.
typedef LoggedRun = ({String episode, List<int> nodes, bool begun, bool ended});

final _node = symbolOfLua('Executing Dialog Node');
final _begin = symbolOfLua('Begin Episode');
final _end = symbolOfLua('End Episode');
final _sets = {
  for (final e in storyEpisodes) symbolOfLua('Minecraft${e.substring(2)}'): e,
};

/// The runs that the log with the JSON [text] holds. The nodes before the first begin count
/// for every episode of [episodes].
List<LoggedRun> storyRuns(
  String text, [
  List<String> episodes = storyEpisodes,
]) {
  final log = EventStore.fromJson(jsonDecode(text) as Map);
  final out = <LoggedRun>[];
  String? episode;
  var nodes = <int>[];
  void close({required bool ended}) {
    if (nodes.isEmpty) return;
    for (final e in episode == null ? episodes : [episode]) {
      if (episodes.contains(e)) {
        out.add((
          episode: e,
          nodes: nodes,
          begun: episode != null,
          ended: ended,
        ));
      }
    }
    nodes = [];
  }

  for (final e in log.events) {
    for (final (key, values) in e.data) {
      final v = values.firstOrNull;
      if (v == null) continue;
      if (key == _begin) {
        close(ended: false);
        // The first season logs the episode's set and the second its number.
        episode = v.kind == 0
            ? _sets[v.value]
            : 'ep20${(v.value as num).toInt()}';
      } else if (key == _end) {
        close(ended: true);
      } else if (key == _node && v.kind == 0) {
        nodes.add(v.value as int);
      }
    }
  }
  close(ended: false);
  return out;
}

/// Finds the key choices that a run took.
final class StoryTaken {
  StoryTaken(EpisodeStory story)
    : _by = {
        for (final c in story.choices)
          for (final o in c.options)
            for (final n in o.nodes) n: (c.id, o.index),
      };

  final Map<int, (String, int)> _by;

  /// The choices among the [nodes] of a run, each with its option, in the
  /// order of the run. A choice made again stands again.
  List<(String, int)> of(List<int> nodes) {
    final out = <(String, int)>[];
    for (final n in nodes) {
      final hit = _by[n];
      if (hit != null && (out.isEmpty || out.last != hit)) out.add(hit);
    }
    return out;
  }
}

/// The story of [episode], with what the episodes after it ask for.
EpisodeStory storyOf(String episode) {
  final slice = storySlice(episode);
  return EpisodeStory.read(
    slice,
    jsonDecode(sliceGameFile(slice, 'cooked/branches.json')!.readAsString())
        as Map,
    later: [
      for (final e in storyEpisodes.skip(storyEpisodes.indexOf(episode) + 1))
        (id: e, season: int.parse(e[2]), slice: storySlice(e)),
    ],
  );
}

/// The nodes of the dialog [name].
List<Map> dialogNodes(String slice, String name) =>
    ((jsonDecode(sliceGameFile(slice, 'flows/$name.flow.json')!.readAsString())
                as Map)['nodes']
            as List)
        .cast<Map>();
