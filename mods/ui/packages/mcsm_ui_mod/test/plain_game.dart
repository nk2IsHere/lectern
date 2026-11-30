import 'dart:io';

/// A game folder of links to the overlays of [game] without its pointers
/// (`ui.yml` and other mods), so a test plays the game as the slicer made it
/// beside one with a mod, whatever the live folder points to. Deleted when
/// the test ends through [tearDown].
Directory plainGame(String game, void Function(void Function()) tearDown) {
  final plain = Directory.systemTemp.createTempSync('plain_game_');
  tearDown(() => plain.deleteSync(recursive: true));
  for (final e in Directory(game).listSync()) {
    if (e is! Directory) continue;
    final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    Link('${plain.path}/$name').createSync(e.path);
  }
  return plain;
}
