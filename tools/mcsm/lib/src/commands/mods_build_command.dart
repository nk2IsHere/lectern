import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_look/unread_blocks.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_programs/compile.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../mods/program_notices.dart';

/// `mods build <folder>`: makes the files of a compiled mod from its Dart
/// code and its shaders.
class ModsBuildCommand extends Command<int> {
  ModsBuildCommand(this.out) {
    argParser
      ..addOption(
        'dart',
        help:
            'The folder of the Dart SDK (default: the one of `dart` on the '
            'path). Its version must be the one of Lectern.',
      )
      ..addOption(
        'to',
        help: 'The folder for the made files (default: the folder of the mod).',
      )
      ..addOption(
        'library',
        help:
            'Also compile the program for this computer into programs/ of '
            'this folder, as the build of a release does.',
      )
      ..addMultiOption(
        'compiler',
        help:
            'A CPU with its gen_snapshot to compile with for --library, such '
            'as arm64=<file>, one for each CPU of a macOS app (default: the '
            'one for this computer).',
      );
  }

  final StringSink out;

  @override
  final name = 'build';
  @override
  final description =
      'Build a compiled mod: program.dill from program/lib/main.dart, '
      'shaders/ from program/shaders/ and $programNoticesFile with the '
      'licences of the code in it. Lectern compiles program.dill for the '
      'computer that it runs on.';
  @override
  String get invocation => 'mcsm mods build <folder>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the folder of one mod.');
    final mod = Directory(rest.single).absolute.path;
    final to = argResults!.option('to') ?? mod;
    try {
      final tools = ModTools.of();
      final kernel = await buildModProgram(
        mod,
        to,
        tools,
        dartSdk: argResults!.option('dart'),
        without: (package) => out.writeln(
          'warning: The package $package has no licence file. Ask its author '
          'before you share the mod.',
        ),
      );
      out.writeln('${kernel.path}: ${kernel.lengthSync()} bytes');
      final shaders = await buildModShaders(mod, to, tools);
      if (shaders > 0) out.writeln('$to/shaders: $shaders programs');
      if (argResults!.option('library') case final folder?) {
        for (final MapEntry(key: cpu, value: compiler) in _compilersOf(
          tools,
        ).entries) {
          final library = await shipProgram(kernel, folder, cpu, compiler);
          out.writeln('${library.path}: ${library.lengthSync()} bytes');
        }
      }
      return 0;
    } on CompileException catch (e) {
      out.writeln('error: $e');
      return 1;
    }
  }

  /// The compilers of `--compiler` by their CPU.
  Map<String, File> _compilersOf(ModTools tools) {
    final given = argResults!.multiOption('compiler');
    if (given.isEmpty) return {EngineTools.cpu: tools.genSnapshot};
    final out = <String, File>{};
    for (final g in given) {
      final at = g.indexOf('=');
      if (at < 1) usageException('--compiler wants <cpu>=<file>, not $g.');
      out[g.substring(0, at)] = File(g.substring(at + 1));
    }
    return out;
  }
}

/// Compiles [kernel] with [compiler] to its place in the resources [root] of a
/// release ([ShippedPrograms.of]).
Future<File> shipProgram(
  File kernel,
  String root,
  String cpu,
  File compiler,
) async {
  final work = Directory.systemTemp.createTempSync('mods_build');
  try {
    final made = await ProgramCompiler(
      genSnapshot: compiler,
      cache: work,
      forThisComputer: cpu == EngineTools.cpu,
    ).compile(kernel);
    final to = ShippedPrograms.of(root, kernel, cpu: cpu);
    to.parent.createSync(recursive: true);
    // macOS ends a process that loads a library written over an older one.
    if (to.existsSync()) to.deleteSync();
    return made.copySync(to.path);
  } finally {
    work.deleteSync(recursive: true);
  }
}

/// `mods shipped`: checks the libraries of the release that holds this tool.
class ModsShippedCommand extends Command<int> {
  ModsShippedCommand(this.out);

  final StringSink out;

  @override
  final name = 'shipped';
  @override
  final description =
      'Check that this release has a library for each of its compiled mods and '
      'each of its CPUs, made by a compiler of the same version.';

