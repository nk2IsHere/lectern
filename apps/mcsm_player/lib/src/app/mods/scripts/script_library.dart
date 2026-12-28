// The episodes, playthroughs and choices as the player scripts see them, and
// the starts that they ask for. The main menu reads the stores and hands its
// lists over (docs/areas/player.md, "Player scripts").
import 'dart:convert';
import 'dart:io' show File;
import 'dart:isolate';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_game/mcsm_game.dart'
    show
        DebugMenuEntry,
        EpisodeStory,
        EventStore,
        SlotSave,
        StoryEpisode,
        StoryRun,
        UserStore,
        keptPreview,
        slotLogName,
        slotSaves,
        slotStem;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show stripMarkup;

import '../../menu/choice_record.dart' show MenuMark;
import '../../menu/game_catalog.dart';
import '../../menu/game_menu.dart' show MenuStart;
import '../../menu/jesse_choice.dart';
import '../../menu/menu_service.dart';
import '../../menu/playthrough.dart' show nextFreeSlot;
import '../../realtime/skip_rows.dart' show gamePointsOf;

/// An episode of the game folder with its [title] in the menu's words.
typedef LibraryEpisode = ({CatalogEntry entry, String title});

/// A season as the main menu read it, with the folder of its saves. The
/// choices are null while they are read.
typedef LibrarySeason = ({
  MenuSeasonData data,
  List<MenuMark>? marks,
  String? store,
});

/// The reason that a start cannot be made, for the script that asked.
final class StartRefused implements Exception {
  const StartRefused(this.reason);
  final String reason;
}

/// A start that a script asks for, the fields of `Player.Start`.
final class ScriptStart {
  const ScriptStart({
    required this.episode,
    this.playthrough,
    this.fresh = false,
    this.save,
    this.point,
    this.jesse,
    this.choices,
    this.import,
    this.copy,
  });

  final String episode;
  final String? playthrough, save, jesse, choices, import;

  /// A new playthrough (`new`).
  final bool fresh;

  /// The number of a game point.
  final int? point;

  /// The number of a save of [playthrough], from which a copy of it starts.
  final int? copy;
}

/// What a playthrough did in an episode and its saves by their numbers.
typedef LibraryRun = ({StoryRun run, Map<int, SlotSave> saves});

/// The `choices` of `Player.Start` with the values of a new game's start.
const startChoices = {'own': 'save', 'random': 'random', 'a': 'A', 'b': 'B'};

final class ScriptLibrary {
  ScriptLibrary({required void Function() changed, required this.log})
    : _changed = changed;

  final void Function() _changed;
  final void Function(String line) log;

  /// The episodes in story order, or null until the main menu showed.
  List<LibraryEpisode>? episodes;
  Map<int, LibrarySeason> seasons = const {};

  /// Starts an episode as the main menu does.
  void Function(MenuStart start)? onStart;

  /// The time that the main menu gave its lists.
  DateTime _taken = DateTime(0);

  /// Takes the main menu's lists.
  void take(List<LibraryEpisode> episodes, Map<int, LibrarySeason> seasons) {
    _taken = DateTime.now();
    _reading.clear();
    // An episode more can ask for the choices of those before it.
    if (episodes.length != this.episodes?.length) _stories.clear();
    this.episodes = episodes;
    this.seasons = seasons;
    _changed();
  }

  LibraryEpisode? episode(String id) =>
      episodes?.where((e) => idOf(e.entry) == id).firstOrNull;

  /// The id of an episode, such as `ep201`, as `Player.Session` gives it.
  static String idOf(CatalogEntry e) => e.declared?.slice.name ?? e.name;

  /// The ids of [season]'s playthroughs in the order of their slots.
  List<String> playthroughs(int season) {
    final d = seasons[season]?.data;
    if (d == null) return const [];
    int number(String slot) =>
        int.tryParse(RegExp(r'\d+').firstMatch(slot)?[0] ?? '') ?? 1;
    return {for (final s in d.saves) s.slot, ...d.jesse.keys}.toList()
      ..sort((a, b) => number(a) - number(b));
  }

