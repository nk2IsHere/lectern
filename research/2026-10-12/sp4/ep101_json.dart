// Export named MetaStream files as typed JSON from the Ep101 (male Jesse) mount,
// i.e. the copies the shipped game resolves when it boots Minecraft101, plus
// the winning archive of each.
//
// usage (from the repo root):
//   dart --packages=.dart_tool/package_config.json \
//     research/2026-10-12/sp4/ep101_json.dart s1 <out-dir> <regex>...
// Research aid (SP4 flow trace); the output is game-derived, keep it off-repo.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/episode_profile.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final out = Directory(args[1])..createSync(recursive: true);
  final patterns = [for (final a in args.skip(2)) RegExp(a, caseSensitive: false)];
  final profile = episodeProfile(
    inst,
    'Minecraft101',
    jesse: JesseVoice.male,
    registry: MetaTypeRegistry.s1,
  );
  final vfs = profile.mount(inst);
  try {
    for (final copies in vfs.allCopies()) {
      final c = copies.first;
      if (!patterns.any((p) => p.hasMatch(c.name))) continue;
      try {
        final f = MetaFile.parse(c.open(), MetaTypeRegistry.s1);
        final j = metaFileToJson(f, names: MapSymbolNames(const []));
        File('${out.path}/${c.name}.json').writeAsStringSync(
          const JsonEncoder.withIndent(' ').convert({
            'archive': '${c.mount.set?.name}:${c.mount.fileName}',
            'file': j,
          }),
        );
        stdout.writeln('${c.name}\t${c.mount.set?.name}:${c.mount.fileName}');
      } catch (e) {
        stdout.writeln('${c.name}\tFAILED $e');
      }
    }
  } finally {
    vfs.close();
  }
}
