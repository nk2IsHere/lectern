import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import 'util.dart';

class ScannedFile {
  ScannedFile(
    this.name,
    this.size,
    this.crc,
    this.preload,
    this.kind,
    this.classes,
    this.error,
  );
  final String name;
  final int size, crc, preload;
  final String kind;
  final List<(int, int)> classes;
  final String? error;
}

/// One archive's scan: its files, or the archive-level error that stopped it.
class ArchiveScan {
  ArchiveScan(this.files, this.error);
  final List<ScannedFile> files;
  final String? error;
}

/// Sniffs every entry of one archive (isolate-friendly; returns plain data).
/// An archive that cannot be opened yields an [ArchiveScan] with [error] set.
ArchiveScan scanArchiveAt(
  String installDir,
  String archivePath, {
  GameProfile? season,
}) {
  final inst = openInstallOf(installDir, season);
  final Tta4Archive a;
  try {
    a = inst.openArchive(archivePath);
  } on TelltaleFormatError catch (e) {
    return ArchiveScan(const [], e.toString());
  }
  try {
    final entries = [...a.entries]
      ..sort((x, y) => x.offset.compareTo(y.offset));
    return ArchiveScan([for (final e in entries) _scan(a, e)], null);
  } finally {
    a.close();
  }
}

ScannedFile _scan(Tta4Archive a, Tta4Entry e) {
  var kind = '?';
  try {
    final src = a.open(e);
    kind = sniff(
      src.read(0, e.size < sniffHeadLength ? e.size : sniffHeadLength),
    );
    final classes = kind == 'meta:MSV5' || kind == 'meta:MSV6'
        ? [
            for (final c in parseMetaHeader(src).classes)
              (c.typeCrc, c.versionCrc),
          ]
        : const <(int, int)>[];
    return ScannedFile(
      e.name,
      e.size,
      e.nameCrc,
      e.preloadSize,
      kind,
      classes,
      null,
    );
  } on TelltaleFormatError catch (err) {
    return ScannedFile(
      e.name,
      e.size,
      e.nameCrc,
      e.preloadSize,
      kind,
      const [],
      err.message,
    );
  }
}

class CatalogResult {
  CatalogResult(this.records, this.summary);
  final List<Map<String, Object?>> records;
  final Map<String, Object?> summary;
}

