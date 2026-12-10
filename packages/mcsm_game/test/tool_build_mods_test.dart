import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import '../tool/src/build_mods.dart';

/// [file]'s text and that of the files it imports from the tool folder.
String _withImports(File file, [Set<String>? seen]) {
  seen ??= {};
  if (!seen.add(file.absolute.path)) return '';
  final text = file.readAsStringSync();
  final out = StringBuffer(text);
  for (final m in RegExp(
    r"^import '([^:']+)';",
    multiLine: true,
  ).allMatches(text)) {
    final dep = File('${file.parent.path}/${m[1]}');
    if (dep.existsSync()) out.write(_withImports(dep, seen));
  }
  return out.toString();
}

void main() {
  test('registerBuildMods registers the UI mod as the player does', () {
    registerBuildMods();
    expect(GameExtensions.all.map((e) => e.id), contains('ui'));
  });

  // The player refuses a snapshot that lacks the section of a registered
  // extension, and a tool without the mods refuses the player's snapshots
  // and writes such snapshots.
  test('every tool that reads or writes snapshots registers the build '
      'mods', () {
    final snapshots = RegExp(
      r'openReplay\(|readSnapshot\(|GameSnapshot\.open\(',
    );
    final tools = Directory(
      'tool',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));
    var checked = 0;
    for (final f in tools) {
      if (!snapshots.hasMatch(_withImports(f))) continue;
      checked++;
      expect(
        f.readAsStringSync(),
        contains('registerBuildMods();'),
        reason: '${f.path} uses snapshots without the build mods',
      );
    }
    expect(checked, greaterThan(5));
  });
}