  /// The game points of [e], or null while they are read. The lists count as
  /// changed once they are there.
  List<DebugMenuEntry>? points(LibraryEpisode e) =>
      gamePointsOf(e.entry.path, _changed, log: log);

  final _branches = <String, Object?>{};

  /// The branch table of [e] as JSON values, or null without one.
  Object? branches(LibraryEpisode e) => _branches.putIfAbsent(e.entry.name, () {
    final f = sliceGameFile(e.entry.path, 'cooked/branches.json');
    return f == null ? null : jsonDecode(f.readAsString());
  });

  final _stories = <String, EpisodeStory?>{};
  final _runs = <String, (DateTime, LibraryRun)>{};
  final _reading = <String>{};

  /// The key choices of [e], or null while they are read and for an episode
  /// without a branch table. The lists count as changed once they are there.
  EpisodeStory? story(LibraryEpisode e) {
    final path = e.entry.path;
    if (_stories.containsKey(path)) return _stories[path];
    final after = [
      for (final o in episodes!.skip(episodes!.indexOf(e) + 1))
        (id: idOf(o.entry), season: o.entry.season, slice: o.entry.path),
    ];
    _read('story of ${idOf(e.entry)}', path, () => _storyApart(path, after), (
      s,
    ) {
      _stories[path] = s;
    });
    return null;
  }

  // The closure for the worker isolate is made in a static function. One that
  // is made in a method takes the whole library with it, and its timers cannot
  // be sent.
  static Future<EpisodeStory?> _storyApart(
    String path,
    List<StoryEpisode> later,
  ) => Isolate.run(() => _readStory(path, later));

  static Future<LibraryRun> _runApart(
    EpisodeStory story,
    String store,
    String slot,
    String set,
    int number,
  ) => Isolate.run(() => _readRun(story, store, slot, set, number));

  static EpisodeStory? _readStory(String path, List<StoryEpisode> later) {
    final table = sliceGameFile(path, 'cooked/branches.json');
    return table == null
        ? null
        : EpisodeStory.read(
            path,
            jsonDecode(table.readAsString()) as Map,
            later: later,
          );
  }

  /// Asks the running game for the dialog nodes of the episode so far. The
  /// answer comes to [tell].
  void Function(String slot)? ask;

  /// The episode and the slot of the running game, the nodes that it told and
  /// whether it was asked since something changed.
  (String, String)? _playing;
  List<int>? _nodes;
  bool _asked = false;

  /// A game with the episode [id] and the playthrough [slot] runs, or none.
  void playing(String? id, String? slot) {
    _playing = id == null || slot == null ? null : (id, slot);
    _nodes = null;
    _asked = false;
  }

  /// The running game went on. The next look at its choices asks it again.
  void stale() => _asked = false;

  /// Takes the nodes of the running game, 16 digits each.
  void tell(String nodes) {
    _nodes = [
      for (var i = 0; i + 16 <= nodes.length; i += 16)
        parseHex64(nodes.substring(i, i + 16)),
    ];
    _changed();
  }

  /// What the playthrough [slot] did in [e], or null while it is read. The
  /// game writes its log as it saves and tells the running episode's part.
  LibraryRun? run(LibraryEpisode e, String slot) {
    final told = story(e);
    final saved = _saved(e, slot, told);
    if (_playing == (idOf(e.entry), slot)) {
      if (!_asked) {
        _asked = true;
        ask?.call(slot.split('.').first);
      }
      final nodes = _nodes;
      if (told == null || nodes == null) return null;
      final now = told.runOf(nodes), last = saved?.run;
      // A choice since the last save comes after all of them.
      final saves = last?.saves ?? const <int>[];
      return (
        run: StoryRun(
          now.taken,
          now.ran,
          saves: saves,
          before: {
            for (final id in now.taken.keys)
              id: last?.before[id] ?? saves.length,
          },
        ),
        saves: saved?.saves ?? const {},
      );
    }
    return saved;
  }

