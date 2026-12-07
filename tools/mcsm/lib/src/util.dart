import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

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

/// Returns the CPU time of this process in milliseconds from
/// `/proc/self/stat` on Linux, or 0 elsewhere.
int procCpuMs() {
  try {
    final s = File('/proc/self/stat').readAsStringSync();
    final f = s.substring(s.lastIndexOf(')') + 2).split(' ');
    return (int.parse(f[11]) + int.parse(f[12])) * 10;
  } on FileSystemException {
    return 0;
  }
}

/// Returns the bytes this process read and wrote through its file calls from
/// `/proc/self/io` on Linux, or zeros elsewhere. The page cache counts.
(int, int) procIo() {
  try {
    var read = 0, written = 0;
    for (final l in File('/proc/self/io').readAsLinesSync()) {
      if (l.startsWith('rchar: ')) read = int.parse(l.substring(7));
      if (l.startsWith('wchar: ')) written = int.parse(l.substring(7));
    }
    return (read, written);
  } on FileSystemException {
    return (0, 0);
  }
}
