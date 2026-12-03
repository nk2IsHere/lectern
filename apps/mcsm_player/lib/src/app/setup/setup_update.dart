// The update of the game folder for this version of the player: the
// overlays that its migrations bring forward, the lines of the `mcsm game
// update` that runs them and the row of Settings, Game that shows it.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_pages.dart'
    show setupList, setupPassed, setupWaiting, setupWarning;
import 'setup_progress.dart' show ToolLines;
import 'setup_texts.dart';

/// The overlays of the game folder [game] that this player does not read
/// until `mcsm game update` migrates them, a format below its own or a
/// migration that did not finish ([overlayFit]).
List<String> overlaysToUpdate(String game) {
  final out = <String>[];
  if (!Directory(game).existsSync()) return out;
  for (final e in Directory(game).listSync().whereType<Directory>()) {
    final name = e.path.replaceAll(r'\', '/').split('/').last;
    final meta = SliceOverlays.metadataOf(e.path);
    if (meta == null) continue;
    if (overlayFit(meta) case OverlayFit.older || OverlayFit.migrating) {
      out.add(name);
    }
  }
  return out..sort();
}

/// The episode that the overlay [name] belongs to, such as `ep101` for
/// `ep101_female`, or null for a season's overlay.
String? _episodeOf(String name) => RegExp(r'^(ep\d{3})').firstMatch(name)?[1];

/// The update as the tool's lines tell it, by episode. A season's overlay
/// is part of the final check.
final class UpdateProgress implements ToolLines {
  UpdateProgress(List<String> overlays)
    : _left = {...overlays},
      episodes = {for (final o in overlays) ?_episodeOf(o): 0.0};

  /// Each episode's part done, from 0 to 1.
  final Map<String, double> episodes;
  final Set<String> _left;

  @override
  String? current;

  @override
  bool finished = false;

  /// The words of a stop.
  String? stopped;

  @override
  String get first => episodes.keys.firstOrNull ?? 'ep101';

  static final _migration = RegExp(
    r'^progress: \d+/\d+ migration \d+/\d+ (\S+) ',
  );
  static final _work = RegExp(r'^progress: (?:\d+/\d+|cook) (\S+) (.+)$');
  static final _done = RegExp(r'^(\S+): format \d+ to \d+');

  /// The part of an overlay's migration that each of its lines starts.
  static double _part(String what) => switch (what) {
    'copying' || 'slicing' => 0.1,
    'cooking' => 0.3,
    'cooking programs' || 'cooking schedule' => 0.5,
    'putting in place' || 'packing' => 0.9,
    _ when what.startsWith('slicing ') => 0.4,
    _ => -1,
  };

  @override
  bool take(String line) {
    if (line.startsWith('game: up to date')) {
      finished = true;
      for (final e in episodes.keys) {
        episodes[e] = 1;
      }
      return true;
    }
    if (_migration.firstMatch(line) case final m?) {
      current = m[1];
      return true;
    }
    if (_done.firstMatch(line) case final m?) {
      _left.remove(m[1]);
      _settle(m[1]!);
      return true;
    }
    final w = _work.firstMatch(line);
    if (w == null || w[1] != current) return false;
    final part = _part(w[2]!);
    final e = _episodeOf(w[1]!);
    if (part < 0 || e == null) return false;
    final whole = _overlaysOf(e).length;
    final before = _overlaysOf(e).where((o) => !_left.contains(o)).length;
    episodes[e] = (before + part) / whole;
    return true;
  }

  Iterable<String> _overlaysOf(String episode) => [
    for (final o in {..._left, ..._doneOverlays})
      if (_episodeOf(o) == episode) o,
  ];

  final _doneOverlays = <String>{};

  void _settle(String overlay) {
    _doneOverlays.add(overlay);
    final e = _episodeOf(overlay);
    if (e == null) return;
    final all = _overlaysOf(e);
    episodes[e] = all.where(_doneOverlays.contains).length / all.length;
  }

  @override
  void stop(String message) => stopped = message;
}

/// The row of Settings, Game for the game folder: up to date, which
/// [onShow] opens, an update to start with [onUpdate], or the update in
/// work as the approved mockup shows it.
UiSettingButton gameFolderRow({
  required List<String> pending,
  required UpdateProgress? update,
  required bool running,
  required VoidCallback onUpdate,
  required VoidCallback onShow,
  required String description,
}) {
  const text =
      'Updates the converted game for this version of Lectern. You can play '
      'again when it is done. If it stops, it continues later from the '
      'episode it was on.';
  final u = update;
  if (u != null && (running || !u.finished)) {
    final episodes = u.episodes.keys.toList()..sort();
    final work = u.current == null ? null : _episodeOf(u.current!);
    final at = work == null ? 0 : episodes.indexOf(work) + 1;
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

/// The lines of the panel's list: each season's episodes in runs of the
/// same state, then the final check.
List<(String, String, Color)> _groups(UpdateProgress u, List<String> episodes) {
  String state(double p) => p >= 1
      ? 'Done'
      : p > 0
      ? '${(p * 100).floor()} %'
      : 'Waiting';
  final out = <(String, String, Color)>[];
  for (final season in const [1, 2]) {
    final of = [
      for (final e in episodes)
        if (e.startsWith('ep$season')) e,
    ];
    var i = 0;
    while (i < of.length) {
      final s = state(u.episodes[of[i]]!);
      var j = i;
      // Runs of done or waiting episodes are one line each.
      while ((s == 'Done' || s == 'Waiting') &&
          j + 1 < of.length &&
          state(u.episodes[of[j + 1]]!) == s) {
        j++;
      }
      final a = int.parse(of[i].substring(3)),
          b = int.parse(of[j].substring(3));
      final what = a == b
          ? '${seasonName(season)}, Episode $a'
          : '${seasonName(season)}, Episodes $a to $b';
      out.add((
        what,
        s,
        s == 'Done'
            ? setupPassed
            : s == 'Waiting'
            ? setupWaiting
            : setupWarning,
      ));
      i = j + 1;
    }
  }
  out.add((
    'Final check',
    u.finished ? 'Done' : 'Waiting',
    u.finished ? setupPassed : setupWaiting,
  ));
  return out;
}
