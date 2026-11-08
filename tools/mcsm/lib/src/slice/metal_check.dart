import 'dart:io';
import 'dart:typed_data';

import 'shader_bundle_split.dart';

/// Apple's Metal compiler, to check that a bundle's MSL compiles: impellerc
/// only writes the source, which the engine compiles at run time (as
/// newLibraryWithSource does, at MSL 2.3 with invariance preserved).
class MetalCompiler {
  MetalCompiler._(this.metal, this.sdk);
  final String metal;
  final String sdk;

  /// The compiler xcrun names, or null off macOS or without the toolchain.
  static MetalCompiler? find() {
    if (!Platform.isMacOS) return null;
    final m = Process.runSync('xcrun', ['-sdk', 'macosx', '-f', 'metal']);
    final s = Process.runSync('xcrun', ['-sdk', 'macosx', '--show-sdk-path']);
    if (m.exitCode != 0 || s.exitCode != 0) return null;
    return MetalCompiler._(
      (m.stdout as String).trim(),
      (s.stdout as String).trim(),
    );
  }

  /// Compiles [msl] (written to [file]); null when it compiles, else the
  /// compiler's first error.
  Future<String?> check(Uint8List msl, String file) async {
    File(file).writeAsBytesSync(msl);
    final r = await Process.run(metal, [
      '-isysroot',
      sdk,
      '-std=macos-metal2.3',
      '-fpreserve-invariance',
      '-w',
      '-c',
      file,
      '-o',
      '/dev/null',
    ]);
    if (r.exitCode == 0) return null;
    final err = '${r.stderr}'
        .split('\n')
        .firstWhere((l) => l.contains('error'), orElse: () => 'metal exit');
    return err.replaceFirst(file, '').trim();
  }
}

/// The uniform blocks [msl] really binds: `constant Name& x [[buffer(n)]]`.
List<String> metalBoundBlocks(Uint8List msl) {
  final text = String.fromCharCodes(msl);
  final found = {
    for (final m in RegExp(
      r'constant (\w+)&\s+\w+\s*\[\[buffer\(',
    ).allMatches(text))
      m[1]!,
  };
  return found.toList()..sort();
}

/// Each entry's `metal_desktop` source in an impellerc bundle.
Map<String, Uint8List> metalSources(Uint8List bundle) {
  final out = <String, Uint8List>{};
  final d = decodeShaderBundle(bundle) as List;
  for (final shader in (d[0] as List).cast<List?>()) {
    final mtl = shader?[shaderBundleBackends['metal_desktop']!] as List?;
    if (shader == null || mtl == null || mtl[5] == null) continue;
    out[String.fromCharCodes((shader[0] as List).cast<int>())] =
        Uint8List.fromList((mtl[5] as List).cast<int>());
  }
  return out;
}
