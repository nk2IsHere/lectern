import 'dart:convert';

/// Strips Telltale's `[...]` and `{...}` direction markup from line text
/// (INFERRED, REPORT-scenario "Runtime API").
String stripMarkup(String text) => text
    .replaceAll(RegExp(r'\[[^\]]*\]|\{[^}]*\}'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Timestamped runtime events, written as JSON lines.
class EventLog {
  final lines = <Map<String, Object?>>[];

  /// Lines before [lines]' first (a session restored from a snapshot holds
  /// only the snapshot's tail of the log; [base] lines came before it), and
  /// how many of them weren't real-time-only lines ([baseKept]).
  int base = 0, baseKept = 0;
  final _listeners = <void Function(Map<String, Object?>)>[];

  /// A replica's log (perf plan C2): adds go to the sim's log instead, and
  /// come back with its lines ([append]).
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