  @override
  int run() {
    final release = McsmRelease.current;
    if (release == null) {
      out.writeln('error: This mcsm is in no release.');
      return 1;
    }
    final problems = ShippedPrograms.problems(
      release.resources,
      EngineTools.at('${release.tools}/bin'),
    );
    for (final p in problems) {
      out.writeln('error: $p');
    }
    if (problems.isEmpty) out.writeln('mods shipped: ok');
    return problems.isEmpty ? 0 : 1;
  }
}

/// The engine's files that the build of a mod needs.
final class ModTools {
  ModTools(this.platform, this.genSnapshot, this.impellerc);

  /// Takes the files of [engine], those of the running release or checkout by
  /// default. Throws a [CompileException] when one is missing.
  factory ModTools.of([EngineTools? engine]) {
    final from = engine ?? EngineTools.find();
    if (from == null) {
      throw CompileException(
        'No engine was found. Set PRISMARINE_IMPELLERC to its impellerc.',
      );
    }
    File need(File? file, String name) =>
        file ?? (throw CompileException('${from.folder} has no $name.'));
    return ModTools(
      need(from.platform, 'platform_strong.dill'),
      need(from.genSnapshot, 'gen_snapshot'),
      need(from.impellerc, 'impellerc'),
    );
  }

  /// The kernel file of the libraries of Dart and Flutter.
  final File platform;
  final File genSnapshot, impellerc;
}

/// Builds `program.dill` in [to] from the program of the mod in [mod], and the
/// file with the licences of the code in it. [without] gets each package that
/// has no licence file.
Future<File> buildModProgram(
  String mod,
  String to,
  ModTools tools, {
  String? dartSdk,
  void Function(String package)? without,
}) async {
  final source = File('$mod/program/lib/main.dart');
  if (!source.existsSync()) {
    throw CompileException(
      '${source.path} is missing. A compiled mod starts there.',
    );
  }
  final sdk = Directory(dartSdk ?? _sdkOnPath());
  final version = File('${sdk.path}/version');
  final has = version.existsSync() ? version.readAsStringSync().trim() : '';
  final wanted = Platform.version.split(' ').first;
  if (has != wanted) {
    throw CompileException(
      'Lectern has Dart $wanted and ${sdk.path} is Dart '
      '${has.isEmpty ? 'of an unknown version' : has}. Give the folder of '
      'Dart $wanted with --dart.',
    );
  }
  final kernel = File('$to/program.dill');
  final packages = await _packages('$mod/program', sdk);
  await buildProgramKernel(
    source: source,
    kernel: kernel,
    dartSdk: sdk,
    platform: tools.platform,
    packages: packages,
  );
  writeProgramNotices(
    kernel,
    packages: packages,
    own: '$mod/program',
    dartSdk: sdk,
    to: to,
  ).forEach(without ?? (_) {});
  return kernel;
}

String _sdkOnPath() {
  final windows = Platform.isWindows;
  // On Windows the dart of a Flutter SDK is a batch file.
  final names = windows ? const ['dart.exe', 'dart.bat'] : const ['dart'];
  for (final dir in (Platform.environment['PATH'] ?? '').split(
    windows ? ';' : ':',
  )) {
    if (dir.isEmpty) continue;
    for (final name in names) {
      final dart = File('$dir/$name');
      if (!dart.existsSync()) continue;
      final bin = File(dart.resolveSymbolicLinksSync()).parent.path;
      // The dart of a Flutter SDK is a script beside its Dart SDK.
      for (final sdk in [File(bin).parent.path, '$bin/cache/dart-sdk']) {
        if (File('$sdk/version').existsSync() &&
            Directory('$sdk/bin/snapshots').existsSync()) {
          return sdk;
        }
      }
    }
  }
  throw CompileException('No Dart SDK is on the path. Give one with --dart.');
}

/// The package configuration of [program], which `dart pub get` writes into
/// its folder or into the one of its workspace.
Future<File> _packages(String program, Directory sdk) async {
  File? find() {
    for (var dir = Directory(program); ; dir = dir.parent) {
      final f = File('${dir.path}/.dart_tool/package_config.json');
      if (f.existsSync()) return f;
      if (dir.parent.path == dir.path) return null;
    }
  }

  if (find() case final f?) return f;
  final exe = Platform.isWindows ? 'dart.exe' : 'dart';
  final r = await Process.run('${sdk.path}/bin/$exe', [
    'pub',
    'get',
  ], workingDirectory: program);
  return find() ??
      (throw CompileException(
        '`dart pub get` failed in $program.\n${r.stdout}${r.stderr}',
      ));
}

