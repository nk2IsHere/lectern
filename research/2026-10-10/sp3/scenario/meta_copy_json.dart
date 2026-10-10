// Export one MetaStream file from a *specific* archive (not the global winner)
// as typed JSON. Needed because per-episode files share names across episodes
// (e.g. env_theEnd.dlog exists in Ep101 and Ep103; the winner is Ep103's).
//
// usage (run with the mcsm tool's package config):
//   dart --packages=tools/mcsm/.dart_tool/package_config.json \
//     research/2026-10-10/sp3/scenario/meta_copy_json.dart <install> <archive-file-name> <entry> <out.json>
// Research aid; output is game-derived, keep it off-repo.
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final path = inst.archivePaths().firstWhere((p) => p.endsWith(args[1]));
  final a = inst.openArchive(path);
  try {
    final e = a.lookup(args[2]) ?? (throw StateError('missing ${args[2]}'));
    final f = MetaFile.parse(a.open(e), MetaTypeRegistry.s1);
    File(args[3]).writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(
        metaFileToJson(f, names: MapSymbolNames(const [])),
      ),
    );
    stdout.writeln('wrote ${args[3]}');
  } finally {
    a.close();
  }
}
