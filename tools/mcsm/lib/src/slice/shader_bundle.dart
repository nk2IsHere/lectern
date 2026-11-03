import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// impellerc's cap on uniform data per shader in today's engine (S2d spec
/// R4); a shader over it waits for L0.
const _uniformCap = 6208;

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
  final int bytes;
}

/// Builds the slice's shader bundles from `shaders/glsl/` with impellerc,
/// in shards of [shard] shaders run [jobs] at a time
/// (`shaders/bundle/<k>.shaderbundle`), and records per shader where it
/// went in `shaders/build.json`.
///
/// A shader whose uniform data passes impellerc's cap waits for L0 and is
/// left out; a shard that fails is retried shader by shader, so one bad
/// shader costs only itself. GLES is compiled at language 3.20 because
/// impellerc's bundles always carry it; S2 itself needs Metal or Vulkan.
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
  final status = <String, Object?>{};
  final blocked = <String, int>{};
  final todo = <String>[];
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
    todo.add(id);
  }
  todo.sort();
  final out = Directory('$root/bundle');
  if (out.existsSync()) out.deleteSync(recursive: true);
  out.createSync(recursive: true);
  final failed = <String, String>{};
  final groups = [
    for (var i = 0; i < todo.length; i += shard)
      todo.sublist(i, (i + shard).clamp(0, todo.length)),
  ];
  var next = 0;
  final bundles = <String>[];

  Future<String?> build(List<String> ids, String file) async {
    final spec = {
      for (final id in ids)
        id: {
          'type': switch ((shaders[id]!['stage'])) {
            'vertex' => 'vertex',
            'compute' => 'compute',
            _ => 'fragment',
          },
          'file': '$root/${shaders[id]!['glsl']}',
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

  Future<void> worker() async {
    while (next < groups.length) {
      final k = next++;
      final ids = groups[k];
      final file = '${out.path}/$k.shaderbundle';
      final err = await build(ids, file);
      if (err == null) {
        bundles.add('bundle/$k.shaderbundle');
        for (final id in ids) {
          status[id] = {'state': 'bundled', 'bundle': 'bundle/$k.shaderbundle'};
        }
        continue;
      }
      // Find the shaders that fail, then bundle the rest of the shard.
      final good = <String>[];
      for (final id in ids) {
        final one = await build([id], '${out.path}/$k.probe.shaderbundle');
        if (one == null) {
          good.add(id);
        } else {
          failed[id] = one;
          status[id] = {'state': 'failed', 'error': one};
        }
      }
      File('${out.path}/$k.probe.shaderbundle').deleteIfExists();
      if (good.isNotEmpty && await build(good, file) == null) {
        bundles.add('bundle/$k.shaderbundle');
        for (final id in good) {
          status[id] = {'state': 'bundled', 'bundle': 'bundle/$k.shaderbundle'};
        }
      }
    }
  }

  await Future.wait([for (var j = 0; j < jobs; j++) worker()]);
  bundles.sort();
  final bytes = bundles.fold(0, (s, b) => s + File('$root/$b').lengthSync());
  final bundled = status.values
      .where((s) => (s as Map)['state'] == 'bundled')
      .length;
  File('$root/build.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'impellerc': impellerc,
      'bundles': bundles,
      'bundled': bundled,
      'blocked': blocked,
      'failed': failed.length,
      'bytes': bytes,
      'shaders': Map.fromEntries(
        status.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
      ),
    }),
  );
  return ShaderBundleReport(bundled, blocked, failed, bytes);
}

extension on File {
  void deleteIfExists() {
    if (existsSync()) deleteSync();
  }
}
