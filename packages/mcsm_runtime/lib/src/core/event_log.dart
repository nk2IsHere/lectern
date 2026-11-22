import 'dart:convert';

/// Strips Telltale's `[...]` and `{...}` direction markup from line text [INF].
String stripMarkup(String text) => text
    .replaceAll(RegExp(r'\[[^\]]*\]|\{[^}]*\}'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Timestamped runtime events, written as JSON lines.
class EventLog {
  final lines = <Map<String, Object?>>[];

  /// Lines before [lines]' first (a session restored from a snapshot holds
  /// only the snapshot's tail of the log; a [window]ed log drops its oldest
  /// lines; [base] lines came before it), and how many of them weren't
  /// real-time-only lines ([baseKept], [realTimeTypes]).
  int base = 0, baseKept = 0;

  /// Event types only a real-time run logs (the preloader's `hitch`, the
  /// player's `held` and `host`, `warning`): left out of event-log
  /// comparisons and counts.
  static const realTimeTypes = {'hitch', 'held', 'host', 'warning'};

  /// When over 0, [trim] keeps about this many of the newest lines: a
  /// real-time run's log holds ~150,000 lines by an episode's end on the sim
  /// and the UI's replica each, and its run's `events.jsonl` has them all.
  int window = 0;

  /// A real-time run's [window]: a few minutes of play.
  static const realTimeWindow = 20000;

  /// The lines a [trim] dropped that the F1 panel's choice list reads for
  /// the whole run: each choice offered and made, with the line said before
  /// the offer.
  final older = <Map<String, Object?>>[];
  Map<String, Object?>? _said;

  /// The position after the newest line, counted from the run's first.
  int get end => base + lines.length;

  /// The lines from position [from] on (the window's first when it is
  /// older); not a copy when that is every line.
  List<Map<String, Object?>> since(int from) {
    final i = from - base;
    if (i <= 0) return lines;
    // A frame's new lines, the copy the snapshot sends (none most frames).
    // alloc: the snapshot's tail
    return i >= lines.length ? const [] : lines.sublist(i);
  }

  /// Drops the oldest lines before position [upTo] (what every reader that
  /// goes by position has read) beyond [window], a quarter of it at a time.
  // alloc-cold: once per ~[window] / 4 lines.
  void trim(int upTo) {
    if (window <= 0 || lines.length <= window + window ~/ 4) return;
    final n = (lines.length - window).clamp(0, upTo - base);
    if (n <= 0) return;
    for (var i = 0; i < n; i++) {
      final l = lines[i];
      final type = l['type'];
      if (!realTimeTypes.contains(type)) baseKept++;
      switch (type) {
        case 'line_start':
          _said = l;
        case 'choices':
          if (_said case final said?) older.add(said);
          _said = null;
          older.add(l);
        case 'choice':
          older.add(l);
      }
    }
    lines.removeRange(0, n);
    base += n;
  }

  final _listeners = <void Function(Map<String, Object?>)>[];

  /// A replica's log (the player's UI isolate): adds go to the sim's log
  /// instead, and come back with its lines ([append]).
  void Function(double t, String type, Map<String, Object?> fields)? forward;

  void add(double t, String type, [Map<String, Object?> fields = const {}]) {
    if (forward case final f?) return f(t, type, fields);
    final line = {'t': t, 'type': type, ...fields};
    lines.add(line);
    for (final l in _listeners) {
      l(line);
    }
  }

  /// The sim's [lines] since the last append (a replica's log).
  void append(Iterable<Map<String, Object?>> more) {
    for (final line in more) {
      lines.add(line);
      for (final l in _listeners) {
        l(line);
      }
    }
  }

  void listen(void Function(Map<String, Object?> line) f) => _listeners.add(f);

  String toJsonLines() => [for (final l in lines) '${jsonEncode(l)}\n'].join();
}