  /// What the event log of [slot] on disk has of [e].
  LibraryRun? _saved(LibraryEpisode e, String slot, EpisodeStory? told) {
    final store = seasons[e.entry.season]?.store;
    if (told == null || store == null) return null;
    final log = File(UserStore.logPath(store, slotLogName(slot)));
    if (!log.existsSync()) {
      return const (run: StoryRun({}, {}), saves: {});
    }
    final at = log.lastModifiedSync();
    final id = '$slot ${e.entry.path}';
    final known = _runs[id];
    if (known == null || known.$1 != at) {
      final (set, number) = (e.entry.episodeSet, e.entry.number);
      _read(
        'log of $slot',
        id,
        () => _runApart(told, store, slot, set, number),
        (r) => _runs[id] = (at, r),
      );
    }
    return known?.$2;
  }

  static LibraryRun _readRun(
    EpisodeStory story,
    String store,
    String slot,
    String set,
    int number,
  ) {
    final log = File(UserStore.logPath(store, slotLogName(slot)));
    return (
      run: story.run(
        EventStore.fromJson(jsonDecode(log.readAsStringSync()) as Map),
        set,
        number,
      ),
      saves: slotSaves(store, slot),
    );
  }

  /// The name for the widget `Picture` of the preview of the save number
  /// [save] of [season]'s playthrough [slot].
  static String previewName(int season, String slot, int save) =>
      'save/$season/${slotStem(slot)}/$save';

  /// The file of a name that [previewName] made, or null for another name and
  /// for a save without a preview.
  File? previewOf(String name) {
    final m = RegExp(r'^save/(\d)/(saveslot\d+)/(\d+)$').firstMatch(name);
    final store = m == null ? null : seasons[int.parse(m[1]!)]?.store;
    if (store == null) return null;
    final slot = '${m![2]}.bundle', save = int.parse(m[3]!);
    final f = File(
      _bundleOf(int.parse(m[1]!), slot, save) ?? keptPreview(store, slot, save),
    );
    return f.existsSync() ? f : null;
  }

  /// The preview of the save number [save] that [slot] still has.
  String? _bundleOf(int season, String slot, int save) {
    final s = seasons[season];
    for (final b in s?.data.saves ?? const <MenuSave>[]) {
      if (b.slot == slot && b.serial == save) {
        return UserStore.previewPath(s!.store!, b.bundle);
      }
    }
    return null;
  }

  /// Runs [read], once at a time for each [id], and gives the result to
  /// [take]. One that fails is not tried again until the main
  /// menu shows.
  void _read<T>(
    String what,
    String id,
    Future<T> Function() read,
    void Function(T) take,
  ) {
    if (!_reading.add(id)) return;
    read().then((r) {
      _reading.remove(id);
      take(r);
      _changed();
    }, onError: (Object e) => log('$what: $e'));
  }

  /// The text of a list without the game's markup.
  static String plain(String text) =>
      stripMarkup(text).replaceAll('\n', ' ').trim();

