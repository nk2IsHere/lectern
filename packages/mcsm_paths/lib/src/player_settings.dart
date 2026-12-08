// The player's settings that the tools read too, in `settings.json` of the
// data folder: the installs that the setup chose and the game folder's
// place.
import 'dart:convert';
import 'dart:io';

import 'replace_file.dart';

/// The data folder of a player outside a checkout on [os] (`macos`,
/// `windows`, `linux`) with [environment]: `~/Library/Application
/// Support/Lectern` on macOS, `%LOCALAPPDATA%/Lectern` on Windows and
/// `$XDG_DATA_HOME/lectern` on Linux, `~/.local/share/lectern` without it.
String userDataDir({String? os, Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final o = os ?? Platform.operatingSystem;
  String fwd(String p) => p.replaceAll(r'\', '/');
  return switch (o) {
    'macos' => '${env['HOME']}/Library/Application Support/Lectern',
    'windows' => fwd(
      '${env['LOCALAPPDATA'] ?? '${env['USERPROFILE']}/AppData/Local'}/Lectern',
    ),
    _ => switch (env['XDG_DATA_HOME']) {
      final x? when x.isNotEmpty => '$x/lectern',
      _ => '${env['HOME']}/.local/share/lectern',
    },
  };
}

/// The contents of the settings file [path], empty when it is missing or
/// not JSON.
Map<String, Object?> readPlayerSettings(String path) {
  try {
    final j = jsonDecode(File(path).readAsStringSync());
    return j is Map<String, Object?> ? j : {};
  } on FileSystemException {
    return {};
  } on FormatException {
    return {};
  }
}

/// Writes [changes] into the settings file [path] over what it holds. A
/// null value removes its key.
void writePlayerSettings(String path, Map<String, Object?> changes) {
  final s = readPlayerSettings(path);
  for (final MapEntry(:key, :value) in changes.entries) {
    value == null ? s.remove(key) : s[key] = value;
  }
  final f = File(path)..parent.createSync(recursive: true);
  final tmp = File('$path.tmp')
    ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(s));
  replaceFile(tmp.path, f.path);
}
