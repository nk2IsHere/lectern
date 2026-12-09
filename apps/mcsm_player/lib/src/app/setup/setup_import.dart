// The import of episodes that another computer converted: the overlays
// that `mcsm game import` takes from the chosen folders, the space that it
// needs, its lines and the row of Settings, Game that shows it.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'setup_declared.dart' show spareBytes;
import 'setup_estimate.dart' show episodeBytesOf, folderBytes;
import 'setup_pages.dart' show setupList;
import 'setup_progress.dart' show StopKind, ToolLines;
import 'setup_texts.dart';
import 'setup_update.dart' show partText, progressRows;

/// An overlay that an import takes in from its folder [src], of [season].
typedef ImportOverlay = ({String name, String src, int season});

/// The overlays that an import takes in, the seasons that come in whole
/// beside them, the overlays that this game folder has and keeps, and the
/// most bytes that the import writes.
typedef ImportPlan = ({
  List<ImportOverlay> overlays,
  List<ImportOverlay> seasons,
  List<String> kept,
  int bytes,
});

/// Finds the overlays of [folders] as `mcsm game import` finds them: a
/// folder with a `metadata.yml` is one overlay, any other folder is a game
/// folder whose overlays are its folders with a manifest. An overlay
/// that [game] has stays. A season that [game] lacks comes in whole from
/// beside its overlays. The bytes count each copied folder whole and each
/// rebuilt overlay at the most of its own size and an episode's size before
/// a balance ([episodeBytesOf]).
ImportPlan planImport(String game, List<String> folders) {
  final overlays = <ImportOverlay>[], seasons = <ImportOverlay>[];
  final kept = <String>[];
  final copied = <String, String>{};
  var bytes = 0;
  for (final f in folders.map(slashed)) {
    final List<(String, String, String)> work;
    if (File('$f/${SliceOverlays.metadataFile}').existsSync()) {
      work = [(baseNameOf(f), f, folderOf(f))];
    } else {
      final dirs = listSlashed(Directory(f)).whereType<Directory>().toList()
        ..sort((x, y) => x.path.compareTo(y.path));
      work = [
        for (final d in dirs)
          if (!baseNameOf(d.path).contains('.') &&
              SliceOverlays.playable(d.path))
            (baseNameOf(d.path), d.path, f),
      ];
    }
    for (final (name, src, home) in work) {
      if (Directory('$game/$name').existsSync()) {
        kept.add(name);
        continue;
      }
      final deps = SliceOverlays.dependenciesOf(SliceOverlays.metadataOf(src));
      final season = deps
          .map((d) => RegExp(r'^s([12])$').firstMatch(d)?[1])
          .nonNulls
          .map(int.parse)
          .firstOrNull;
      if (season == null) continue;
      // An overlay taken in before, such as an episode under its female
      // Jesse's, is in this folder by then.
      final missing = [
        for (final d in deps)
          if (!Directory('$game/$d').existsSync() &&
              !overlays.any((o) => o.name == d))
            d,
      ];
      final whole =
          missing.isNotEmpty &&
          missing.every((d) => Directory('$home/$d').existsSync());
      for (final d in missing) {
        if (copied.containsKey(d) || !whole) continue;
        copied[d] = home;
        seasons.add((name: d, src: '$home/$d', season: season));
        bytes += folderBytes('$home/$d');
      }
      overlays.add((name: name, src: src, season: season));
      final own = folderBytes(src);
      bytes += deps.every((d) => copied[d] == home)
          ? own
          : max(own, episodeBytesOf(season));
    }
  }
  return (overlays: overlays, seasons: seasons, kept: kept, bytes: bytes);
}

/// Runs [planImport] on a worker isolate. A closure of a method would
/// take its object along, which may hold what an isolate cannot receive.
Future<ImportPlan> planImportApart(String game, List<String> folders) =>
    Isolate.run(() => planImport(game, folders));

/// The space on the disk of the game folder that [plan] needs with
/// [spareBytes] beside it.
int importNeed(ImportPlan plan) => plan.bytes + spareBytes;

/// The key of the panel's row of the overlay [name] of [season]: its
/// episode, such as `ep101` for `ep101_female`, or the season's extra scene
/// as `x1`.
String importRowOf(String name, int season) =>
    RegExp(r'^(ep\d{3})').firstMatch(name)?[1] ?? 'x$season';

/// The import as the lines of `mcsm game import` tell it, by the rows of
/// the panel. An overlay is in work from its `import` line to the line
/// that takes it in, keeps it or leaves it out. A season that comes in
/// whole is in work from its `copying` line to its `copied whole` line.
final class ImportProgress implements ToolLines {
  ImportProgress(this.plan, {required this.from})
    : _rowOf = {
        for (final o in plan.overlays) o.name: importRowOf(o.name, o.season),
        for (final s in plan.seasons) s.name: s.name,
      } {
    for (final o in _rowOf.keys) {
      _parts[o] = 0;
    }
  }

