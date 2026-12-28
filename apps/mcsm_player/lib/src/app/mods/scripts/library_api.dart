// The calls of the part `saves` in the `Player` table: the episodes,
// playthroughs and choices, and the start of an episode.
import 'dart:io' show File;

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_game/mcsm_game.dart' show luaText;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';

import '../../menu/jesse_choice.dart' show jesseVoice;
import 'player_api.dart' show needPart;
import 'player_scripts.dart';
import 'script_library.dart';

/// Adds the calls of the part `saves` for [r].
void libraryCalls(
  PlayerScripts scripts,
  ScriptRun r,
  void Function(String name, LuaCFunction f) add,
) {
  final library = scripts.library;
  void fn(String name, LuaCFunction f) => add(name, (L) {
    needPart(L, r, 'saves', name);
    return f(L);
  });

  /// The episode that argument [n] gives by its id.
  LibraryEpisode? episode(LuaThread L, int n, String call) {
    final id = luaText(L.checkString(n));
    if (library.episodes == null) return null;
    return library.episode(id) ??
        L.luaError("Player.$call: there is no episode '$id'");
  }

  /// Pushes the JSON value that [body] gives.
  int give(LuaThread L, Object? value) {
    L.push(luaOfJson(value));
    return 1;
  }

  fn('Episodes', (L) => give(L, _episodes(library)));
  fn('Playthroughs', (L) {
    final n = L.checkNumber(1);
    return give(L, _playthroughs(library, n.toInt()));
  });
  fn('Choices', (L) {
    final slot = luaText(L.checkString(1));
    final e = episode(L, 2, 'Choices');
    return give(L, e == null ? null : _choices(library, slot, e));
  });
  fn('Branches', (L) {
    final e = episode(L, 1, 'Branches');
    return give(L, e == null ? null : library.branches(e));
  });
  fn('Story', (L) {
    final e = episode(L, 1, 'Story');
    final slot = L.arg(2) == null ? null : luaText(L.checkString(2));
    return give(L, e == null ? null : _story(library, e, slot));
  });
  fn('Ran', (L) {
    final slot = luaText(L.checkString(1));
    final e = episode(L, 2, 'Ran');
    final node = luaText(L.checkString(3)).split('#').last;
    if (!_nodeId.hasMatch(node)) {
      L.luaError("Player.Ran: '$node' is not the id of a node");
    }
    L.push(
      e == null
          ? null
          : library.run(e, slot)?.run.ran.contains(parseHex64(node)),
    );
    return 1;
  });
  fn('AskedBy', (L) {
    final e = episode(L, 1, 'AskedBy');
    final node = luaText(L.checkString(2)).split('#').last;
    if (!_nodeId.hasMatch(node)) {
      L.luaError("Player.AskedBy: '$node' is not the id of a node");
    }
    final story = e == null ? null : library.story(e);
    return give(
      L,
      story == null ? null : story.carried[parseHex64(node)] ?? const [],
    );
  });
  fn('Points', (L) {
    final e = episode(L, 1, 'Points');
    return give(L, e == null ? null : _points(library, e));
  });
  fn('Start', (L) {
    final t = L.arg(1);
    if (t is! LuaTable) L.typeErrorArg(1, 'table');
    if (!scripts.pressed) {
      L.luaError(
        'Player.Start: it works only in a function that a press of the '
        'player calls',
      );
    }
    final fields = switch (jsonOfLua(L, t, 'Player.Start')) {
      final Map<String, Object?> m => m,
      _ => const <String, Object?>{},
    };
    try {
      L.push(scripts.start(library.startOf(_asked(fields))));
    } on StartRefused catch (e) {
      L.luaError('Player.Start: ${e.reason}');
    }
    return 1;
  });
}

final _nodeId = RegExp(r'^[0-9a-f]{16}$');

const _texts = {'episode', 'playthrough', 'save', 'jesse', 'choices', 'import'};

ScriptStart _asked(Map<String, Object?> t) {
  for (final MapEntry(:key, :value) in t.entries) {
    final fits = switch (key) {
      'new' => value is bool,
      'point' || 'copy' => value is num,
      _ => _texts.contains(key) && value is String,
    };
    if (!fits) {
      throw StartRefused(
        _texts.contains(key) || const {'new', 'point', 'copy'}.contains(key)
            ? "'$key' has a wrong value"
            : "there is no field '$key'",
      );
    }
  }
  String? text(String key) => t[key] as String?;
  return ScriptStart(
    episode:
        text('episode') ?? (throw const StartRefused("'episode' is missing")),
    playthrough: text('playthrough'),
    fresh: t['new'] == true,
    save: text('save'),
    point: (t['point'] as num?)?.toInt(),
    copy: (t['copy'] as num?)?.toInt(),
    jesse: text('jesse'),
    choices: text('choices'),
    import: text('import'),
  );
}

