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

  /// A game folder with the pointers [pointers] by name.
  String game(Map<String, String> pointers) {
    final dir = Directory('${work.path}/game');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync();
    pointers.forEach(
      (name, text) => write('game/$name.yml', utf8.encode(text)),
    );
    return dir.path;
  }

  String? folder(String id, String game) =>
      ShippedPrograms.folderOf(id, game, root: root);

  test('a game folder that an older Lectern made has every compiled mod', () {
    write('res/mods/vibrant/program.dill', [4, 5]);
    // The pointers that 0.5.3 wrote, which had no look of its own.
    final old = game({
      'hdr': 'path: $root/mods/hdr\n',
      'ui': 'path: $root/mods/ui\n',
    });
    for (final id in ShippedPrograms.own) {
      expect(folder(id, old), '$root/mods/$id', reason: id);
    }
    // A new player starts Lectern before any game folder is there.
    for (final id in ShippedPrograms.own) {
      expect(folder(id, '${work.path}/none'), '$root/mods/$id', reason: id);
    }
    final used = ShippedPrograms.inUse(old, root: root);
    expect(used.map((p) => p['id']), ['hdr', 'vibrant']);
    expect({for (final p in used) p['program']}, hasLength(2));
  });

  test('a pointer that is there decides about its mod', () {
    write('res/mods/vibrant/program.dill', [4, 5]);
    write('other/hdr/program.dill', [6]);
    final off = game({'hdr': 'path: $root/mods/hdr\nenabled: false\n'});
    expect(folder('hdr', off), isNull);
    expect(folder('vibrant', off), '$root/mods/vibrant');
    expect(ShippedPrograms.inUse(off, root: root).map((p) => p['id']), [
      'vibrant',
    ]);
    for (final to in ['${work.path}/other/hdr', '${work.path}/gone']) {
      expect(folder('hdr', game({'hdr': 'path: $to\n'})), isNull, reason: to);
    }
    expect(folder('hdr', game({'hdr': '# no path\n'})), isNull);
  });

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
