import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

RegExp globToRegExp(String glob) {
  final b = StringBuffer('^');
  for (final ch in glob.split('')) {
    b.write(switch (ch) {
      '*' => '.*',
      '?' => '.',
      _ => RegExp.escape(ch),
    });
  }
  b.write(r'$');
  return RegExp(b.toString(), caseSensitive: false);
}

/// Runs [task] over [items] with at most [jobs] in flight; results keep input order.
Future<List<R>> runPool<T, R>(
  List<T> items,
  int jobs,
  Future<R> Function(T) task,
) async {
  final results = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      results[i] = await task(items[i]);
    }
  }

  await Future.wait([for (var j = 0; j < jobs; j++) worker()]);
  return results.cast<R>();
}

/// The data root (`MCSM_DATA`, the repo's `.env`, else `<repo>/data`:
/// package:mcsm_paths), or null outside the repo with nothing configured.
String? defaultOutDir() {
  try {
    return mcsmData();
  } on StateError {
    return null;
  }
}

/// exFAT forbids these in file names.
String safeFileName(String name) =>
    name.replaceAll(RegExp(r'[\x00-\x1f"*/:<>?\\|]'), '_');

/// Reports archives a tolerant mount skipped, on stderr (stdout stays clean).
void warnFailed(GameVfs v) {
  v.failedArchives.forEach(
    (name, error) => stderr.writeln('skipped $name: $error'),
  );
}
