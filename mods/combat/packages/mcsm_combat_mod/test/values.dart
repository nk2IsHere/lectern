import 'dart:io';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The text of a file of the mod's folder fights.
String fightsFile(String name) =>
    File('${mcsmRepo()}/mods/combat/fights/$name').readAsStringSync();

/// The rules of the mod with [more] in YAML over them.
FightValues rules([String more = '']) {
  final notes = <String>[];
  final all = FightValues.read(
    fightsFile('rules.yml'),
    more.isEmpty ? '[{scene: a}]' : more,
    notes,
  );
  if (notes.isNotEmpty) throw StateError(notes.join('\n'));
  return all.single;
}
