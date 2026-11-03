// Finds every T3MaterialData in every copy of every S2 archive (props,
// meshes, anything whose class table lists it), reads it, and proves its
// typed JSON mirror re-encodes byte for byte (docs/formats/s2/materials.md).
//
//   cd tools/mcsm && dart run ../../research/2026-11-03/s2a2/material_sweep.dart \
//       <s2 install> [--jobs=N] [--out=<stats.json>]
//
// A PropertySet value group is `u64 typeCrc, u32 count, count × (u64 key,
// value)`; the sweep scans each default section for T3MaterialData's type
// CRC and reads the group there, so it needs no mesh or prop reader.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:telltale/telltale.dart';

final _matCrc = crc64OfName('T3MaterialData');

Future<void> main(List<String> args) async {
  final dir = args.first;
  final jobs = int.parse(
    args
        .firstWhere((a) => a.startsWith('--jobs='), orElse: () => '=4')
        .split('=')[1],
  );
  final out = args
      .where((a) => a.startsWith('--out='))
      .map((a) => a.substring(6))
      .firstOrNull;
  final archives = GameInstall.open(dir).archivePaths();
  final results = <Map<String, Object?>>[];
  var next = 0;
  Future<void> worker() async {
    while (next < archives.length) {
      final p = archives[next++];
      results.add(await Isolate.run(() => _sweep(dir, p)));
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  final total = <String, int>{};
  final byExt = <String, List<int>>{};
  final failures = <String>[];
  final stats = <String, Map<String, int>>{};
  for (final r in results) {
    for (final e in (r['counts'] as Map).entries) {
      total[e.key as String] = (total[e.key] ?? 0) + (e.value as int);
    }
    for (final e in (r['byExt'] as Map).entries) {
      final v = (e.value as List).cast<int>();
      final t = byExt.putIfAbsent(e.key as String, () => [0, 0]);
      t[0] += v[0];
      t[1] += v[1];
    }
    failures.addAll((r['failures'] as List).cast<String>());
    for (final e in (r['stats'] as Map).entries) {
      final s = stats.putIfAbsent(e.key as String, () => {});
      for (final f in (e.value as Map).entries) {
        s[f.key as String] = (s[f.key] ?? 0) + (f.value as int);
      }
    }
  }
  print('totals: $total');
  print('by extension [files, instances]: $byExt');
  print('failures: ${failures.length}');
  failures.take(50).forEach((f) => print('  $f'));
  if (out != null) {
    File(out).writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'totals': total,
        'byExt': byExt,
        'failures': failures,
        'stats': stats,
      }),
    );
  }
}

Map<String, Object?> _sweep(String dir, String path) {
  final reg = MetaTypeRegistry.s2;
  final counts = <String, int>{
    'entries': 0,
    'filesListing': 0,
    'filesWithInstances': 0,
    'instances': 0,
    'roundTripped': 0,
  };
  final byExt = <String, List<int>>{};
  final failures = <String>[];
  final stats = <String, Map<String, int>>{};
  void stat(String what, Object key) {
    final m = stats.putIfAbsent(what, () => {});
    m['$key'] = (m['$key'] ?? 0) + 1;
  }

  final a = GameInstall.open(dir).openArchive(path);
  try {
    for (final e in a.entries) {
      counts['entries'] = counts['entries']! + 1;
      final src = a.open(e);
      if (e.size < 20) continue;
      final head = src.read(0, 4);
      if (String.fromCharCodes(head) != '6VSM') continue;
      final h = parseMetaHeader(src);
      if (!h.classes.any((c) => c.typeCrc == _matCrc)) continue;
      counts['filesListing'] = counts['filesListing']! + 1;
      final ext = e.name.split('.').last.toLowerCase();
      var def = src.read(h.headerSize, h.defaultSize);
      if (h.compressed[0]) {
        final c = openContainer(MemoryByteSource(def, name: e.name));
        def = c.read(0, c.length);
      }
      final versions = <String, int>{
        for (final c in h.classes)
          if (reg.typeNameOf(c.typeCrc) case final n?) n: c.versionCrc,
      };
      final bd = ByteData.sublistView(def);
      var found = 0;
      for (var i = 0; i + 20 <= def.length; i++) {
        if (bd.getUint64(i, Endian.little) != _matCrc) continue;
        final n = bd.getUint32(i + 8, Endian.little);
        var pos = i + 12;
        for (var k = 0; k < n; k++) {
          pos += 8; // property key
          final where = '${a.name.split('/').last}:${e.name}@${pos}';
          try {
            final r = MetaReader(
              def,
              reg,
              source: e.name,
              fileVersions: versions,
            )..pos = pos;
            final m = r.readClass('T3MaterialData');
            found++;
            final original = Uint8List.sublistView(def, pos, r.pos);
            final json = jsonDecode(jsonEncode(materialToJson(m)));
            final again = encodeMaterial(
              materialFromJson((json as Map).cast()),
              reg,
            );
            if (!_same(original, again)) {
              failures.add('$where: mirror re-encode differs');
            } else {
              counts['roundTripped'] = counts['roundTripped']! + 1;
            }
            _stats(m, stat);
            pos = r.pos;
          } on TelltaleFormatError catch (err) {
            failures.add('$where: ${err.message}');
            break;
          }
        }
        i = pos - 1;
      }
      counts['instances'] = counts['instances']! + found;
      if (found > 0) {
        counts['filesWithInstances'] = counts['filesWithInstances']! + 1;
      } else {
        failures.add('${e.name}: lists T3MaterialData, no instance found');
      }
      final t = byExt.putIfAbsent(ext, () => [0, 0]);
      t[0]++;
      t[1] += found;
    }
  } finally {
    a.close();
  }
  return {
    'counts': counts,
    'byExt': byExt,
    'failures': failures,
    'stats': stats,
  };
}

void _stats(MetaObject m, void Function(String, Object) stat) {
  stat('mVersion', m['mVersion']!);
  stat('mFlags', (m['mFlags'] as int).toRadixString(16));
  final compiled = (m.extra['compiled'] as List).cast<(int, MetaObject)>();
  stat('slots', compiled.map((c) => c.$1).join(','));
  for (final (slot, c) in compiled) {
    for (final f in [
      'mParameters',
      'mTextures',
      'mTransforms',
      'mNestedMaterials',
      'mPreShaders',
      'mStaticParameters',
      'mTextureParams',
      'mPasses',
    ]) {
      if ((c[f] as List).isNotEmpty) stat('nonEmpty', '$slot.$f');
    }
    stat(
      'preShaderBytes>0',
      (c['mPreShaderBuffer'] as MetaObject)['mDataSize'] != 0,
    );
    for (final p in (c['mPasses'] as List).cast<MetaObject>()) {
      stat('passType', p['mPassType']!);
    }
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
