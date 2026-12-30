import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import '../mcsm_paths.dart' show mcsmRepo;
import 'release.dart';

/// The compilers of the engine that Lectern runs on and the kernel file of its
/// libraries, for mods that are programs of their own.
///
/// A release has them in `tools/bin/`. A checkout takes them from the engine's
/// folder that `PRISMARINE_IMPELLERC` is in or that prismarine recorded for
/// the player.
final class EngineTools {
  EngineTools._(this.folder);

  /// The tools in [folder], for a test.
  EngineTools.at(this.folder);

  final String folder;

  /// Finds the folder, or returns null without one.
  static EngineTools? find() {
    if (McsmRelease.current case final release?) {
      return EngineTools._('${release.tools}/bin');
    }
    final env = Platform.environment['PRISMARINE_IMPELLERC'];
    if (env != null && File(env).existsSync()) {
      return EngineTools._(File(env).parent.path);
    }
    if (mcsmRepo() case final repo?) {
      final f = File(
        '$repo/apps/mcsm_player/.dart_tool/prismarine/engine.json',
      );
      if (f.existsSync()) {
        final engine = jsonDecode(f.readAsStringSync()) as Map;
        if (engine['impellerc'] case final String imp
            when File(imp).existsSync()) {
          return EngineTools._(File(imp).parent.path);
        }
      }
    }
    return null;
  }

  /// The CPU of the running program, `x64` or `arm64`.
  static final cpu = switch (Abi.current()) {
    Abi.macosX64 || Abi.linuxX64 || Abi.windowsX64 => 'x64',
    _ => 'arm64',
  };

  File? _first(List<String> names) => names
      .map((name) => File('$folder/$name'))
      .where((f) => f.existsSync())
      .firstOrNull;

  /// The compiler from a kernel file to a library of this computer.
  File? get genSnapshot => _first([
    'gen_snapshot_$cpu',
    'universal/gen_snapshot_$cpu',
    Platform.isWindows ? 'gen_snapshot.exe' : 'gen_snapshot',
  ]);

  /// The compilers of [folder] by their CPU. A release for macOS has two.
  Map<String, File> get compilers {
    final both = {
      for (final cpu in const ['arm64', 'x64'])
        cpu: ?_first(['gen_snapshot_$cpu']),
    };
    return both.isNotEmpty ? both : {cpu: ?genSnapshot};
  }

  /// The kernel file of the libraries of Dart and Flutter.
  File? get platform => _first([
    'platform_strong.dill',
    'flutter_patched_sdk/platform_strong.dill',
  ]);

  /// The compiler of shaders.
  File? get impellerc =>
      _first([Platform.isWindows ? 'impellerc.exe' : 'impellerc']);
}
