// Dump every .lua the Ep101 (male Jesse) mount resolves, decrypted, plus a
// manifest naming the winning archive/set of each and every other copy.
//
// usage (from the repo root):
//   dart --packages=.dart_tool/package_config.json \
//     research/2026-10-12/sp4/ep101_lua_dump.dart s1 <out-dir>
// Research aid (SP4 flow trace); the output is game-derived, keep it off-repo.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/episode_profile.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final out = Directory(args[1])..createSync(recursive: true);
  final profile = episodeProfile(
    inst,
    'Minecraft101',
    jesse: JesseVoice.male,
    registry: MetaTypeRegistry.s1,
  );
  final vfs = profile.mount(inst);
  final manifest = <String, Object?>{'profile': profile.toJson()};
  final files = <String, Object?>{};
  try {
    for (final copies in vfs.allCopies()) {
      final c = copies.first;
      if (!c.name.toLowerCase().endsWith('.lua')) continue;
      var data = c.open().read(0, c.entry.size);
      if (sniff(data).startsWith('lua:')) {
        data = decodeLua(data, inst.cipher, source: c.name).bytes;
      }
      File('${out.path}/${c.name}').writeAsBytesSync(data);
      files[c.name] = {
        'size': data.length,
        'winner': '${c.mount.set?.name}:${c.mount.fileName}',
        'copies': [
          for (final o in copies) '${o.mount.set?.name}:${o.mount.fileName}',
        ],
      };
    }
  } finally {
    vfs.close();
  }
  manifest['files'] = files;
  File('${out.path}/_manifest.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert(manifest),
  );
  stdout.writeln('wrote ${files.length} scripts to ${out.path}');
}
