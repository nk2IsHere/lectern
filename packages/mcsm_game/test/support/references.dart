import 'dart:convert';
import 'dart:io';

/// A set of reference runs in `test/fixtures/<set>/` that
/// research/2026-12-02/references/reference_fixture.py writes: per run the
/// port's recorded route and the exe's events of the same drive, with the
/// oracle run in `source.json`.
class References {
  References(this.set);

  final String set;

  late final Map<String, Object?> _source =
      (jsonDecode(File('test/fixtures/$set/source.json').readAsStringSync())
              as Map)
          .cast();

  /// The source tag of the exe's events.
  String get source => _source['source']! as String;

  /// The runs in name order.
  List<String> get runs => (_source['runs']! as List).cast<String>();

  /// The route of [run] (gzipped JSON lines).
  String route(String run) => 'test/fixtures/$set/${run}_route.jsonl.gz';

  /// The exe's events of [run] (gzipped JSON lines).
  String oracle(String run) => 'test/fixtures/$set/${run}_oracle.jsonl.gz';

  /// The file [name] of [run] (`residuals.txt`, `segments.json`), or null.
  File? file(String run, String name) {
    final f = File('test/fixtures/$set/${run}_$name');
    return f.existsSync() ? f : null;
  }
}