String _ext(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

Future<CatalogResult> buildCatalog(
  String installDir, {
  int jobs = 4,
  GameProfile? season,
}) async {
  final inst = openInstallOf(installDir, season);
  final symbols = SymbolTable.fromExecutable(inst.readExecutable());
  final vfs = GameVfs.mount(inst, tolerant: true);
  final mountByFile = {for (final m in vfs.mounts) m.fileName.toLowerCase(): m};
  final archives = inst.archivePaths();
  final scanned = await runPool(
    archives,
    jobs,
    (String p) =>
        Isolate.run(() => scanArchiveAt(installDir, p, season: inst.profile)),
  );

  final records = <Map<String, Object?>>[];
  for (var i = 0; i < archives.length; i++) {
    final fileName = baseName(archives[i]);
    final mount = mountByFile[fileName.toLowerCase()];
    for (final f in scanned[i].files) {
      final winner =
          mount != null && identical(vfs.resolve(f.name)?.mount, mount);
      records.add({
        'name': f.name,
        'ext': _ext(f.name),
        'archive': fileName,
        'set': mount?.set?.name,
        'rank': mount?.rank,
        'winner': winner,
        'size': f.size,
        'crc64': hex64(f.crc),
        'preload': f.preload,
        'kind': f.kind,
        if (f.classes.isNotEmpty)
          'classes': [
            for (final (t, v) in f.classes)
              {
                'type': symbols.lookup(t),
                'typeCrc': hex64(t),
                'versionCrc': v.toRadixString(16).padLeft(8, '0'),
              },
          ],
        if (f.error != null) 'error': f.error,
      });
    }
  }
  records.sort((a, b) {
    final n = (a['name'] as String).toLowerCase().compareTo(
      (b['name'] as String).toLowerCase(),
    );
    if (n != 0) return n;
    final r = ((a['rank'] as int?) ?? 1 << 30).compareTo(
      (b['rank'] as int?) ?? 1 << 30,
    );
    return r != 0
        ? r
        : (a['archive'] as String).compareTo(b['archive'] as String);
  });

  final failedArchives = <String, String>{
    ...vfs.failedArchives,
    for (var i = 0; i < archives.length; i++)
      if (scanned[i].error != null) baseName(archives[i]): scanned[i].error!,
  };
  final summary = _summarise(inst, vfs, records, failedArchives);
  vfs.close();
  return CatalogResult(records, summary);
}

Map<String, Object?> _summarise(
  GameInstall inst,
  GameVfs vfs,
  List<Map<String, Object?>> records,
  Map<String, String> failedArchives,
) {
  Map<String, Map<String, int>> group(
    String Function(Map<String, Object?>) key,
  ) {
    final out = <String, Map<String, int>>{};
    for (final r in records) {
      final g = out.putIfAbsent(
        key(r),
        () => {'count': 0, 'bytes': 0, 'winners': 0},
      );
      g['count'] = g['count']! + 1;
      g['bytes'] = g['bytes']! + (r['size'] as int);
      if (r['winner'] == true) g['winners'] = g['winners']! + 1;
    }
    return Map.fromEntries(
      out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  final typeVersions = <String, Set<String>>{};
  final unresolved = <String, int>{};
  for (final r in records) {
    for (final c in (r['classes'] as List?) ?? const []) {
      final m = c as Map;
      final name = (m['type'] as String?) ?? '#${m['typeCrc']}';
      typeVersions.putIfAbsent(name, () => {}).add(m['versionCrc'] as String);
      if (m['type'] == null) {
        unresolved.update(
          m['typeCrc'] as String,
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
    }
  }
  final sizesByName = <String, Set<int>>{};
  final copiesByName = <String, int>{};
  for (final r in records) {
    final key = (r['name'] as String).toLowerCase();
    sizesByName.putIfAbsent(key, () => {}).add(r['size'] as int);
    copiesByName.update(key, (n) => n + 1, ifAbsent: () => 1);
  }
  return {
    'season': inst.profile.season,
    'title': inst.profile.title,
    'archives': records.map((r) => r['archive']).toSet().length,
    'files': copiesByName.length,
    'copies': records.length,
    'sets': [
      for (final s in vfs.sets)
        {
          'name': s.name,
          'mode': s.enableMode.name,
          'priority': s.priority,
          'destination': s.logicalDestination,
          'version': s.version,
          'archives': s.archives,
          'descriptor': s.descriptor,
        },
    ],
    'unregisteredArchives': [
      for (final m in vfs.mounts)
        if (m.set == null) m.fileName,
    ],
    'missingArchives': vfs.missingArchives,
    'failedArchives': {
      for (final k in failedArchives.keys.toList()..sort())
        k: failedArchives[k],
    },
    'unmountedArchives': vfs.unmountedArchives,
    'byExt': group((r) => r['ext'] as String),
    'byKind': group((r) => r['kind'] as String),
    'byRootClass': group((r) {
      final cs = r['classes'] as List?;
      if (cs == null || cs.isEmpty) return '-';
      final m = cs.first as Map;
      return (m['type'] as String?) ?? '#${m['typeCrc']}';
    }),
    'typeVersions': {
      for (final k in typeVersions.keys.toList()..sort())
        k: (typeVersions[k]!.toList()..sort()),
    },
    'unresolvedTypes': Map.fromEntries(
      unresolved.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    ),
    'shadowing': {
      'namesWithCopies': copiesByName.values.where((n) => n > 1).length,
      'namesWhereSizesDiffer': sizesByName.values
          .where((s) => s.length > 1)
          .length,
    },
    'errors': [
      for (final k in failedArchives.keys.toList()..sort())
        '$k: ${failedArchives[k]}',
      for (final r in records)
        if (r['error'] != null) '${r['archive']}:${r['name']}: ${r['error']}',
    ],
  };
}

String summaryMarkdown(Map<String, Object?> s) {
  final b = StringBuffer()
    ..writeln('# Catalog: ${s['season']}')
    ..writeln()
    ..writeln(
      '${s['title']}. ${s['archives']} archives, ${s['files']} '
      'unique files, ${s['copies']} copies.',
    )
    ..writeln()
    ..writeln('Unregistered archives: ${s['unregisteredArchives']}  ')
    ..writeln('Missing archives: ${s['missingArchives']}  ')
    ..writeln(
      'Failed archives: ${(s['failedArchives'] as Map).keys.toList()}  ',
    )
    ..writeln('Unmounted archives: ${s['unmountedArchives']}')
    ..writeln();
  void table(String title, String key) {
    b
      ..writeln('## $title')
      ..writeln()
      ..writeln('| key | count | winners | MB |')
      ..writeln('|---|---:|---:|---:|');
    final m = (s[key] as Map).cast<String, Map>();
    final rows = m.entries.toList()
      ..sort(
        (a, b) => (b.value['count'] as int).compareTo(a.value['count'] as int),
      );
    for (final e in rows) {
      b.writeln(
        '| ${e.key} | ${e.value['count']} | ${e.value['winners']} | '
        '${((e.value['bytes'] as int) / 1e6).toStringAsFixed(1)} |',
      );
    }
    b.writeln();
  }

  table('By extension', 'byExt');
  table('By content kind', 'byKind');
  table('By root class', 'byRootClass');
  final unresolved = s['unresolvedTypes'] as Map;
  final errors = s['errors'] as List;
  final shadowing = s['shadowing'] as Map;
  b
    ..writeln('## Symbols')
    ..writeln()
    ..writeln(
      '${(s['typeVersions'] as Map).length} types seen, '
      '${unresolved.length} unresolved hashes.',
    )
    ..writeln()
    ..writeln('## Shadowing')
    ..writeln()
    ..writeln(
      '${shadowing['namesWithCopies']} names have several copies; '
      '${shadowing['namesWhereSizesDiffer']} of them differ in size.',
    )
    ..writeln()
    ..writeln('## Errors (${errors.length})')
    ..writeln();
  for (final e in errors.take(200)) {
    b.writeln('- $e');
  }
  return b.toString();
}
