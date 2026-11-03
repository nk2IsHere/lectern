import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'metal_check.dart';
import 'shader_bundle_split.dart';

/// The backends a slice carries, and the directory each goes to: S2 needs
/// Metal or Vulkan.
const s2BundleBackends = {'metal_desktop': 'metal', 'vulkan': 'vulkan'};

/// impellerc's arguments for S2: MSL 2.3, for invariant positions and
/// gl_Layer (the patched engine's impellerc).
const s2ImpellercArgs = ['--metal-version=2.3'];

/// How impellerc compiles each S2 entry. Metal preserves invariant
/// positions: the exe's main pass tests depth for equality with a depth
/// pass drawn by other vertex shaders. Safe math and Vulkan's float controls
/// stay off and spirv-opt on: on the oracle's frames neither changes a pixel
/// on Vulkan nor costs measurable time on either backend, and fast math
/// moves at most a level on a few pixels (formats/s2/shaders.md "Backend
/// settings"); spirv-opt also shrinks the SPIR-V by about a third.
const s2EntryOptions = {
  'metal_preserve_invariance': true,
  'metal_safe_math': false,
  'spirv_optimize': true,
};

/// One shader-bundle entry for an S2 translation of [stage] (`vert`,
/// `frag`, `comp`, or `vertex`/`fragment`/`compute`) in [file].
Map<String, Object> s2BundleEntry(String file, String stage) => {
  'type': switch (stage) {
    'vert' || 'vertex' => 'vertex',
    'comp' || 'compute' => 'compute',
    _ => 'fragment',
  },
  'file': file,
  'targets': s2BundleBackends.keys.toList(),
  ...s2EntryOptions,
};

/// Where engine builds live under the data root ([findS2Impellerc]).
List<String> engineRoots(String data) => [
  '$data/engine/flutter/engine/src',
  for (final t in [
    'macos-arm64',
    'macos-x64',
    'linux-x64',
    'linux-arm64',
    'windows-x64',
    'windows-arm64',
  ])
    '$data/engine/$t/src',
];

/// The patched engine's impellerc, which S2's shaders need (per-block
/// uniform limits, storage resources, per-entry backends; the SDK's refuses
/// them): `$MCSM_IMPELLERC`, else the newest engine build under
/// [engineRoots] (`<root>/out/<build>/impellerc`), as tools/toolchain/env.sh
/// finds it.
String? findS2Impellerc({List<String> engineRoots = const []}) {
  final env = Platform.environment['MCSM_IMPELLERC'];
  if (env != null && File(env).existsSync()) return env;
  File? best;
  for (final root in engineRoots) {
    final out = Directory('$root/out');
    if (!out.existsSync()) continue;
    for (final build in out.listSync().whereType<Directory>()) {
      final f = File('${build.path}/impellerc');
      if (f.existsSync() &&
          (best == null ||
              f.lastModifiedSync().isAfter(best.lastModifiedSync()))) {
        best = f;
      }
    }
  }
  return best?.path;
}

/// What [buildS2ShaderBundle] built.
class ShaderBundleReport {
  ShaderBundleReport(this.bundled, this.failed, this.bytes);
  final int bundled;

  /// Shader id → impellerc's message.
  final Map<String, String> failed;

  /// Bytes on disk per backend directory.
  final Map<String, int> bytes;
}

/// Builds the slice's shader bundles from `shaders/glsl/` with impellerc
/// and records per shader where it went in `shaders/build.json`.
///
/// Each distinct translation is bundled once, as `g<hash>`, in shards of
/// [shard] entries ([jobs] impellerc runs at a time); each shard is split
/// into one gzip-compressed bundle per backend,
/// `bundle/<metal|vulkan>/<k>.shaderbundle.gz`, as a player opens only its
/// own. The GLSL is removed after (`mcsm shaders find` regenerates it).
/// A failing shard is retried entry by entry; entries name their backends
/// ("targets"), so GL is not compiled. On macOS each entry's MSL is also
/// compiled with Apple's compiler, as the engine compiles it at run time; a
/// shader whose MSL does not compile records `metalError`.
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
  final entries = <String, (String, String)>{}; // entry → (file, stage)
  final entryOf = <String, String>{};
  for (final MapEntry(key: id, value: s) in shaders.entries) {
    if (s['glsl'] == null) {
      status[id] = {'state': 'untranslated', 'error': s['error']};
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
      for (final e in ids) e: s2BundleEntry(entries[e]!.$1, entries[e]!.$2),
    };
    final r = await Process.run(impellerc, [
      '--sl=$file',
      '--shader-bundle=${jsonEncode(spec)}',
      ...s2ImpellercArgs,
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

  final metal = MetalCompiler.find();
  final metalErrors = <String, String>{};

  Future<void> split(String full, int k, List<String> ids) async {
    final bytes = File(full).readAsBytesSync();
    // The engine compiles the MSL at run time; Apple's compiler checks it.
    if (metal != null) {
      for (final MapEntry(key: e, value: msl) in metalSources(bytes).entries) {
        final err = await metal.check(msl, '${out.path}/$k.metal');
        if (err != null) metalErrors[e] = err;
      }
      final m = File('${out.path}/$k.metal');
      if (m.existsSync()) m.deleteSync();
    }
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
        await split(full, k, ids);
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
        await split(full, k, good);
      }
    }
  }

  await Future.wait([for (var j = 0; j < jobs; j++) worker()]);
  for (final MapEntry(key: id, value: e) in entryOf.entries) {
    final k = shardOf[e];
    status[id] = k != null
        ? {
            'state': 'bundled',
            'entry': e,
            'shard': k,
            if (metalErrors[e] case final String m) 'metalError': m,
          }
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
      'options': s2EntryOptions,
      'metalChecked': metal != null,
      'metalErrors': metalErrors.length,
      'shards': groups.length,
      'entries': todo.length,
      'bundled': bundled,
      'failed': failedIds.length,
      'bytes': bytes,
      'shaders': Map.fromEntries(
        status.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
      ),
    }),
  );
  return ShaderBundleReport(bundled, failedIds, bytes);
}
