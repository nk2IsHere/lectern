// The conversion's state from the lines of the `mcsm game update` that the
// setup runs, and the plain words of each way it stops.
import 'dart:math';

import 'setup_data.dart';
import 'setup_texts.dart';

/// The episodes of [seasons] in the order that the tool makes them.
List<String> plannedEpisodes(List<int> seasons) => [
  for (final s in seasons)
    for (var n = 1; n <= (s == 1 ? 8 : 5); n++)
      'ep$s${n.toString().padLeft(2, '0')}',
];

/// The part of an overlay that each step starts at, from 0 to 1. Slicing
/// an S2 episode builds its shaders and takes most of its time, 12 to 58
/// minutes on the Mac beside 9 to 14 minutes of its cook
/// [pipeline, "The game folder"].
const stepStart = {
  ConvertStep.read: 0.0,
  ConvertStep.story: 0.5,
  ConvertStep.graphics: 0.55,
  ConvertStep.saved: 0.95,
};

double stepEnd(ConvertStep s) =>
    s == ConvertStep.saved ? 1 : stepStart[ConvertStep.values[s.index + 1]]!;

/// A run of the tool as its lines tell it.
abstract interface class ToolLines {
  /// The overlay that the last line of a step was of, such as `ep101` or
  /// `ep101_female`.
  String? get current;

  /// The tool said that the game folder is up to date.
  bool get finished;

  /// The episode that a stop before any line is put on.
  String get first;

  /// Takes one line of the tool. Returns true when the line changed the
  /// state.
  bool take(String line);

  /// Marks the overlays in work as stopped with [message].
  void stop(String message);
}

/// The conversion as the lines of `mcsm game update` tell it. Each
/// episode's row stands for its overlay and, with [female], its female
/// Jesse's overlay. A run of several overlays at once
/// (`tools/mcsm/lib/src/game/game_jobs.dart`) forwards each child's lines
/// with the parent's count. Every overlay with a step line since its
/// start is in work until its `made at` line.
final class ToolProgress implements ToolLines {
  ToolProgress(
    List<String> episodes, {
    required this.female,
    DateTime Function()? now,
  }) : episodes = {
         for (final e in episodes)
           e: SetupEpisode(e, female: female ? const SetupPart() : null),
       },
       _now = now ?? DateTime.now;

  final bool female;
  final Map<String, SetupEpisode> episodes;
  final DateTime Function() _now;

  /// The overlays in work, in the order that they started.
  final working = <String>{};

  /// The menu's sounds, converted before the episodes.
  ConvertState sounds = ConvertState.waiting;
  int soundsDone = 0;

  @override
  String? current;

  @override
  bool finished = false;

  @override
  String get first => episodes.keys.first;

  static final _progress = RegExp(r'^progress: (?:\d+/\d+|cook) (\S+) (.+)$');
  static final _made = RegExp(r'^(\S+): made at ');
  static final _failed = RegExp(r'^(\S+): the slice or its cook failed');
  static final _sounds = RegExp(r'^progress: setup sounds (\d+)');
  static final _count = RegExp(r'^graphics (\d+)/(\d+)$');
  static final _season = RegExp(r'^s[12]$');

  /// Starts a new run of the tool. The parts that were in work or stopped
  /// wait again.
  void begin() {
    working.clear();
    current = null;
    for (final MapEntry(:key, :value) in episodes.entries) {
      SetupPart reset(SetupPart p) => p.isDone ? p : const SetupPart();
      episodes[key] = SetupEpisode(
        key,
        male: reset(value.male),
        female: value.female == null ? null : reset(value.female!),
      );
    }
  }

