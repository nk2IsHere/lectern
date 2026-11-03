// The exe's event log (the S2 harness's `events.log`) against a session's
// runtime log: chores, lines, sounds and scenes, each in order and with its
// time from a common anchor (the scene open both logs share).
import 'dart:convert';
import 'dart:io';

/// One comparable event: its kind (`chore_start`, `line_start`, ...), what
/// it names (a chore file, a line id, a sound event, a scene) and its time
/// in seconds from the anchor.
class LogEvent {
  LogEvent(this.kind, this.name, this.t);
  final String kind;
  final String name;
  final double t;

  @override
  String toString() => '${t.toStringAsFixed(3)} $kind $name';
}

/// The kinds compared, as both logs name them.
const comparedKinds = [
  'chore_start',
  'chore_end',
  'line_start',
  'line_end',
  'voice_start',
  'voice_stop',
  'sound_start',
  'sound_stop',
  'scene_open',
  'scene_close',
];

/// Kinds reported but left out of the verdict: the harness sees a chore's
/// end only from a Stop or Kill, never from running out, and an FMOD stop
/// only when a stopped channel had 0.5 s or more left (a StopChannel rings
/// out otherwise), where the session logs the bridge's StopChannel.
const informationalKinds = {'chore_end', 'voice_stop', 'sound_stop'};

/// The exe's events from the anchor ([anchorIndex]) on, named as the port
/// names them: sounds by event path through the slice's `audio/events.json`
/// ([soundNames], GUID → path), voice sounds (the language's programmer
/// events) left to their lines.
List<LogEvent> oracleEvents(
  Iterable<Map<String, Object?>> lines,
  String anchor,
  Map<String, String> soundNames,
) {
  final all = lines.toList();
  final at = anchorIndex(all, anchor);
  if (at < 0) return const [];
  final t0 = (all[at]['t']! as num).toDouble();
  final out = <LogEvent>[];
  final subtitles = <Object?, String>{};
  for (final e in all.skip(at)) {
    final t = (e['t']! as num).toDouble() - t0;
    final type = e['type'] as String?;
    switch (type) {
      case 'chore_start' || 'chore_end':
        out.add(LogEvent(type!, _lc(e['file']), t));
      // The harness's lines are subtitles: a subtitle's end names only its
      // id, so it takes the language resource of the start with that id.
      case 'line_start':
        final res = '${e['langres']}';
        subtitles[e['id']] = res;
        out.add(LogEvent(type!, res, t));
      case 'line_end':
        out.add(LogEvent(type!, subtitles[e['id']] ?? '${e['id']}', t));
      case 'sound':
        final g = e['guid'] as String?;
        final name = g == null ? null : soundNames[g];
        if (name == null) continue;
        // A voice line is the language's programmer event.
        final kind = name.startsWith('event:/Langs/')
            ? 'voice_${e['state']}'
            : 'sound_${e['state']}';
        out.add(LogEvent(kind, name, t));
      case 'scene_open' || 'scene_close':
        out.add(LogEvent(type!, _lc(e['scene']), t));
    }
  }
  return out;
}

/// The port's runtime log from the anchor ([anchorIndex]) on.
List<LogEvent> portEvents(Iterable<Map<String, Object?>> lines, String anchor) {
  final all = lines.toList();
  final at = anchorIndex(all, anchor);
  if (at < 0) return const [];
  final t0 = (all[at]['t']! as num).toDouble();
  final out = <LogEvent>[];
  final texted = <String, bool>{};
  for (final e in all.skip(at)) {
    final t = (e['t']! as num).toDouble() - t0;
    final type = e['type'] as String?;
    switch (type) {
      case 'chore_start' || 'chore_end':
        out.add(LogEvent(type!, _lc(e['file']), t));
      // A line with no text makes no subtitle.
      case 'line_start' || 'line_end':
        final id = '${e['id']}';
        if (type == 'line_start') texted[id] = '${e['text'] ?? ''}' != '';
        if (texted[id] ?? false) out.add(LogEvent(type!, id, t));
      // Sounds are what the audio bridge starts and stops (what reaches
      // FMOD, as the harness's FMOD hooks see the exe's).
      case 'sound' when e['bridge'] == true:
        final name = '${e['event']}';
        final state = e['state'] == 'start' ? 'start' : 'stop';
        final kind = name.startsWith('event:/Langs/')
            ? 'voice_$state'
            : 'sound_$state';
        out.add(LogEvent(kind, name, t));
      case 'scene_open' || 'scene_close':
        out.add(LogEvent(type!, _lc(e['scene']), t));
    }
  }
  return out;
}

String _lc(Object? v) => '$v'.toLowerCase();

/// The anchor's index in [all]: a chore's first start (`<name>.chore`), or
/// a scene's last open (`<name>.scene`); -1 when absent.
int anchorIndex(List<Map<String, Object?>> all, String anchor) {
  final a = anchor.toLowerCase();
  final chore = a.endsWith('.chore');
  var at = -1;
  for (var i = 0; i < all.length; i++) {
    final e = all[i];
    if (chore) {
      if (e['type'] == 'chore_start' && _lc(e['file']) == a) return i;
    } else if (e['type'] == 'scene_open' && _lc(e['scene']) == a) {
      at = i;
    }
  }
  return at;
}

/// One kind's comparison: matched pairs in order (by name, a frame's
/// events in any order), what only one side has, and the largest time
/// difference of a matched pair.
class KindReport {
  KindReport(this.kind);
  final String kind;
  final matched = <(LogEvent, LogEvent)>[];
  final onlyOracle = <LogEvent>[];
  final onlyPort = <LogEvent>[];

  double get maxDt => matched.fold(
    0.0,
    (m, p) => (p.$1.t - p.$2.t).abs() > m ? (p.$1.t - p.$2.t).abs() : m,
  );

  /// Matched pairs more than [tol] seconds apart.
  Iterable<(LogEvent, LogEvent)> late(double tol) =>
      matched.where((p) => (p.$1.t - p.$2.t).abs() > tol);
}

/// Compares [oracle] and [port] up to [until] seconds after the anchor,
/// kind by kind: an LCS on names (the order), then the times of the pairs.
List<KindReport> compareLogs(
  List<LogEvent> oracle,
  List<LogEvent> port, {
  double until = double.infinity,
}) {
  final out = <KindReport>[];
  for (final kind in comparedKinds) {
    final a = [
      for (final e in oracle)
        if (e.kind == kind && e.t <= until) e,
    ];
    final b = [
      for (final e in port)
        if (e.kind == kind && e.t <= until) e,
    ];
    final r = KindReport(kind);
    // Within one frame the two engines may log in different orders, so
    // each side is sorted by (frame, name) before the LCS.
    int frame(LogEvent e) => (e.t * 30).round();
    int cmp(LogEvent x, LogEvent y) {
      final f = frame(x).compareTo(frame(y));
      return f != 0 ? f : x.name.compareTo(y.name);
    }

    a.sort(cmp);
    b.sort(cmp);
    final n = a.length, m = b.length;
    final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = a[i].name == b[j].name
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (a[i].name == b[j].name) {
        r.matched.add((a[i++], b[j++]));
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        r.onlyOracle.add(a[i++]);
      } else {
        r.onlyPort.add(b[j++]);
      }
    }
    r.onlyOracle.addAll(a.skip(i));
    r.onlyPort.addAll(b.skip(j));
    out.add(r);
  }
  return out;
}

List<Map<String, Object?>> readJsonLines(String path) => [
  for (final l in File(path).readAsLinesSync())
    if (l.trim().isNotEmpty) (jsonDecode(l) as Map).cast<String, Object?>(),
];
