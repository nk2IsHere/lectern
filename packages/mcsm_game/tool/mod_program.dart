/// Compiles the program of a mod for the tools here and prints the library.
/// `look_plans.dart --program=<library>` takes it, compiled with
/// `dart build cli`, as the Dart in `dart run` starts no libraries.
/// ```
/// dart run tool/mod_program.dart <mod folder> <output folder>
/// ```
library;

import 'dart:io';

import 'package:prismarine_programs/compile.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stdout.writeln('usage: mod_program.dart <mod folder> <output folder>');
    exit(2);
  }
  final [mod, out] = args;
  Directory(out).createSync(recursive: true);
  final kernel = File('$out/program.dill');
  await buildProgramKernel(
    source: File('$mod/program/lib/main.dart').absolute,
    kernel: kernel,
    dartSdk: DartSdk.directory,
    platform: DartSdk.platform,
    packages: File('../../.dart_tool/package_config.json').absolute,
    flutter: false,
  );
  final library = await ProgramCompiler(
    genSnapshot: DartSdk.genSnapshot,
    cache: Directory(out),
  ).compile(kernel);
  stdout.writeln(library.path);
}