  @override
  bool take(String line) {
    if (_sounds.firstMatch(line) case final m?) {
      sounds = ConvertState.converting;
      soundsDone = int.parse(m[1]!);
      return true;
    }
    if (line.startsWith('game: up to date')) {
      finished = true;
      working.clear();
      for (final k in episodes.keys) {
        episodes[k] = SetupEpisode.made(k, female: female);
      }
      return true;
    }
    if (_made.firstMatch(line) case final m?) {
      return _set(m[1]!, (_) => SetupPart.made);
    }
    if (_failed.firstMatch(line) case final m?) {
      final o = m[1]!;
      return _set(
        o,
        (p) => SetupPart(
          state: ConvertState.stopped,
          step: p.step,
          progress: p.progress,
        ),
        message:
            'Episode ${_numberOf(o)} stopped. Lectern could not convert '
            'it. Choose Continue to convert it again.',
      );
    }
    final m = _progress.firstMatch(line);
    if (m == null) return false;
    final what = m[2]!;
    final step = switch (what) {
      'slicing' => ConvertStep.read,
      'cooking' => ConvertStep.story,
      'cooking programs' || 'cooking schedule' => ConvertStep.graphics,
      'putting in place' ||
      'packing' ||
      'taking the staged slice' => ConvertStep.saved,
      _ when _count.hasMatch(what) => ConvertStep.graphics,
      _ => null,
    };
    if (step == null) return false;
    // A season is put in place and packed with the first episode that
    // makes it.
    final overlays = _season.hasMatch(m[1]!)
        ? [
            for (final o in working)
              if (o.startsWith('ep${m[1]!.substring(1)}')) o,
          ]
        : [m[1]!];
    var changed = false;
    for (final overlay in overlays) {
      final part = _partOf(overlay);
      if (part == null || part.isDone) continue;
      // The schedule is cooked after the graphics of every scene.
      var done = 0, total = 0;
      var within = what == 'cooking schedule'
          ? stepEnd(step)
          : stepStart[step]!;
      if (_count.firstMatch(what) case final c?) {
        done = int.parse(c[1]!);
        total = int.parse(c[2]!);
        if (total > 0) within += (stepEnd(step) - within) * done / total;
      }
      if (sounds != ConvertState.done) sounds = ConvertState.done;
      current = overlay;
      working.add(overlay);
      _set(
        overlay,
        (p) => SetupPart(
          state: ConvertState.converting,
          step: step,
          progress: within,
          done: done,
          total: total,
          since: p.state == ConvertState.converting && p.step == step
              ? p.since
              : _now(),
        ),
      );
      changed = true;
    }
    return changed;
  }

  /// The part of [overlay], null for an overlay that is not an episode's.
  SetupPart? _partOf(String overlay) {
    final e = episodes[_episodeOf(overlay)];
    return overlay.endsWith('_female') ? e?.female : e?.male;
  }

  /// Gives [overlay]'s part the result of [to]. A part that is not in work
  /// leaves [working].
  bool _set(
    String overlay,
    SetupPart Function(SetupPart) to, {
    String? message,
  }) {
    final e = episodes[_episodeOf(overlay)];
    final was = _partOf(overlay);
    if (e == null || was == null) return false;
    final now = to(was);
    if (now.state != ConvertState.converting) working.remove(overlay);
    episodes[e.overlay] = SetupEpisode(
      e.overlay,
      male: overlay.endsWith('_female') ? e.male : now,
      female: overlay.endsWith('_female') ? now : e.female,
      message: message ?? e.message,
    );
    return true;
  }

  static String _episodeOf(String overlay) => overlay.endsWith('_female')
      ? overlay.substring(0, overlay.length - '_female'.length)
      : overlay;

  static int _numberOf(String overlay) =>
      int.tryParse(overlay.length >= 5 ? overlay.substring(3, 5) : '') ?? 0;

  @override
  void stop(String message) {
    final stopped = {
      ...working,
      for (final e in episodes.values)
        for (final (o, p) in [
          (e.overlay, e.male),
          if (e.female case final f?) ('${e.overlay}_female', f),
        ])
          if (p.state == ConvertState.stopped) o,
    };
    if (stopped.isEmpty && current != null) stopped.add(current!);
    for (final o in stopped) {
      _set(
        o,
        (p) => SetupPart(
          state: ConvertState.stopped,
          step: p.step,
          progress: p.progress,
        ),
        message: message,
      );
    }
  }
}

