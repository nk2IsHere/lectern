import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;
  void write(String rel, String text) => File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  const meta = 'title: A\napi: 1\ndependencies: [s1]\n';
  final fits =
      'program: {api: ${ModProgram.lecternApi}, dart: '
      '${ModProgram.lecternDart}}\n';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mod_program');
    root = '${slashed(tmp.path)}/mods';
    PlayerMods.shipped = false;
    PlayerMods.root = root;
    ModTrust.path = '${tmp.path}/trusted.json';
  });
  tearDown(() {
    PlayerMods.root = null;
    PlayerMods.shipped = true;
    ModTrust.path = null;
    tmp.deleteSync(recursive: true);
  });

  PlayerMod read() {
    PlayerMods.forget();
    return PlayerMods.all().single;
  }

  test('a mod with scripts alone has no program and needs no word', () {
    write('a/metadata.yml', meta);
    PlayerMods.setOn('a', true);
    final m = read();
    expect((m.program, m.isConfirmed, m.runs), (null, true, true));
  });

  test('a mod of Lectern runs with and without the file of its program', () {
    final repo = SliceOverlays.repo;
    addTearDown(() => SliceOverlays.repo = repo);
    SliceOverlays.repo = slashed(tmp.path);
    PlayerMods.shipped = true;
    PlayerMods.root = '${slashed(tmp.path)}/player';
    write('a/metadata.yml', '$meta$fits');
    expect((read().program?.fits, read().runs), (true, true));
    write('a/program.dill', 'one');
    final m = read();
    expect((m.program?.fits, m.isConfirmed, m.runs), (true, true, true));
  });

  test('a program is confirmed by the hash of its file', () {
    write('a/metadata.yml', '$meta$fits');
    write('a/program.dill', 'one');
    PlayerMods.setOn('a', true);
    var m = read();
    expect((m.on, m.isConfirmed, m.runs), (true, false, false));
    expect(ModTrust.knows(m.dir), isFalse);
    ModTrust.add(m.dir, m.programHash);
    expect(read().runs, isTrue);
    write('a/program.dill', 'two');
    m = read();
    expect((m.isConfirmed, ModTrust.knows(m.dir)), (false, true));
    ModTrust.forget(m.dir);
    write('a/program.dill', 'one');
    m = read();
    expect((m.isConfirmed, ModTrust.knows(m.dir)), (false, false));
  });

  test('a program without its entry in the metadata still asks', () {
    // Such a file is a program, whatever the metadata says of it.
    write('a/metadata.yml', meta);
    write('a/program.dill', 'one');
    PlayerMods.setOn('a', true);
    final m = read();
    expect((m.program?.fits, m.isConfirmed, m.runs), (false, false, false));
  });

  test('a mod that names a program and has none says so', () {
    write('a/metadata.yml', '$meta$fits');
    expect(read().problem, startsWith('It has no program.dill.'));
  });

  test('a damaged file of the answers trusts nothing', () {
    write('a/metadata.yml', '$meta$fits');
    write('a/program.dill', 'one');
    final m = read();
    ModTrust.add(m.dir, m.programHash);
    for (final text in ['', '{', '[]', '{"trusted": ["${m.programHash}"]}']) {
      File(ModTrust.path!).writeAsStringSync(text);
      expect(read().isConfirmed, isFalse, reason: text);
    }
  });

  test('the hash of the files has the program and not its source', () {
    write('a/metadata.yml', '$meta$fits');
    write('a/program.dill', 'one');
    final before = PlayerMods.hashOf(read());
    write('a/program/lib/main.dart', 'void main() {}');
    expect(PlayerMods.hashOf(read()), before);
    write('a/program.dill', 'two');
    expect(PlayerMods.hashOf(read()), isNot(before));
  });
}