List<Object?>? _episodes(ScriptLibrary l) {
  final all = l.episodes;
  if (all == null) return null;
  return [
    for (final e in all)
      {
        'id': ScriptLibrary.idOf(e.entry),
        'season': e.entry.season,
        'number': e.entry.number,
        'title': e.title,
        'ready': e.entry.problem == null,
      },
  ];
}

List<Object?>? _playthroughs(ScriptLibrary l, int season) {
  final d = l.seasons[season]?.data;
  if (d == null) return null;
  String? id(String project) => l.episodes
      ?.where(
        (e) =>
            e.entry.season == season &&
            e.entry.episodeSet.toLowerCase() == project.toLowerCase(),
      )
      .map((e) => ScriptLibrary.idOf(e.entry))
      .firstOrNull;
  return [
    for (final slot in l.playthroughs(season))
      {
        'id': slot,
        'season': season,
        if (d.jesse[slot] case final look?) 'jesse': jesseVoice(season, look),
        'finished': [
          for (final e in l.episodes ?? const <LibraryEpisode>[])
            if (e.entry.season == season &&
                (d.finished[slot]?.contains(e.entry.number) ?? false))
              ScriptLibrary.idOf(e.entry),
        ],
        'saves': [
          for (final s
              in d.saves.where((s) => s.slot == slot).toList()
                ..sort((a, b) => a.date.compareTo(b.date)))
            {
              'id': s.bundle,
              'episode': ?id(s.project),
              'date': s.date,
              'mods': s.mods,
              'picture': ScriptLibrary.previewName(season, slot, s.serial),
            },
        ],
      },
  ];
}

/// The choices as Your Choices shows them: those of the game's own data, else
/// the ones that others in the story remember.
List<Object?>? _choices(ScriptLibrary l, String slot, LibraryEpisode e) {
  final season = l.seasons[e.entry.season];
  if (season == null) return null;
  final n = e.entry.number;
  final own = [
    for (final c in season.data.choices)
      if (c.slot == slot && c.episode == n)
        {
          'choice': ScriptLibrary.plain(c.choice),
          'option': ScriptLibrary.plain(c.option),
          'percent': c.percent,
        },
  ];
  final marks = season.marks;
  if (own.isEmpty && marks == null) return null;
  return [
    ...own,
    for (final m in marks ?? const [])
      if (m.slot == slot && m.episode == n)
        {
          'option': ScriptLibrary.plain(m.option),
          'note': ScriptLibrary.plain(m.note),
        },
  ];
}

/// The key choices of [e]. With the playthrough [slot] each has the number of
/// the option taken, and the list waits for the playthrough's log.
List<Object?>? _story(ScriptLibrary l, LibraryEpisode e, String? slot) {
  final story = l.story(e);
  final done = slot == null ? null : l.run(e, slot), run = done?.run;
  if (story == null || (slot != null && run == null)) return null;
  Map<String, Object?> save(String id) {
    final saves = done?.saves;
    final n = saves == null ? null : run?.saveBefore(id, saves.containsKey);
    if (n == null) return const {};
    return {
      'save': n,
      if (File(saves![n]!.preview).existsSync())
        'picture': ScriptLibrary.previewName(e.entry.season, slot!, n),
    };
  }

  return [
    for (final c in story.choices)
      {
        'id': c.id,
        'dialog': c.dialog,
        'speaker': c.speaker,
        'color': ?c.color,
        'question': ScriptLibrary.plain(c.question),
        if (run?.taken[c.id] case final n?) 'taken': n + 1,
        ...save(c.id),
        'options': [
          for (final o in c.options)
            {
              'text': ScriptLibrary.plain(o.text),
              if (o.note case final n?) 'note': ScriptLibrary.plain(n),
              'readers': o.readers,
              'episodes': o.episodes,
            },
        ],
      },
  ];
}

/// The points under the headings of the game's own menu. A heading is no
/// entry, and the numbers count it.
List<Object?>? _points(ScriptLibrary l, LibraryEpisode e) {
  final all = l.points(e);
  if (all == null) return null;
  var group = '';
  final out = <Object?>[];
  for (final (i, d) in all.indexed) {
    if (d.script == null) {
      group = ScriptLibrary.plain(d.text);
      continue;
    }
    out.add({
      'number': i + 1,
      'title': ScriptLibrary.plain(d.text),
      'group': group,
    });
  }
  return out;
}