/// Estimates the time left of [c] at [now]. [pace] is this computer's
/// minutes for a minute of a typical computer, null before an overlay is
/// made. While a single overlay is in a step without a count, the estimate
/// counts that step's typical time down and then holds.
Duration? estimateLeft(SetupConversion c, double? pace, DateTime now) {
  final f = pace ?? 1;
  final left = c.minutes() - c.minutes(done: true);
  if (left <= 0) return null;
  final work = [
    for (final e in c.episodes)
      for (final (p, share) in [(e.male, 1.0), (e.female, 0.5)])
        if (p != null && p.state == ConvertState.converting)
          (p, SetupConversion.episodeMinutes[e.season]! * share),
  ];
  var minutes = f * left;
  if (work case [(final p, final whole)] when p.total == 0 && p.since != null) {
    final step = whole * (stepEnd(p.step) - stepStart[p.step]!);
    final spent = now.difference(p.since!).inSeconds / 60;
    minutes = f * (left - step) + max(f * step - spent, 0);
  }
  return Duration(seconds: (minutes * 60).round());
}

/// The ways a conversion stops that the setup knows.
enum StopKind { diskFull, memory, toolMissing, installMoved, other }

/// Finds why the tool ended with [code] from its [lines], the last ones
/// last.
StopKind stopKindOf(int code, List<String> lines) {
  final text = lines.join('\n');
  if (RegExp(r'No space left on device|errno = 28|ENOSPC').hasMatch(text)) {
    return StopKind.diskFull;
  }
  if (RegExp(
        r'Out of memory|Exhausted heap space|out of memory',
      ).hasMatch(text) ||
      code == -9 ||
      code == 137) {
    return StopKind.memory;
  }
  if (RegExp(r'gives .+, which holds no s[12] install').hasMatch(text)) {
    return StopKind.installMoved;
  }
  if (RegExp(
    r'ProcessException|did not start|impellerc.*not found',
  ).hasMatch(text)) {
    return StopKind.toolMissing;
  }
  return StopKind.other;
}

/// The error of a Dart program in [line], such as `Bad state: ...`, or null
/// for another line such as a frame of a stack trace.
String? errorOf(String line) {
  final l = line.trim();
  if (l.isEmpty || l.startsWith('#') || l.startsWith('<')) return null;
  return _error.hasMatch(l) ? l : null;
}

final _error = RegExp(
  r'^(?:Bad state|Invalid argument|Exception|[A-Z][A-Za-z]*(?:Exception|Error))'
  r'\b.*\S',
);

/// The plain words of a stop of [kind] in [episode] (such as `ep103`),
/// with what the player does next. [freeNeeded] is the space to free on
/// [disk] for a full disk. [error] is the tool's last error line for a stop
/// of another kind.
String stopMessage(
  StopKind kind,
  String episode, {
  int freeNeeded = 0,
  String disk = '',
  String reason = '',
  String? error,
}) {
  final season = int.parse(episode.substring(2, 3));
  final number = int.parse(episode.substring(3, 5));
  return switch (kind) {
    StopKind.diskFull =>
      'Episode $number stopped. The disk is full. Free ${gb(freeNeeded)} on '
          '$disk, then choose Continue. The episodes converted so far are '
          'kept.',
    StopKind.memory =>
      'Episode $number stopped. The computer ran out of memory. Close other '
          'programs or set Parallel Tasks to 2, then choose Continue.',
    StopKind.toolMissing =>
      '${seasonName(season)}, Episode $number could not be converted. A part '
          'of Lectern did not start ($reason). Install Lectern again.',
    StopKind.installMoved =>
      '${seasonName(season)} is no longer where it was installed. Choose its '
          'folder again on the Games tab.',
    StopKind.other when error != null =>
      'Episode $number stopped with the error "${_cut(error)}". Show Log has '
          'the details.',
    StopKind.other =>
      'Episode $number stopped. The conversion tool ended with an error. Show '
          'Log has the details.',
  };
}

String _cut(String s) => s.length <= 160 ? s : '${s.substring(0, 159)}…';

/// The words of a stop before an episode for want of space.
String spaceMessage(String folder, int free, int need) =>
    'The disk of $folder has ${gb(free)} free, and the next episode needs '
    '${gb(need)}. Free some space, then choose Continue.';
