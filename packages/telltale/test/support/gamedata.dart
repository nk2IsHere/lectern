import 'dart:io';

/// Path to an original install (`s1`/`s2`) for gamedata tests, or null if absent.
String? gameDir(String season) {
  final path =
      Platform.environment['MCSM_${season.toUpperCase()}'] ?? '../../$season';
  return Directory('$path/Archives').existsSync() ? path : null;
}

List<File> archivesOf(String dir) =>
    Directory('$dir/Archives')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.ttarch2'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
