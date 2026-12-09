// The update of the game folder for this version of the player: the
// overlays that its migrations bring forward, the lines of the `mcsm game
// update` that runs them and the row of Settings, Game that shows it.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_data.dart' show SetupConversion;
import 'setup_declared.dart';
import 'setup_pages.dart'
    show setupFailed, setupList, setupPassed, setupWaiting, setupWarning;
import 'setup_progress.dart' show ToolLines;
import 'setup_texts.dart';

/// The overlays of the game folder [game] that `mcsm game update` brings
/// to this player. Those are an overlay of a format below its own, which it
/// may read as it is, or with a migration that did not finish
/// ([overlayFit]), one made over other files
/// of its season, as an episode copied from another computer
/// ([madeOverBeneath]), and on a Mac with Apple's Metal compiler one without
/// Metal libraries ([metalOf]).
List<String> overlaysToUpdate(String game) {
  final out = <String>[];
  if (!Directory(game).existsSync()) return out;
  for (final e in Directory(game).listSync().whereType<Directory>()) {
    final name = e.path.replaceAll(r'\', '/').split('/').last;
    final meta = SliceOverlays.metadataOf(e.path);
    if (meta == null || name.contains('.')) continue;
    if (overlayFormat(meta) < gameFormat ||
        overlayFit(meta) == OverlayFit.migrating) {
      out.add(name);
    } else if (!madeOverBeneath(game, name, meta) ||
        (metalOf(meta) == false && metalCompilerFound())) {
      out.add(name);
    }
  }
  return out..sort();
}

bool? _metalCompiler;

/// Whether this computer has Apple's Metal compiler, which `mcsm game
/// update` compiles an overlay's Metal libraries with. Asked of `xcrun`
/// once.
bool metalCompilerFound() => _metalCompiler ??= () {
  if (!Platform.isMacOS) return false;
  try {
    return Process.runSync('xcrun', [
          '-sdk',
          'macosx',
          '-f',
          'metal',
        ]).exitCode ==
        0;
  } on ProcessException {
    return false;
  }
}();

/// The episode that the overlay [name] belongs to, such as `ep101` for
/// `ep101_female` and for its base `ep101`, or null for a season's overlay
/// or a scene's slice.
String? _episodeOf(String name) => switch (setupOverlayOf(name)?.episode ??
    (gameDeclarations().layersOfBase(name).isEmpty ? null : name)) {
  final e? when gameDeclarations().slice(e)?.isEpisode ?? false => e,
  _ => null,
};

/// The update as the lines of `mcsm game update --migrations-only` tell
/// it, by episode. A season's overlay is part of the final check. An
/// overlay is in work from its `migration` line to its `format` line. A run
/// of several overlays at once (`tools/mcsm/lib/src/game/game_jobs.dart`)
/// forwards each child's lines with the parent's count.
final class UpdateProgress implements ToolLines {
  UpdateProgress(List<String> overlays)
    : _left = {...overlays},
      episodes = {for (final o in overlays) ?_episodeOf(o): 0.0};

  /// Each episode's part done, from 0 to 1.
  final Map<String, double> episodes;
  final Set<String> _left;

  /// The part done of each overlay in work, in the order that they started.
  final working = <String, double>{};

  @override
  String? current;

  @override
  bool finished = false;

  /// The words of a stop.
  String? stopped;

  @override
  String get first =>
      episodes.keys.firstOrNull ?? plannedEpisodes(declaredSeasons()).first;

  static final _migration = RegExp(
    r'^progress: \d+/\d+ migration \d+/\d+ (\S+) ',
  );
  static final _work = RegExp(r'^progress: (?:\d+/\d+|cook) (\S+) (.+)$');

  /// The line that ends an overlay's migration, with its plan in
  /// parentheses or a season's without one, its rebuild over this folder's
  /// season, its making again from the install or its Metal libraries. The
  /// plan's line before the work has the plan after a comma.
  static final _done = RegExp(
    r'^(\S+): (?:format \d+ to \d+(?: \(.*\))?$|rebased over |made at |'
    r'Metal libraries added)',
  );

  /// The steps that start the work of an overlay outside a migration, its
  /// rebuild over this folder's season and its Metal libraries.
  static const _starts = {'rebuilding', 'compiling Metal libraries'};
  static final _failed = RegExp(r'^(\S+): the migration to format \d+ failed');
  static final _count = RegExp(r'^graphics (\d+)/(\d+)$');

  /// The part of an overlay's migration that each of its lines starts. A
  /// refresh copies, slices its parts and puts them in place, a remake
  /// slices and cooks the whole episode.
  static double _part(String what) {
    if (_count.firstMatch(what) case final c?) {
      final total = int.parse(c[2]!);
      return total == 0 ? 0.5 : 0.5 + 0.4 * int.parse(c[1]!) / total;
    }
    return _step(what);
  }

  static double _step(String what) => switch (what) {
    'slicing' => 0.1,
    'cooking' => 0.3,
    'cooking programs' || 'cooking schedule' => 0.5,
    'putting in place' || 'packing' => 0.9,
    'taking the staged slice' => 0.8,
    _ when what.startsWith('copying ') => 0.1,
    _ when what.startsWith('slicing ') => 0.4,
    _ when what.startsWith('rewriting ') => 0.6,
    _ => -1,
  };

  @override
  bool take(String line) {
    if (line.startsWith('game: up to date')) {
      finished = true;
      working.clear();
      for (final e in episodes.keys) {
        episodes[e] = 1;
      }
      return true;
    }
    if (_migration.firstMatch(line) case final m?) {
      current = m[1];
      working[m[1]!] = 0.05;
      _settle(m[1]!);
      return true;
    }
    if (_done.firstMatch(line) case final m?) {
      final o = m[1]!;
      _left.remove(o);
      _doneOverlays.add(o);
      working.remove(o);
      _settle(o);
      return true;
    }
    if (_failed.firstMatch(line) case final m?) {
      return working.remove(m[1]) != null;
    }
    final w = _work.firstMatch(line);
    if (w != null && _starts.contains(w[2]) && _left.contains(w[1])) {
      current = w[1];
      working[w[1]!] = w[2] == 'rebuilding' ? 0.3 : 0.5;
      _settle(w[1]!);
      return true;
    }
    if (w == null || !working.containsKey(w[1])) return false;
    final part = _part(w[2]!);
    if (part < 0) return false;
    working[w[1]!] = part;
    _settle(w[1]!);
    return true;
  }

  Iterable<String> _overlaysOf(String episode) => [
    for (final o in {..._left, ..._doneOverlays})
      if (_episodeOf(o) == episode) o,
  ];

  final _doneOverlays = <String>{};

  /// Sets the part done of [overlay]'s episode from its overlays done and
  /// in work.
  void _settle(String overlay) {
    final e = _episodeOf(overlay);
    if (e == null) return;
    final all = _overlaysOf(e).toList();
    if (all.isEmpty) return;
    var done = 0.0;
    for (final o in all) {
      done += _doneOverlays.contains(o) ? 1 : working[o] ?? 0;
    }
    episodes[e] = done / all.length;
  }

  /// The episodes begun, the one in work of a single run last.
  int get begun => [
    for (final MapEntry(:key, :value) in episodes.entries)
      if (value > 0 || working.keys.any((o) => _episodeOf(o) == key)) key,
  ].length;

  @override
  void stop(String message) => stopped = message;
}

/// The row of Settings, Game for the game folder: up to date, which
/// [onShow] opens, an update to start with [onUpdate], the update in work
/// as the approved mockup shows it, or the [conversion] that runs or did
/// not finish, which [onConversion] opens.
UiSettingButton gameFolderRow({
  required List<String> pending,
  required UpdateProgress? update,
  required bool running,
  required VoidCallback onUpdate,
  required VoidCallback onShow,
  required String description,
  SetupConversion? conversion,
  VoidCallback? onConversion,
}) {
  const text =
      'Updates the converted game for this version of Lectern. You can play '
      'again when it is done. If it stops, it continues later from the '
      'episode it was on.';
  final u = update;
  if (u != null && (running || !u.finished)) {
    final episodes = u.episodes.keys.toList()..sort();
    final at = u.begun;
    return UiSettingButton(
      'folder',
      'Game Folder',
      action: !running
          ? 'Stopped'
          : at > 0
          ? 'Updating $at of ${episodes.length}'
          : 'Updating',
      plain: true,
      onPressed: running ? () {} : onUpdate,
      description: u.stopped ?? text,
      example: setupList(_groups(u, episodes)),
    );
  }
  final c = conversion;
  if (c != null && onConversion != null && c.started && !c.finished) {
    final done = percentText(c.progress);
    final halt = c.paused ? 'paused' : 'stopped';
    return c.running
        ? UiSettingButton(
            'folder',
            'Game Folder',
            action: 'Converting $done',
            plain: true,
            onPressed: onConversion,
            description:
                'Lectern is converting the game, $done done. Opens the '
                "Game Setup's Conversion tab, which shows its progress and "
                'pauses it.',
          )
        : UiSettingButton(
            'folder',
            'Game Folder',
            action: 'Continue',
            onPressed: onConversion,
            description:
                'The conversion of the game is $halt at $done. Opens the '
                "Game Setup's Conversion tab, which continues it.",
          );
  }
  if (pending.isEmpty) {
    return UiSettingButton(
      'folder',
      'Game Folder',
      action: 'Up to date',
      plain: true,
      onPressed: onShow,
      description: description,
    );
  }
  return UiSettingButton(
    'folder',
    'Update Game Folder',
    action: 'Update',
    onPressed: onUpdate,
    description: text,
  );
}

/// The state of a part done [p] from 0 to 1 in a panel's list.
String partText(double p) => p >= 1
    ? 'Done'
    : p > 0
    ? '${(p * 100).floor()} %'
    : 'Waiting';

/// The lines of the panel's list of [u].
List<(String, String, Color)> _groups(
  UpdateProgress u,
  List<String> episodes,
) => progressRows({
  for (final e in episodes) e: partText(u.episodes[e]!),
}, finalCheck: u.finished ? 'Done' : 'Waiting');

/// The lines of a panel's list over [states], the state of each row by
/// its key: an episode such as `ep101`, the files that a season's episodes
/// share as `s1` and its extra scene as `x1`. Each season has its shared
/// files, its episodes in runs of the same state and its extra scene, then
/// the [finalCheck] follows. A state is Done, Waiting, Left out, Stopped,
/// Failed or a part done.
List<(String, String, Color)> progressRows(
  Map<String, String> states, {
  required String finalCheck,
}) {
  Color color(String s) => switch (s) {
    'Done' => setupPassed,
    'Waiting' => setupWaiting,
    'Left out' || 'Stopped' || 'Failed' => setupFailed,
    _ => setupWarning,
  };
  final out = <(String, String, Color)>[];
  for (final season in declaredSeasons()) {
    final name = seasonName(season);
    if (states[seasonIdOf(season)] case final s?) {
      out.add(('$name, shared files', s, color(s)));
    }
    final of = [
      for (final e in states.keys.toList()..sort())
        if (episodePlace(e) case (
          season: final s,
          :final number,
        ) when s == season && number > 0)
          e,
    ];
    var i = 0;
    while (i < of.length) {
      final s = states[of[i]]!;
      var j = i;
      // Runs of done or waiting episodes are one line each.
      while ((s == 'Done' || s == 'Waiting') &&
          j + 1 < of.length &&
          states[of[j + 1]] == s) {
        j++;
      }
      final a = int.parse(of[i].substring(3)),
          b = int.parse(of[j].substring(3));
      final what = a == b ? '$name, Episode $a' : '$name, Episodes $a to $b';
      out.add((what, s, color(s)));
      i = j + 1;
    }
    if (states['x$season'] case final s?) {
      out.add(('$name, extra scene', s, color(s)));
    }
  }
  out.add(('Final check', finalCheck, color(finalCheck)));
  return out;
}