  final ImportPlan plan;

  /// The folders that the player chose, as the description gives them.
  final String from;

  final Map<String, String> _rowOf;
  final _parts = <String, double>{};

  /// The overlays taken in, those that this folder kept, and those left
  /// out with the tool's line that left them out.
  final taken = <String>[];
  final kept = <String>[];
  final left = <String, String>{};

  /// The overlays taken in that the player does not play as they are,
  /// found by the final check. Null before the check.
  List<String>? unplayable;

  @override
  String? current;

  @override
  bool finished = false;

  /// The words of a stop.
  String? stopped;

  @override
  String get first =>
      plan.overlays.firstOrNull?.name ??
      gameDeclarations().playableNamed(gameDeclarations().seasons.first.base);

  static final _started = RegExp(r'^progress: import \d+/\d+ (\S+)$');
  static final _step = RegExp(
    r'^progress: (\S+) (copying|rebuilding|compiling Metal libraries)$',
  );
  static final _end = RegExp(
    r'^(\S+): (taken in$|copied whole|rebased over |this game folder has it|'
    r'.*left out$)',
  );

  @override
  bool take(String line) {
    if (line.startsWith('import: ') && line.contains(' taken, ')) {
      finished = true;
      return true;
    }
    if (_started.firstMatch(line) case final m?) {
      return _set(m[1]!, 0.05);
    }
    if (_step.firstMatch(line) case final m?) {
      return _set(m[1]!, switch (m[2]) {
        'compiling Metal libraries' => 0.75,
        _ => 0.1,
      });
    }
    final m = _end.firstMatch(line);
    if (m == null || !_parts.containsKey(m[1])) return false;
    final o = m[1]!, what = m[2]!;
    if (what == 'taken in') {
      taken.add(o);
      return _set(o, 1);
    }
    if (what.startsWith('copied whole')) {
      return _set(o, plan.seasons.any((s) => s.name == o) ? 1 : 0.7);
    }
    if (what.startsWith('rebased')) return _set(o, 0.7);
    if (what.startsWith('this game folder')) {
      kept.add(o);
      return _set(o, 1);
    }
    left[o] ??= line;
    return _set(o, 1);
  }

  /// Raises the part done of [overlay] to [part]. Returns false for an
  /// overlay outside the plan.
  bool _set(String overlay, double part) {
    if (!_parts.containsKey(overlay)) return false;
    current = overlay;
    _parts[overlay] = max(_parts[overlay]!, part);
    return true;
  }

  /// The state of each row of the panel.
  Map<String, String> get states {
    final rows = <String, List<String>>{};
    for (final MapEntry(:key, :value) in _rowOf.entries) {
      (rows[value] ??= []).add(key);
    }
    return {
      for (final MapEntry(key: row, value: os) in rows.entries)
        row: os.every(left.containsKey)
            ? 'Left out'
            : stopped != null && os.any((o) => _parts[o]! > 0 && _parts[o]! < 1)
            ? 'Stopped'
            : partText(os.fold(0.0, (a, o) => a + _parts[o]!) / os.length),
    };
  }

  /// The episodes begun, the one in work last.
  int get begun => states.entries
      .where((e) => e.key.startsWith('ep') && e.value != 'Waiting')
      .length;

  /// The episodes of the import.
  int get episodes => states.keys.where((k) => k.startsWith('ep')).length;

  /// The final check's state.
  String get check => switch (unplayable) {
    null => stopped != null ? 'Stopped' : 'Waiting',
    final u when u.isEmpty => 'Done',
    _ => 'Failed',
  };

  @override
  void stop(String message) => stopped = message;
}

/// The words of the overlay [name], such as `Season Two, Episode 3`.
String importWords(String name) {
  if (RegExp(r'^s([12])$').firstMatch(name) case final m?) {
    return seasonName(int.parse(m[1]!));
  }
  if (RegExp(r'^ep([12])(\d\d)').firstMatch(name) case final m?) {
    return '${seasonName(int.parse(m[1]!))}, Episode ${int.parse(m[2]!)}';
  }
  return 'an extra scene';
}

/// The plain words of a stop of the import of [kind] at the overlay [at],
/// null before the first one. [disk] is the game folder. [reason] is why
/// the tool did not start, [error] the tool's last error line.
String importStopText(
  StopKind kind, {
  String? at,
  required String disk,
  String reason = '',
  String? error,
}) {
  final where = at == null
      ? 'The import stopped'
      : 'The import stopped at ${importWords(at)}';
  const kept = 'The episodes taken in so far are kept.';
  return switch (kind) {
    StopKind.toolMissing =>
      'The import could not start. A part of Lectern did not start '
          '($reason). Install Lectern again.',
    StopKind.diskFull =>
      '$where. The disk of $disk is full. Free some space, then choose '
          'Import Episodes again. $kept',
    StopKind.memory =>
      '$where. The computer ran out of memory. Close other programs, then '
          'choose Import Episodes again. $kept',
    _ when error != null =>
      '$where with the error "${_cut(error)}". $kept Show Log has the '
          'details.',
    _ =>
      '$where. The import tool ended with an error. $kept Show Log has '
          'the details.',
  };
}