  /// The start that [s] asks for. It throws [StartRefused] for one that the
  /// menu would not offer. No start writes over a save.
  MenuStart startOf(ScriptStart s) {
    final e = episode(s.episode);
    if (e == null) {
      throw StartRefused("there is no episode '${s.episode}'");
    }
    final season = e.entry.season;
    final read = seasons[season];
    if (read == null) throw const StartRefused('the saves are being read');
    final data = read.data;
    if ([s.save, s.point, s.copy, s.choices ?? s.import].nonNulls.length > 1) {
      throw const StartRefused(
        "'save', 'point', 'copy' and 'choices' do not go together",
      );
    }
    if (s.copy case final n?) {
      final slot = s.playthrough, store = read.store;
      if (slot == null || s.fresh || s.jesse != null) {
        throw const StartRefused("'copy' needs 'playthrough' alone");
      }
      final saves = store == null ? null : slotSaves(store, slot);
      if (saves == null || !saves.containsKey(n)) {
        throw StartRefused("the playthrough '$slot' has no save $n");
      }
      final to = nextFreeSlot(store);
      return _playable(e.entry, data.jesse[slot], {
        'kind': 'continue',
        'slot': to,
        'copy': {'store': store, 'from': slot, 'save': n},
      });
    }
    if (s.save case final id?) {
      final save = data.saves.where((x) => x.bundle == id).firstOrNull;
      if (save == null) throw StartRefused("there is no save '$id'");
      if (save.project.toLowerCase() != e.entry.episodeSet.toLowerCase()) {
        throw StartRefused("the save '$id' is of another episode");
      }
      // The game reuses the names of its checkpoints as it plays on.
      final file = File('${read.store}/bundles/$id.json');
      if (!file.existsSync() || file.lastModifiedSync().isAfter(_taken)) {
        throw StartRefused("the save '$id' changed during play");
      }
      return _playable(e.entry, data.jesse[save.slot], {
        'kind': 'continue',
        'save': save.bundle,
        'slot': save.slot,
      });
    }
    if (s.point case final n?) {
      final all = points(e);
      if (all == null) throw const StartRefused('the points are being read');
      final d = n < 1 || n > all.length ? null : all[n - 1];
      if (d?.script == null) {
        throw StartRefused("the episode '${s.episode}' has no point $n");
      }
      return _playable(e.entry, _look(season, s.jesse), {
        'kind': 'debug',
        'script': d!.script,
        'command': ?d.command,
        'slot': nextFreeSlot(read.store),
      });
    }
    final slot = s.playthrough;
    if ((slot == null) != s.fresh) {
      throw const StartRefused("it needs either 'playthrough' or 'new'");
    }
    if (slot != null && !playthroughs(season).contains(slot)) {
      throw StartRefused("there is no playthrough '$slot'");
    }
    if (slot != null && s.jesse != null) {
      throw const StartRefused('a playthrough keeps its Jesse');
    }
    final look = slot == null
        ? _look(season, s.jesse) ?? defaultJesse(season)
        : null;
    final Object? choices;
    if (e.entry.number > 1) {
      if (s.import != null) {
        throw const StartRefused("'import' is for the first episode");
      }
      final mode = s.choices ?? (slot == null ? 'random' : 'own');
      choices = startChoices[mode];
      if (choices == null) {
        throw StartRefused(
          "'$mode' is not one of ${startChoices.keys.join(', ')}",
        );
      }
      if (slot == null && mode == 'own') {
        throw const StartRefused('a new playthrough has no choices of its own');
      }
    } else {
      choices = s.import == null ? null : _import(season, s.import!);
    }
    return _playable(e.entry, look ?? data.jesse[slot], {
      'kind': 'episode',
      'slot': slot ?? nextFreeSlot(read.store),
      'jesse': ?look,
      'choices': ?choices,
    });
  }

  /// The first look of the Jesse [voice] in [season], or null without one.
  static int? _look(int season, String? voice) {
    if (voice == null) return null;
    for (final n in jesseChoices(season)) {
      if (jesseVoice(season, n) == voice) return n;
    }
    throw StartRefused("there is no Jesse '$voice'");
  }

  /// The choices of the playthrough [slot] of the season that [season]
  /// follows, as the main menu gives them to a new game.
  String _import(int season, String slot) {
    final d = gameDeclarations();
    final from = d.seasonNumber(d.seasonAt(season)?.follows ?? '');
    final store = seasons[from]?.store;
    if (store == null || !playthroughs(from).contains(slot)) {
      throw StartRefused("there is no playthrough '$slot' to import");
    }
    return 'import:${RegExp(r'\d+').firstMatch(slot)?[0] ?? 1}:$store';
  }

  /// The start in the overlay of the Jesse [look].
  static MenuStart _playable(
    CatalogEntry entry,
    int? look,
    Map<String, Object?> start,
  ) {
    final voice = look == null ? null : jesseVoice(entry.season, look);
    if (voice != null && !entry.holds(voice)) {
      throw StartRefused("the episode is not converted for the Jesse '$voice'");
    }
    final e = voice == null ? entry : entry.withJesse(voice);
    if (e.problem != null) {
      throw const StartRefused('the episode cannot be played as it is');
    }
    return (entry: e, start: start);
  }
}
