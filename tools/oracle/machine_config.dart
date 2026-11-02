// Machine settings for the oracle tools (hosts, remote roots, accounts), as
// tools/toolchain/private_env.sh reads them for the shell scripts: the
// environment first, then <private>/config/*.env and <private>/secrets/*.env,
// where <private> is $MCSM_PRIVATE or the first `private/` with a `config/`
// found walking up from this script (or from the working directory).
import 'dart:io';

Map<String, String>? _files;

Map<String, String> _fromFiles() {
  if (_files != null) return _files!;
  final values = <String, String>{};
  final dir = privateDir();
  if (dir != null) {
    for (final sub in ['config', 'secrets']) {
      final d = Directory('$dir/$sub');
      if (!d.existsSync()) continue;
      final files =
          d
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.env'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        for (final raw in f.readAsLinesSync()) {
          final line = raw.trimRight();
          if (line.isEmpty || line.startsWith('#')) continue;
          final eq = line.indexOf('=');
          if (eq <= 0) continue;
          final k = line.substring(0, eq);
          if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(k)) continue;
          var v = line.substring(eq + 1);
          if (v.length >= 2 &&
              ((v.startsWith('"') && v.endsWith('"')) ||
                  (v.startsWith("'") && v.endsWith("'")))) {
            v = v.substring(1, v.length - 1);
          }
          values.putIfAbsent(k, () => v);
        }
      }
    }
  }
  return _files = values;
}

/// The private checkout's directory, or null.
String? privateDir() {
  final env = Platform.environment['MCSM_PRIVATE'];
  if (env != null && env.isNotEmpty) return env;
  final starts = <Directory>[
    if (Platform.script.scheme == 'file') File.fromUri(Platform.script).parent,
    Directory.current,
  ];
  for (var d in starts) {
    d = d.absolute;
    while (true) {
      if (Directory('${d.path}/private/config').existsSync()) {
        return '${d.path}/private';
      }
      final p = d.parent;
      if (p.path == d.path) break;
      d = p;
    }
  }
  return null;
}

/// [key] from the environment or the private config, or null.
String? machineOrNull(String key) {
  final v = Platform.environment[key];
  if (v != null && v.isNotEmpty) return v;
  final f = _fromFiles()[key];
  return f == null || f.isEmpty ? null : f;
}

/// [key] from the environment or the private config; exits with a clear
/// message when it is missing.
String machine(String key) {
  final v = machineOrNull(key);
  if (v != null) return v;
  final dir = privateDir();
  stderr.writeln('mcsm: missing machine setting $key');
  stderr.writeln(
    dir == null
        ? '  no private config found (set MCSM_PRIVATE, or check out the private '
              'repo at <repo>/private; see tools/toolchain/private_env.sh), and '
              'not set in the environment'
        : '  not in the environment nor in $dir/config/*.env or secrets/*.env',
  );
  exit(2);
}