String _cut(String s) => s.length <= 160 ? s : '${s.substring(0, 159)}…';

/// The words of the space that an import of [need] bytes lacks on the disk
/// of [game] with [free] bytes free.
String importSpaceText(String game, int free, int need) =>
    'The disk of $game has ${gb(free)} free, and the import needs '
    '${gb(need)}. Free some space, then choose Import Episodes again.';

/// The reason of the tool's [line] that left an overlay out, in words.
String _leftReason(String line) {
  if (line.contains('newer version')) {
    return 'It was converted by a newer version of Lectern. Update Lectern, '
        'then import it again.';
  }
  if (line.contains('neither in this game folder nor beside it')) {
    return 'Its season is neither on this computer nor in the chosen '
        'folder. Choose the whole game folder of the other computer.';
  }
  if (RegExp(r'the import stopped \((.*)\); left out$').firstMatch(line)
      case final m?) {
    return 'It stopped with the error "${_cut(m[1]!)}". Show Log has the '
        'details.';
  }
  return 'It needs files of its season that this computer does not have. '
      'Choose the whole game folder of the other computer.';
}

/// The words of an import [p] that ended.
String importDoneText(ImportProgress p) {
  int count(Iterable<String> overlays) => {
    for (final o in overlays) RegExp(r'^(ep\d{3})').firstMatch(o)?[1] ?? o,
  }.length;
  String episodes(int n) => n == 1 ? 'one episode' : '$n episodes';
  final n = count(p.taken);
  final keptNames = {
    for (final o in [...p.plan.kept, ...p.kept])
      if (o.startsWith('ep')) importWords(o),
  };
  final kept = keptNames.length;
  final out = <String>[
    if (n > 0)
      'Lectern took in ${episodes(n)} of ${p.from}. The episode select '
          'lists them now.'
    else if (p.left.isEmpty)
      'This computer has every episode of ${p.from}.',
    if (n > 0 && kept == 1)
      '${keptNames.first} was on this computer already and stayed as it '
          'was.',
    if (n > 0 && kept > 1)
      '$kept episodes were on this computer already and stayed as they '
          'were.',
  ];
  if (p.left.isNotEmpty) {
    final names = p.left.keys.toList();
    final reasons = {for (final l in p.left.values) _leftReason(l)};
    out.add(
      'Lectern left out ${names.map(importWords).toSet().join(', ')}. '
      '${reasons.length == 1 ? reasons.first : 'Show Log has the reasons.'}',
    );
  }
  if (p.unplayable case final u? when u.isNotEmpty) {
    out.add(
      'Lectern does not play ${u.map(importWords).toSet().join(', ')} as '
      'it is. Update Game Folder makes it right.',
    );
  }
  return out.join(' ');
}

/// The approved description of the row.
const importText =
    'Takes in episodes that another computer converted, from its game '
    'folder or from folders of single episodes, and makes them fit the '
    'converted game on this computer. Episodes that this computer has stay '
    'as they are.';

/// The row of Settings, Game that imports episodes: a choice of folders
/// with [onChoose], the import [p] in work while [running], or its end.
/// [busy] holds the words of another run of the tool, which the import
/// waits for. [onShowLog] opens the log of a stop.
UiSettingButton importRow({
  required ImportProgress? p,
  required bool running,
  required VoidCallback onChoose,
  VoidCallback? onShowLog,
  String? busy,
}) {
  if (p == null) {
    return UiSettingButton(
      'import',
      'Import Episodes',
      action: 'Choose',
      onPressed: onChoose,
      disabled: busy,
      description: importText,
    );
  }
  final list = setupList(progressRows(p.states, finalCheck: p.check));
  if (running) {
    final at = p.begun;
    return UiSettingButton(
      'import',
      'Import Episodes',
      action: at > 0 ? 'Importing $at of ${p.episodes}' : 'Importing',
      plain: true,
      onPressed: () {},
      description:
          'Lectern is taking in the episodes of ${p.from}. You can play the '
          'other episodes meanwhile.',
      example: list,
    );
  }
  final stopped = p.stopped;
  return UiSettingButton(
    'import',
    'Import Episodes',
    action: 'Choose',
    onPressed: onChoose,
    disabled: busy,
    actions: [
      if (stopped != null || p.left.isNotEmpty)
        if (onShowLog != null) UiRowAction('Show Log', onShowLog),
    ],
    description:
        stopped ??
        (p.finished
            ? importDoneText(p)
            : 'The import stopped. The episodes taken in so far are kept. '
                  'Choose Import Episodes to take in the rest.'),
    example: stopped != null && p.begun == 0 && !p.finished ? null : list,
  );
}
