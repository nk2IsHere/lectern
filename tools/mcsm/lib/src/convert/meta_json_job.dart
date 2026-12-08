import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';

class JsonJobResult {
  JsonJobResult(this.files, this.failures);
  final int files;
  final List<String> failures;
}

/// Parses (and optionally exports or round-trip checks) the named winners of one archive.
JsonJobResult runJsonJob({
  required String installDir,
  GameProfile? season,
  required String archivePath,
  required List<String> names,
  required List<String> symbolNames,
  String? outDir,
  required bool check,
}) {
  final inst = openInstallOf(installDir, season);
  final reg = MetaTypeRegistry.of(inst.profile);
  final syms = MapSymbolNames(symbolNames);
  final failures = <String>[];
  var files = 0;
  Tta4Archive? a;
  try {
    a = inst.openArchive(archivePath);
    for (final n in names) {
      files++;
      try {
        final e =
            a.lookup(n) ??
            (throw TelltaleFormatError('missing entry', source: n));
        final src = a.open(e);
        final f = MetaFile.parse(src, reg);
        if (check) {
          final original = src.read(0, e.size);
          final again = f.toBytes();
          if (again.length != original.length || !_same(again, original)) {
            failures.add('$n: round-trip differs');
          }
        }
        if (outDir != null) {
          final ext = n.contains('.')
              ? n.substring(n.lastIndexOf('.') + 1).toLowerCase()
              : 'none';
          File('$outDir/json/$ext/${safeFileName(n)}.json')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(
              const JsonEncoder.withIndent(
                ' ',
              ).convert(metaFileToJson(f, names: syms)),
            );
        }
      } on TelltaleFormatError catch (err) {
        failures.add('$n: ${err.message}');
      }
    }
  } on TelltaleFormatError catch (err) {
    failures.add('${baseName(archivePath)}: ${err.message}');
  } finally {
    a?.close();
  }
  return JsonJobResult(files, failures);
}

bool _same(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
