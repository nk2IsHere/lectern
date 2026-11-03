import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'shader_bundle_split.dart';

/// impellerc's cap on uniform data per shader in today's engine (S2d spec
/// R4); a shader over it waits for L0.
const _uniformCap = 6208;

/// The backends a slice carries, and the directory each goes to: S2 needs
/// Metal or Vulkan (owner decision 2).
const s2BundleBackends = {'metal_desktop': 'metal', 'vulkan': 'vulkan'};

/// impellerc: `$IMPELLERC`, else the engine cache of `$MCSM_FLUTTER` (S2d
/// spec, owner decision 5), else [fallbackFlutter]'s.
String? findImpellerc({String? fallbackFlutter}) {
  final env = Platform.environment;
  if (env['IMPELLERC'] case final p? when File(p).existsSync()) return p;
  final host = Platform.isMacOS
      ? 'darwin-x64'
      : Platform.isLinux
      ? 'linux-x64'
      : 'windows-x64';
  for (final flutter in [env['MCSM_FLUTTER'], fallbackFlutter]) {
    if (flutter == null) continue;
    final p = '$flutter/bin/cache/artifacts/engine/$host/impellerc';
    if (File(p).existsSync()) return p;
  }
  return null;
}

/// What [buildS2ShaderBundle] built.
class ShaderBundleReport {
  ShaderBundleReport(this.bundled, this.blocked, this.failed, this.bytes);
  final int bundled;

  /// Shaders waiting for an engine feature (L0), by feature.
  final Map<String, int> blocked;

  /// Shader id → impellerc's message.
  final Map<String, String> failed;

  /// Bytes on disk per backend directory.
  final Map<String, int> bytes;
}