/// Builds the shaders of the mod in [mod], the folder `program/shaders`, into
/// `shaders/` of [to] for Metal and Vulkan. Returns their count.
///
/// They can include the files of the packages that `includes` of `program` in
/// the mod's `metadata.yml` lists, by their paths in `shaders/programs/`.
Future<int> buildModShaders(String mod, String to, ModTools tools) async {
  final source = Directory('$mod/program/shaders');
  if (!source.existsSync()) return 0;
  final includes = switch (SliceOverlays.metadataOf(mod)?['program']) {
    {'includes': final List<Object?> names} => [for (final n in names) '$n'],
    _ => const <String>[],
  };
  final count = await buildShaders(source, to, tools, [
    if (includes.isNotEmpty)
      ...await _shadersOf(
        includes,
        await _packages('$mod/program', Directory(_sdkOnPath())),
      ),
  ]);
  final unread = unreadUniformBlocks(Directory('$to/shaders/bundle/vulkan'));
  if (unread.isNotEmpty) {
    throw CompileException(
      'The shaders ${unread.join(', ')} declare a uniform block that they do '
      'not read, which crashes a draw on NVIDIA. Put each include behind the '
      'feature that reads it.',
    );
  }
  return count;
}

/// The folders `shaders/programs` of the packages [names] in the package
/// configuration [packages].
Future<List<Directory>> _shadersOf(List<String> names, File packages) async {
  final config = jsonDecode(await packages.readAsString()) as Map;
  final roots = {
    for (final p in (config['packages'] as List).cast<Map>())
      p['name']: packages.absolute.uri.resolve('${p['rootUri']}/'),
  };
  return [
    for (final n in names)
      if (roots[n]?.resolve('shaders/programs') case final at?
          when Directory.fromUri(at).existsSync())
        Directory.fromUri(at)
      else
        throw CompileException(
          'The program has no package $n with a folder shaders/programs.',
        ),
  ];
}

/// Copies the files in the `bodies` folders of [from] into the tree [to].
void _copyBodies(Directory from, String to) {
  for (final f in from.listSync(recursive: true).whereType<File>()) {
    final path = slashed(f.path).substring(slashed(from.path).length + 1);
    if (!path.split('/').contains('bodies')) continue;
    final target = File('$to/$path');
    if (target.existsSync()) {
      throw CompileException('Two packages have the shader file $path.');
    }
    target.parent.createSync(recursive: true);
    f.copySync(target.path);
  }
}

/// Builds the shaders in [source], which can include those of [includes], into
/// `shaders/` of [to] for Metal and Vulkan. Returns their count.
Future<int> buildShaders(
  Directory source,
  String to,
  ModTools tools, [
  List<Directory> includes = const [],
]) async {
  final target = Directory('$to/shaders');
  if (target.existsSync()) target.deleteSync(recursive: true);
  final work = Directory('$to/shaders/.work');
  try {
    final forms = writeProgramForms(source.path, '${work.path}/programs');
    for (final from in includes) {
      _copyBodies(from, '${work.path}/programs');
    }
    // The records come from the forms before the build moves them.
    final records = programRecords(
      '${work.path}/programs',
      forms: forms,
      backends: const ['metal_desktop', 'vulkan'],
    );
    final report = await buildShaderBundles(
      work.path,
      const ShaderBundleSettings(
        backends: {'metal_desktop': 'metal', 'vulkan': 'vulkan'},
        impellercArgs: ['--metal-version=2.3'],
      ),
      impellerc: tools.impellerc.path,
    );
    if (report.failed.isNotEmpty) {
      throw CompileException(
        [
          for (final MapEntry(:key, :value) in report.failed.entries)
            '$key does not compile.\n$value',
        ].join('\n'),
      );
    }
    renameFolder('${work.path}/bundle', '${target.path}/bundle');
    File(
      '${target.path}/records.json',
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(records));
    return report.bundled;
  } finally {
    if (work.existsSync()) work.deleteSync(recursive: true);
  }
}
