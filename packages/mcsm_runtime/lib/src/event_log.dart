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
  final _listeners = <void Function(Map<String, Object?>)>[];

  void add(double t, String type, [Map<String, Object?> fields = const {}]) {
    final line = {'t': t, 'type': type, ...fields};
    lines.add(line);
    for (final l in _listeners) {
      l(line);
    }
  }

  void listen(void Function(Map<String, Object?> line) f) => _listeners.add(f);

  String toJsonLines() => [for (final l in lines) '${jsonEncode(l)}\n'].join();
}
