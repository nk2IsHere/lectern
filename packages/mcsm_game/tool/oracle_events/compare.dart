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
  'footstep_start',
  'mix_load_start',
  'scene_open',
  'scene_close',
  'scene_end',
];

/// Kinds reported but left out of the verdict: the harness sees a chore's
/// end only from a Stop or Kill, never from running out, and an FMOD stop
/// only when a stopped channel had 0.5 s or more left (a StopChannel rings
/// out otherwise), where the session logs the bridge's StopChannel.
///
/// Footsteps are reported apart: the exe's Footsteps2 reads foot nodes that
/// only a drawn skeleton updates, so an agent off screen steps late or not
/// at all (formats/s2/chores.md "Footsteps and visibility"); the renderer's
/// visibility-driven pose updates are to bring them into the verdict. The
/// scene's first mix events too: the exe starts them as its banks load, 0
/// to 4 frames late from run to run.
const informationalKinds = {
  'chore_end',
  'voice_stop',
  'sound_stop',
  'footstep_start',
  'mix_load_start',
};

/// A sound start's kind: footsteps (the Footsteps folder's and the Mojang
/// step sounds Footsteps2 plays for townsfolk) and the first second's mix
/// events apart (see [informationalKinds]).
String _soundKind(String name, String state, double t) =>
    state == 'start' &&
        (name.contains('/Footsteps/') || name.contains('/step/FS_'))
    ? 'footstep_start'
    : state == 'start' && name.startsWith('event:/Mix Events/') && t < 1
    ? 'mix_load_start'
    : 'sound_$state';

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
  // The exe's times are its float total time, which drifts from the frame
  // count by a frame over a few minutes: its events are timed by frame.
  final f0 = all[at]['frame'] as num?;
  final t0 = (all[at]['t']! as num).toDouble();
  double timeOf(Map<String, Object?> e) => switch ((f0, e['frame'])) {
    (final num a, final num b) => (b - a) / 30,
    _ => (e['t']! as num).toDouble() - t0,
  };
  final out = <LogEvent>[];
  final subtitles = <Object?, String>{};
  var leaving = false;
  for (final e in all.skip(at)) {
    final t = timeOf(e);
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
            : _soundKind(name, '${e['state']}', t);
        out.add(LogEvent(kind, name, t));
      case 'scene_open' || 'scene_close':
        out.add(LogEvent(type!, _lc(e['scene']), t));
      // The branch script's `scene_end` is the scene's LoadScript of the
      // next scene's script; the reset runs that script, whose SceneOpen
      // ends the slice, in the frame its new state's first `lua_state`
      // names.
      case 'scene_end':
        leaving = true;
      case 'lua_state' when leaving:
        leaving = false;
        out.add(LogEvent('scene_end', '', t));
    }
  }
  return _toSceneEnd(out);
}

/// The port's runtime log from the anchor ([anchorIndex]) on.
List<LogEvent> portEvents(Iterable<Map<String, Object?>> lines, String anchor) {
  final all = lines.toList();
  final at = anchorIndex(all, anchor);
  if (at < 0) return const [];
  final t0 = (all[at]['t']! as num).toDouble();
  final out = <LogEvent>[];
  final texted = <String, bool>{};
  // The session logs an add of a scene already open (Reticle_Enable's
  // SceneAdd of ui_reticle at each scene start); the harness only opens.
  final open = <String>{};
  final reopened = <Map<String, Object?>>{};
  for (final e in all) {
    final scene = _lc(e['scene']);
    if (e['type'] == 'scene_open' && !open.add(scene)) reopened.add(e);
    if (e['type'] == 'scene_close') open.remove(scene);
  }
  for (final e in all.skip(at)) {
    if (reopened.contains(e)) continue;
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
            : _soundKind(name, state, t);
        out.add(LogEvent(kind, name, t));
      case 'scene_open' || 'scene_close':
        out.add(LogEvent(type!, _lc(e['scene']), t));
      // The SceneOpen is called in the reset's frame and its queued open,
      // which finds the scene missing, runs in the next frame's scene step.
      case 'slice_end':
        out.add(LogEvent('scene_end', '', t - 1 / 30));
    }
  }
  return _toSceneEnd(out);
}

/// [events] up to the scene's end: from its frame on, the next scene's
/// script runs (the exe's new Lua state reports its scenes as initial
/// opens, the port closes the slice's), so only the end itself is kept.
List<LogEvent> _toSceneEnd(List<LogEvent> events) {
  final end = events.where((e) => e.kind == 'scene_end').firstOrNull;
  if (end == null) return events;
  return [
    for (final e in events)
      if (e.t < end.t - 1e-6 || identical(e, end)) e,
  ];
}

/// [events] before [scene]'s first close's swap: up to the frame before the
/// close, whose frame the remove was asked in and the next scene's dialog
/// starts in, a frame earlier or later as its resources load.
List<LogEvent> untilClose(List<LogEvent> events, String scene) {
  final s = scene.toLowerCase();
  final close = events
      .where((e) => e.kind == 'scene_close' && e.name == s)
      .firstOrNull;
  if (close == null) return events;
  return [
    for (final e in events)
      if (e.t < close.t - 1 / 30 - 1e-6) e,
  ];
}

String _lc(Object? v) => '$v'.toLowerCase();

/// The anchor's index in [all]: a chore's first start (`<name>.chore`), or
/// the first event of the frame of a scene's last open (`<name>.scene`; the
/// two engines log a frame's opens and its chores in different orders);
/// -1 when absent.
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
  if (at < 0) return at;
  // The exe's events carry their frame, the session's their time.
  final key = all[at]['frame'] != null ? 'frame' : 't';
  final when = all[at][key];
  while (at > 0 && all[at - 1][key] == when) {
    at--;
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
  for (final l in const LineSplitter().convert(readText(path)))
    if (l.trim().isNotEmpty) (jsonDecode(l) as Map).cast<String, Object?>(),
];

/// The text of [path], gunzipped when its name ends in `.gz`.
String readText(String path) => path.endsWith('.gz')
    ? utf8.decode(gzip.decode(File(path).readAsBytesSync()))
    : File(path).readAsStringSync();
