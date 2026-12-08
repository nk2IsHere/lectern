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

/// The part of an overlay that each step starts at, from 0 to 1. In the
/// workstation's first conversion that the tests replay the slicing took
/// 59 % of S1's overlays and 85 % of S2's [player, "The conversion"]. A
/// start above an overlay's own share drops its time left at once, which
/// the time since its slicing does not. The story starts at half.
const stepStart = {
  ConvertStep.read: 0.0,
  ConvertStep.story: 0.5,
  ConvertStep.graphics: 0.57,
  ConvertStep.saved: 0.89,
};

/// The part of a season's balance that each of its steps starts at, from 0
/// to 1, the mean of both seasons' balances in the same conversion [player,
/// "Space and time estimates"]. The archives' step moves with its count.
const balanceStepStart = {
  'reading': 0.0,
  'placing': 0.31,
  'archives': 0.52,
  'checking': 0.65,
  'packing': 0.76,
  'records': 0.76,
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
/// start is in work until its `made at` line. Each season of [balances] is
/// balanced once its episodes are made, from its `balancing` line to its
/// `balanced` line.
final class ToolProgress implements ToolLines {
  ToolProgress(
    List<String> episodes, {
    required this.female,
    List<int> balances = const [],
    DateTime Function()? now,
  }) : episodes = {
         for (final e in episodes)
           e: SetupEpisode(e, female: female ? const SetupPart() : null),
       },
       balances = {for (final s in balances) s: const SetupPart()},
       _now = now ?? DateTime.now;

  final bool female;
  final Map<String, SetupEpisode> episodes;
  final DateTime Function() _now;

  /// The balance of each season that the conversion balances, by 1 and 2.
  final Map<int, SetupPart> balances;

  /// The overlays in work, in the order that they started.
  final working = <String>{};

  /// The overlays made in this run from their slicing, each with its
  /// minutes from the slicing to its `made at` line and its minutes of
  /// [overlayMinutesOf]. The setup takes them for the pace of the estimate.
  final madeTimes = <({double minutes, double base})>[];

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
  static final _made = RegExp(r'^(\S+): (?:made at |rebased over )');
  static final _failed = RegExp(r'^(\S+): the slice or its cook failed');
  static final _sounds = RegExp(r'^progress: setup sounds (\d+)');
  static final _count = RegExp(r'^graphics (\d+)/(\d+)$');
  static final _season = RegExp(r'^s[12]$');
  static final _balancing = RegExp(
    r'^progress: \d+/\d+ s([12]) balancing(?: (\w+)(?: (\d+)/(\d+))?)?$',
  );
  static final _balanced = RegExp(r'^s([12]): balanced$');
  static final _balanceStopped = RegExp(r'^s([12]): the balance stopped');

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
    for (final MapEntry(:key, :value) in balances.entries) {
      if (!value.isDone) balances[key] = const SetupPart();
    }
  }

  /// Takes a line of a season's balance. Returns null for another line.
  bool? _balance(String line) {
    if (_balancing.firstMatch(line) case final m?) {
      final season = int.parse(m[1]!);
      final was = balances[season];
      if (was == null || was.isDone) return false;
      final step = m[2] ?? 'reading';
      var at = balanceStepStart[step] ?? was.progress;
      if (m[3] != null && int.parse(m[4]!) > 0) {
        final end = balanceStepStart['checking']!;
        at += (end - at) * int.parse(m[3]!) / int.parse(m[4]!);
      }
      current = 's$season';
      balances[season] = SetupPart(
        state: ConvertState.converting,
        progress: at,
        since: was.state == ConvertState.converting ? was.since : _now(),
      );
      return true;
    }
    if (_balanced.firstMatch(line) case final m?) {
      balances[int.parse(m[1]!)] = SetupPart.made;
      return true;
    }
    if (_balanceStopped.firstMatch(line) case final m?) {
      final season = int.parse(m[1]!);
      final was = balances[season] ?? const SetupPart();
      balances[season] = SetupPart(
        state: ConvertState.stopped,
        progress: was.progress,
      );
      return true;
    }
    return null;
  }

  /// The season whose balance is in work, null when none is.
  int? get balancing => balances.entries
      .where((e) => e.value.state == ConvertState.converting)
      .firstOrNull
      ?.key;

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
      for (final k in balances.keys) {
        balances[k] = SetupPart.made;
      }
      return true;
    }
    if (_balance(line) case final b?) return b;
    if (_made.firstMatch(line) case final m?) {
      if (_partOf(m[1]!)?.begun case final b?) {
        // An episode's own overlay of number 1 makes its season.
        final o = m[1]!;
        madeTimes.add((
          minutes: _now().difference(b).inMilliseconds / 60000,
          base: overlayMinutesOf(
            int.parse(o.substring(2, 3)),
            first: _numberOf(o) == 1 && !o.endsWith('_female'),
            female: o.endsWith('_female'),
          ),
        ));
      }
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
      'rebuilding' ||
      'taking the staged slice' => ConvertStep.saved,
      'compiling Metal libraries' => ConvertStep.graphics,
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
          begun: p.state == ConvertState.converting
              ? p.begun
              : (step == ConvertStep.read ? _now() : null),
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
    for (final MapEntry(:key, :value) in balances.entries) {
      if (value.state != ConvertState.converting) continue;
      balances[key] = SetupPart(
        state: ConvertState.stopped,
        progress: value.progress,
      );
    }
    // A stop of a balance alone leaves the episodes as they are.
    if (working.isEmpty && current != null && _season.hasMatch(current!)) {
      return;
    }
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
/// [episode] may also be a season's overlay, `s1` or `s2`, whose balance
/// stopped.
String stopMessage(
  StopKind kind,
  String episode, {
  int freeNeeded = 0,
  String disk = '',
  String reason = '',
  String? error,
}) {
  final balance = RegExp(r'^s[12]$').hasMatch(episode);
  final season = int.parse(episode.substring(balance ? 1 : 2)[0]);
  final what = balance
      ? 'The balance of ${seasonName(season)}'
      : 'Episode ${int.parse(episode.substring(3, 5))}';
  return switch (kind) {
    StopKind.diskFull =>
      '$what stopped. The disk is full. Free ${gb(freeNeeded)} on '
          '$disk, then choose Continue. The episodes converted so far are '
          'kept.',
    StopKind.memory =>
      '$what stopped. The computer ran out of memory. Close other '
          'programs or set Parallel Tasks to 2, then choose Continue.',
    StopKind.toolMissing when balance =>
      '$what could not run. A part of Lectern did not start ($reason). '
          'Install Lectern again.',
    StopKind.toolMissing =>
      '${seasonName(season)}, $what could not be converted. A part of '
          'Lectern did not start ($reason). Install Lectern again.',
    StopKind.installMoved =>
      '${seasonName(season)} is no longer where it was installed. Choose its '
          'folder again on the Games tab.',
    StopKind.other when error != null =>
      '$what stopped with the error "${_cut(error)}". Show Log has '
          'the details.',
    StopKind.other =>
      '$what stopped. The conversion tool ended with an error. Show '
          'Log has the details.',
  };
}

String _cut(String s) => s.length <= 160 ? s : '${s.substring(0, 159)}…';

/// The words of a stop before an episode for want of space. [need] is the
/// most space that the rest of the conversion takes.
String spaceMessage(String folder, int free, int need) =>
    'The disk of $folder has ${gb(free)} free, and the rest of the '
    'conversion needs ${gb(need)}. Free some space, then choose Continue.';