/// Builds the slice's shader bundles from `shaders/glsl/` with impellerc
/// and records per shader where it went in `shaders/build.json`.
///
/// Each distinct translation is bundled once, under `g<hash>` (shaders whose
/// DXBC differ only outside the code translate alike). impellerc runs on
/// shards of [shard] entries, [jobs] at a time; each shard's bundle is split
/// into one bundle per backend, `bundle/<metal|vulkan>/<k>.shaderbundle.gz`,
/// gzip-compressed: a player opens only its own backend's, as it would pick
/// that backend out of the whole bundle. The GLSL is removed after (`mcsm
/// shaders find` regenerates any of it from the packs).
///
/// A shader whose uniform data passes impellerc's cap waits for L0 and is
/// left out; a shard that fails is retried entry by entry, so one bad
/// shader costs only itself. GLES is compiled at language 3.20 because
/// impellerc's bundles always carry it, and dropped with the split.
Future<ShaderBundleReport> buildS2ShaderBundle(
  String sliceDir, {
  required String impellerc,
  int jobs = 4,
  int shard = 200,
}) async {
  final root = '$sliceDir/shaders';
  final manifest =
      jsonDecode(File('$root/programs.json').readAsStringSync())
          as Map<String, Object?>;
  final shaders = (manifest['shaders'] as Map)
      .cast<String, Map<String, Object?>>();
  final status = <String, Map<String, Object?>>{};
  final blocked = <String, int>{};
  final entries = <String, (String, String)>{}; // entry → (file, stage)
  final entryOf = <String, String>{};
  for (final MapEntry(key: id, value: s) in shaders.entries) {
    if (s['glsl'] == null) {
      status[id] = {'state': 'untranslated', 'error': s['error']};
      continue;
    }
    if ((s['uniformBytes'] as int? ?? 0) > _uniformCap) {
      final need = 'uniform data over $_uniformCap bytes';
      blocked[need] = (blocked[need] ?? 0) + 1;
      status[id] = {'state': 'waits for L0', 'need': need};
      continue;
    }
    final file = '$root/${s['glsl']}';
    final e =
        'g${sha1.convert(File(file).readAsBytesSync()).toString().substring(0, 16)}';
    entries.putIfAbsent(e, () => (file, s['stage'] as String));
    entryOf[id] = e;
  }
  final todo = entries.keys.toList()..sort();
  final out = Directory('$root/bundle');
  if (out.existsSync()) out.deleteSync(recursive: true);
  for (final d in s2BundleBackends.values) {
    Directory('${out.path}/$d').createSync(recursive: true);
  }
  final failed = <String, String>{};
  final shardOf = <String, int>{};
  final groups = [
    for (var i = 0; i < todo.length; i += shard)
      todo.sublist(i, (i + shard).clamp(0, todo.length)),
  ];
  var next = 0;

  Future<String?> build(List<String> ids, String file) async {
    final spec = {
      for (final e in ids)
        e: {
          'type': switch (entries[e]!.$2) {
            'vertex' => 'vertex',
            'compute' => 'compute',
            _ => 'fragment',
          },
          'file': entries[e]!.$1,
        },
    };
    final r = await Process.run(impellerc, [
      '--sl=$file',
      '--shader-bundle=${jsonEncode(spec)}',
      '--gles-language-version=320',
    ]);
    if (r.exitCode == 0) return null;
    final msg = '${r.stdout}\n${r.stderr}'
        .split('\n')
        .where(
          (l) =>
              l.trim().isNotEmpty &&
              !l.startsWith('Frame ') &&
              !l.contains('backtrace'),
        )
        .take(3)
        .join(' | ');
    return msg.isEmpty ? 'impellerc exit ${r.exitCode}' : msg;
  }

  void split(String full, int k, List<String> ids) {
    final bytes = File(full).readAsBytesSync();
    for (final MapEntry(key: backend, value: d) in s2BundleBackends.entries) {
      final one = keepShaderBundleBackends(bytes, {backend});
      File(
        '${out.path}/$d/$k.shaderbundle.gz',
      ).writeAsBytesSync(gzip.encode(one));
    }
    File(full).deleteSync();
    for (final e in ids) {
      shardOf[e] = k;
    }
  }

  Future<void> worker() async {
    while (next < groups.length) {
      final k = next++;
      final ids = groups[k];
      final full = '${out.path}/$k.shaderbundle';
      if (await build(ids, full) == null) {
        split(full, k, ids);
        continue;
      }
      // Find the entries that fail, then bundle the rest of the shard.
      final good = <String>[];
      for (final e in ids) {
        final one = await build([e], '${out.path}/$k.probe.shaderbundle');
        if (one == null) {
          good.add(e);
        } else {
          failed[e] = one;
        }
      }
      final probe = File('${out.path}/$k.probe.shaderbundle');
      if (probe.existsSync()) probe.deleteSync();
      if (good.isNotEmpty && await build(good, full) == null) {
        split(full, k, good);
      }
    }
  }

  await Future.wait([for (var j = 0; j < jobs; j++) worker()]);
  for (final MapEntry(key: id, value: e) in entryOf.entries) {
    final k = shardOf[e];
    status[id] = k != null
        ? {'state': 'bundled', 'entry': e, 'shard': k}
        : {
            'state': 'failed',
            'entry': e,
            'error': failed[e] ?? 'its shard failed',
          };
  }
  final glsl = Directory('$root/glsl');
  if (glsl.existsSync()) glsl.deleteSync(recursive: true);
  final bytes = {
    for (final d in s2BundleBackends.values)
      d: Directory(
        '${out.path}/$d',
      ).listSync().whereType<File>().fold(0, (s, f) => s + f.lengthSync()),
  };
  final bundled = status.values.where((s) => s['state'] == 'bundled').length;
  final failedIds = {
    for (final MapEntry(key: id, value: s) in status.entries)
      if (s['state'] == 'failed') id: s['error'] as String,
  };
  File('$root/build.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'impellerc': impellerc,
      'backends': s2BundleBackends,
      'shards': groups.length,
      'entries': todo.length,
      'bundled': bundled,
      'blocked': blocked,
      'failed': failedIds.length,
      'bytes': bytes,
      'shaders': Map.fromEntries(
        status.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
      ),
    }),
  );
  return ShaderBundleReport(bundled, blocked, failedIds, bytes);
}
