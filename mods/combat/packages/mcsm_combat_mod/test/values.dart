import 'dart:io';

import 'package:mcsm_combat_mod/mcsm_combat_mod.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// A file of the mod's folder fights, or of [folder] in the one of the mod.
FightFile fightsFile(String name, {String folder = 'fights'}) => (
  name: '$folder/$name',
  text: File('${mcsmRepo()}/mods/combat/$folder/$name').readAsStringSync(),
);

/// A file with [text] that is nowhere.
FightFile fileOf(String text) => (name: 'here.yml', text: text);

/// The rules for a file of an episode, such as ep105.yml.
List<FightFile> rulesOf(String name) {
  final season = 's${name[2]}/fights';
  final own = File('${mcsmRepo()}/mods/combat/$season/rules.yml');
  return [
    fightsFile('rules.yml'),
    if (own.existsSync()) fightsFile('rules.yml', folder: season),
  ];
}

/// The rules of the mod with [more] in YAML over them.
FightValues rules([String more = '']) {
  final notes = <String>[];
  final all = FightValues.read(
    [fightsFile('rules.yml')],
    fileOf(more.isEmpty ? '[{scene: a}]' : more),
    notes,
  );
  if (notes.isNotEmpty) throw StateError(notes.join('\n'));
  return all.single;
}
