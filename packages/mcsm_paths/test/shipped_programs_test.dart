// The libraries of a release's compiled mods and the check of them.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

const _version = 'd4a9b37ad0c2346368d4f1f1a2c30adf';

void main() {
  late Directory work;
  late String root;
  late EngineTools tools;
  File write(String path, List<int> bytes) => File('${work.path}/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  void library(File kernel, String cpu, {String made = _version}) {
    final f = ShippedPrograms.of(root, kernel, cpu: cpu);
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync([
      0xf5, 0, 0xf5, 0xf5, 0xdc, 0xdc, ...List.filled(16, 0), //
      ...latin1.encode('${made}product no-asan $cpu macos'), 0, 7,
    ]);
  }

  late File kernel;
  setUp(() {
    work = Directory.systemTemp.createTempSync('shipped');
    root = '${work.path}/res';
    tools = EngineTools.at('${work.path}/bin');
    kernel = write('res/mods/hdr/program.dill', [1, 2, 3]);
    write('res/mods/ui/metadata.yml', []);
    for (final cpu in ['arm64', 'x64']) {
      write('bin/gen_snapshot_$cpu', latin1.encode('code$_version code'));
      library(kernel, cpu);
    }
  });
  tearDown(() => work.deleteSync(recursive: true));

  test('a signature of the compilers changes no name and no result', () {
    expect(ShippedPrograms.problems(root, tools), isEmpty);
    final before = ShippedPrograms.of(root, kernel).path;
    File(
      '${work.path}/bin/gen_snapshot_arm64',
    ).writeAsBytesSync(List.filled(9000, 5), mode: FileMode.append);
    expect(ShippedPrograms.of(root, kernel).path, before);
    expect(ShippedPrograms.problems(root, tools), isEmpty);
  });

  test('a missing library, another mod and a spare file are reported', () {
    ShippedPrograms.of(root, kernel, cpu: 'x64').deleteSync();
    expect(ShippedPrograms.problems(root, tools), [
      allOf(startsWith('hdr for x64'), contains('is missing')),
    ]);
    kernel.writeAsBytesSync([4]);
    final all = ShippedPrograms.problems(root, tools);
    expect(all.where((p) => p.contains('is missing')), hasLength(2));
    expect(all.where((p) => p.contains('belongs to no mod')), hasLength(1));
  });

  test('a library of another compiler or CPU is reported', () {
    library(kernel, 'arm64', made: _version.replaceAll('d', 'e'));
    expect(ShippedPrograms.problems(root, tools).single, contains('version'));
    final arm = ShippedPrograms.of(root, kernel, cpu: 'arm64');
    ShippedPrograms.of(root, kernel, cpu: 'x64').copySync(arm.path);
    expect(ShippedPrograms.problems(root, tools).single, contains('CPU'));
    arm.writeAsBytesSync([1]);
    expect(
      ShippedPrograms.problems(root, tools).single,
      contains('no library'),
    );
  });

  test('a release without a compiler is reported', () {
    Directory('${work.path}/bin').deleteSync(recursive: true);
    expect(
      ShippedPrograms.problems(root, tools).first,
      contains('has no gen_snapshot'),
    );
  });
}
