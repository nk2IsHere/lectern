// The conversion's state from the lines of the `mcsm game update` that the
// setup runs, and the plain words of each way it stops.
import 'setup_data.dart';
import 'setup_texts.dart';

/// The episodes of [seasons] in the order that the tool makes them.
List<String> plannedEpisodes(List<int> seasons) => [
  for (final s in seasons)
    for (var n = 1; n <= (s == 1 ? 8 : 5); n++)
      'ep$s${n.toString().padLeft(2, '0')}',
];

/// The part of an episode that each step starts at and the part that it
/// takes, from 0 to 1 of the episode's overlay.
const _stepStart = {
  ConvertStep.read: 0.0,
  ConvertStep.story: 0.2,
  ConvertStep.graphics: 0.3,
  ConvertStep.saved: 0.85,
  ConvertStep.checked: 0.95,
};

double _stepEnd(ConvertStep s) =>
    s == ConvertStep.checked ? 1 : _stepStart[ConvertStep.values[s.index + 1]]!;

/// A run of the tool as its lines tell it.
abstract interface class ToolLines {
  /// The overlay in work, such as `ep101` or `ep101_female`.
  String? get current;

  /// The tool said that the game folder is up to date.
  bool get finished;

  /// The episode that a stop before any line is put on.
  String get first;

  /// Takes one line of the tool. Returns true when the line changed the
  /// state.
  bool take(String line);

  /// Marks the overlay in work as stopped with [message].
  void stop(String message);
}

/// The conversion as the tool's lines tell it. Each episode's row stands
/// for its overlay and, with [female], its female Jesse's overlay after it.
final class ToolProgress implements ToolLines {
  ToolProgress(List<String> episodes, {required this.female})
    : episodes = {for (final e in episodes) e: SetupEpisode(e)};

  final bool female;
  final Map<String, SetupEpisode> episodes;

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
  static final _sounds = RegExp(r'^progress: setup sounds (\d+)');
  static final _count = RegExp(r'^graphics (\d+)/(\d+)$');

  @override
  bool take(String line) {
    if (_sounds.firstMatch(line) case final m?) {
      sounds = ConvertState.converting;
      soundsDone = int.parse(m[1]!);
      return true;
    }
    if (line.startsWith('game: up to date')) {
      finished = true;
      for (final k in episodes.keys) {
        episodes[k] = _with(
          episodes[k]!,
          ConvertState.done,
          ConvertStep.checked,
          1,
        );
      }
      return true;
    }
    if (_made.firstMatch(line) case final m?) {
      return _done(m[1]!);
    }
    final m = _progress.firstMatch(line);
    if (m == null) return false;
    final overlay = m[1]!, what = m[2]!;
    final step = switch (what) {
      'slicing' => ConvertStep.read,
      'cooking' => ConvertStep.story,
      'cooking programs' || 'cooking schedule' => ConvertStep.graphics,
      'putting in place' || 'packing' => ConvertStep.saved,
      'checking' => ConvertStep.checked,
      _ when _count.hasMatch(what) => ConvertStep.graphics,
      _ => null,
    };
    if (step == null || !episodes.containsKey(_episodeOf(overlay))) {
      return false;
    }
    if (sounds != ConvertState.done) sounds = ConvertState.done;
    current = overlay;
    var done = 0, total = 0, within = _stepStart[step]!;
    if (_count.firstMatch(what) case final c?) {
      done = int.parse(c[1]!);
      total = int.parse(c[2]!);
      if (total > 0) {
        within += (_stepEnd(step) - within) * done / total;
      }
    }
    final e = _episodeOf(overlay);
    episodes[e] = SetupEpisode(
      e,
      playable: episodes[e]!.playable,
      state: ConvertState.converting,
      step: step,
      progress: _part(overlay, within),
      done: done,
      total: total,
    );
    return true;
  }

  /// The overlay [overlay] is made. Its episode is done once its female
  /// Jesse's overlay is made too, when [female].
  bool _done(String overlay) {
    final e = _episodeOf(overlay);
    final was = episodes[e];
    if (was == null) return false;
    final whole = !female || overlay.endsWith('_female');
    episodes[e] = whole
        ? _with(was, ConvertState.done, ConvertStep.checked, 1)
        : SetupEpisode(
            e,
            state: ConvertState.converting,
            step: ConvertStep.checked,
            progress: 0.5,
            playable: true,
          );
    return true;
  }

  /// The male overlay's part of its episode's row, the first half with
  /// [female].
  double _part(String overlay, double within) => !female
      ? within
      : overlay.endsWith('_female')
      ? 0.5 + within / 2
      : within / 2;

  static String _episodeOf(String overlay) => overlay.endsWith('_female')
      ? overlay.substring(0, overlay.length - '_female'.length)
      : overlay;

  static SetupEpisode _with(
    SetupEpisode e,
    ConvertState state,
    ConvertStep step,
    double progress,
  ) => SetupEpisode(e.overlay, state: state, step: step, progress: progress);

  @override
  void stop(String message) {
    final o = current;
    if (o == null) return;
    final e = episodes[_episodeOf(o)]!;
    episodes[e.overlay] = SetupEpisode(
      e.overlay,
      state: ConvertState.stopped,
      step: e.step,
      progress: e.progress,
      message: message,
    );
  }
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

/// The plain words of a stop of [kind] in [episode] (such as `ep103`),
/// with what the player does next. [freeNeeded] is the space to free on
/// [disk] for a full disk.
String stopMessage(
  StopKind kind,
  String episode, {
  int freeNeeded = 0,
  String disk = '',
  String reason = '',
  List<String> lastLines = const [],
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
    StopKind.other =>
      'Episode $number stopped. ${lastLines.join(' ')}'.trimRight(),
  };
}

/// The words of a stop before an episode for want of space.
String spaceMessage(String folder, int free, int need) =>
    'The disk of $folder has ${gb(free)} free, and the next episode needs '
    '${gb(need)}. Free some space, then choose Continue.';
