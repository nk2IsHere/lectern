// Runs a lint of the pinned prismarine checkout on this repository with the
// settings in tools/lint/config.yaml, or one of this repository's own lints
// in tools/lint/. Run it from the repository root after dart pub get. Usage
// --help.
import 'dart:io';
import 'dart:isolate';

const lints = [
  'alloc',
  'game_names',
  'analyze',
  'check_links',
  'code_shape',
  'docs_index',
  'null_flag',
  'privacy_check',
  'same_code',
];

/// This repository's own lints, files of tools/lint/.
const _own = {'game_names', 'null_flag'};

const usage = '''
dart tools/lint/lint.dart <lint> [<args>…]

Runs <lint> of the prismarine checkout that the package config resolves, with
this repository's tools/lint/config.yaml. The arguments go to the lint.
The lints are alloc, analyze, check_links, code_shape, docs_index,
privacy_check and same_code. game_names and null_flag are this repository's own,
in tools/lint/. `dart tools/lint/lint.dart <lint> --help` prints the usage of a
lint.''';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == '--help' || args.first == '-h') {
    stdout.writeln(usage);
    exit(args.isEmpty ? 64 : 0);
  }
  final lint = args.first;
  if (!lints.contains(lint)) {
    stderr.writeln('lint: no lint "$lint". The lints are ${lints.join(', ')}.');
    exit(64);
  }
  final root = File.fromUri(Platform.script).parent.parent.parent.path;
  if (_own.contains(lint)) {
    final p = await Process.start(
      Platform.resolvedExecutable,
      ['$root/tools/lint/$lint.dart', ...args.skip(1)],
      workingDirectory: root,
      mode: ProcessStartMode.inheritStdio,
    );
    exit(await p.exitCode);
  }
  final packages = await Isolate.packageConfig;
  final lib = await Isolate.resolvePackageUri(
    Uri.parse('package:prismarine_lint/'),
  );
  if (packages == null || lib == null) {
    stderr.writeln(
      'lint: prismarine_lint is not resolved. Run dart pub get at the '
      'repository root.',
    );
    exit(2);
  }
  final script = File.fromUri(lib.resolve('../$lint.dart'));
  if (!script.existsSync()) {
    stderr.writeln(
      'lint: the prismarine checkout has no ${script.path}. Check the pin '
      'with dart tools/pin.dart check.',
    );
    exit(2);
  }
  final p = await Process.start(
    Platform.resolvedExecutable,
    ['--packages=${packages.toFilePath()}', script.path, ...args.skip(1)],
    environment: {'PRISMARINE_LINT_CONFIG': '$root/tools/lint/config.yaml'},
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await p.exitCode);
}
