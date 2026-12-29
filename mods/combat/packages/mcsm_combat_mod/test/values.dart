import 'dart:io';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The text of a file of the mod's folder fights.
String fightsFile(String name) =>
    File('${mcsmRepo()}/mods/combat/fights/$name').readAsStringSync();

/// The texts of the rules for a file of an episode, such as ep105.yml.
List<String> rulesOf(String name) {
  final season = 's${name[2]}';
  final own = File('${mcsmRepo()}/mods/combat/$season/fights/rules.yml');
  return [
    fightsFile('rules.yml'),
    if (own.existsSync()) own.readAsStringSync(),
  ];
}

/// The rules of the mod with [more] in YAML over them.
FightValues rules([String more = '']) {
  final notes = <String>[];
  final all = FightValues.read(
    [fightsFile('rules.yml')],
    more.isEmpty ? '[{scene: a}]' : more,
    notes,
  );
  if (notes.isNotEmpty) throw StateError(notes.join('\n'));
  return all.single;
}
