// Runs a tool of prismarine's profiler from the pinned checkout. Run it from
// the repository root after dart pub get. Usage --help.
import 'dart:io';
import 'dart:isolate';

const tools = [
  'alloc_flame',
  'alloc_sites',
  'heap_diff',
  'heap_owners',
  'heap_report',
  'heap_young',
  'observe',
  'profile',
];

const usage = '''
dart tools/profiler/profiler.dart <tool> [<args>…]
dart tools/profiler/profiler.dart --path <tool>

Runs <tool> of the prismarine checkout that the package config resolves. The
arguments go to the tool. The tools are alloc_flame, alloc_sites, heap_diff,
heap_owners, heap_report, heap_young, observe and profile. `--path <tool>` prints the path of the
Dart file of the tool for dart compile exe with --packages.
`dart tools/profiler/profiler.dart <tool> --help` prints the usage of a tool.
heap_owners gets --ours=mcsm,package:flutter_gpu unless the arguments give
--ours, which groups the heap by the libraries of mcsm and flutter_gpu.
Their descriptions are in prismarine's docs/areas/profiler.md.''';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == '--help' || args.first == '-h') {
    stdout.writeln(usage);
    exit(args.isEmpty ? 64 : 0);
  }
  final path = args.first == '--path';
  final rest = path ? args.skip(1).toList() : args;
  final tool = rest.isEmpty ? '' : rest.first;
  if (!tools.contains(tool)) {
    stderr.writeln(
      'profiler: no tool "$tool". The tools are ${tools.join(', ')}.',
    );
    exit(64);
  }
  final packages = await Isolate.packageConfig;
  final lib = await Isolate.resolvePackageUri(
    Uri.parse('package:prismarine_profiler/'),
  );
  if (packages == null || lib == null) {
    stderr.writeln(
      'profiler: prismarine_profiler is not resolved. Run dart pub get at '
      'the repository root.',
    );
    exit(2);
  }
  final script = File.fromUri(lib.resolve('../bin/$tool.dart'));
  if (!script.existsSync()) {
    stderr.writeln(
      'profiler: the prismarine checkout has no ${script.path}. Check the '
      'pin with dart tools/pin.dart check.',
    );
    exit(2);
  }
  if (path) {
    stdout.writeln(script.path);
    exit(0);
  }
  final toolArgs = [
    ...rest.skip(1),
    if (tool == 'heap_owners' && !rest.any((a) => a.startsWith('--ours=')))
      '--ours=mcsm,package:flutter_gpu',
  ];
  final p = await Process.start(
    Platform.resolvedExecutable,
    ['--packages=${packages.toFilePath()}', script.path, ...toolArgs],
    // observe starts profile.dart, which needs the same package config.
    environment: {'PRISMARINE_PROFILER_PACKAGES': packages.toFilePath()},
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await p.exitCode);
}
