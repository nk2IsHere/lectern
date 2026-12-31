// The compiled mods that Lectern takes: those that come with it and no other.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/programs/mod_programs.dart';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('mod_programs'));
  tearDown(() {
    PlayerMods.root = null;
    work.deleteSync(recursive: true);
  });

  String write(String path, [String text = '']) {
    final f = File('${work.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    return f.path;
  }

  /// The folder that Lectern would start for a pointer of the game folder with
  /// [path].
  String? folder(String path) {
    write('game/hdr.yml', 'path: $path\n');
    return ModPrograms.folderOf(
      'hdr',
      game: '${work.path}/game',
      root: '${work.path}/lectern',
    );
  }

  test(
    'the mod of Lectern itself starts when the game folder points to it',
    () {
      write('lectern/mods/hdr/program.dill');
      expect(folder('${work.path}/lectern/mods/hdr'), isNotNull);
      File('${work.path}/game/hdr.yml').deleteSync();
      expect(
        ModPrograms.folderOf(
          'hdr',
          game: '${work.path}/game',
          root: '${work.path}/lectern',
        ),
        isNull,
      );
    },
  );

  test('a program in any other folder does not start', () {
    write('lectern/mods/hdr/program.dill');
    // The player's folder of mods, one beside Lectern and one inside its
    // folder under another name.
    for (final other in ['mods/hdr', 'other/hdr', 'lectern/mods/hdr2']) {
      write('$other/program.dill');
      write('$other/metadata.yml', 'program: {api: 1}\n');
      expect(folder('${work.path}/$other'), isNull, reason: other);
    }
    // A link to another folder in the place of a pointer's folder.
    Link('${work.path}/linked').createSync('${work.path}/mods/hdr');
    expect(folder('${work.path}/linked'), isNull);
  });

  test('nothing starts a program of the player\'s folder of mods', () async {
    final log = <String>[];
    final mods = '${work.path}/mods';
    write('mods/hdr/program.dill');
    write('mods/hdr/metadata.yml', 'title: Mine\nprogram: {api: 1}\n');
    write('mods/mine/program.dill');
    write('mods/mine/metadata.yml', 'title: Mine\nprogram: {api: 1}\n');
    PlayerMods.root = mods;
    expect(PlayerMods.all().map((m) => m.id), containsAll(['hdr', 'mine']));
    expect(await ModPrograms.start('mine', log: log.add), isFalse);
    expect(ModPrograms.running, isEmpty);
    expect(log, isEmpty);
  });

  test('only one place in Lectern starts programs, for the mods in it', () {
    // A new caller has to ask for the player's consent first (the design of
    // compiled mods, "The warning").
    final callers = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (text.contains('Program.start(') || text.contains('spawnUri')) {
        callers.add(slashed(f.path));
      }
    }
    expect(callers, ['lib/src/app/mods/programs/mod_programs.dart']);
    final started = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          ...RegExp(
            r"ModPrograms\.start\(\s*('\w+'|\w+)",
          ).allMatches(f.readAsStringSync()).map((m) => m[1]),
    ];
    expect(started, ['id']);
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('for (final id in ModPrograms.shipped) {'),
    );
    expect(ModPrograms.shipped, ['hdr', 'vibrant']);
  });

  test('Lectern has no code of a compiled mod', () {
    final programs = [
      for (final d in Directory('../../mods').listSync())
        if (File('${d.path}/program/pubspec.yaml') case final f
            when f.existsSync())
          RegExp(
            r'^name: (\w+)',
            multiLine: true,
          ).firstMatch(f.readAsStringSync())![1]!,
    ];
    expect(programs, containsAll(['hdr_program', 'vibrant_program']));
    // The form inside Lectern, for an engine that cannot run programs.
    expect(programs.remove('combat_program'), isTrue);
    // What the app itself needs, without the packages of its tests.
    final graph =
        jsonDecode(File('.dart_tool/package_graph.json').readAsStringSync())
            as Map;
    final needs = {
      for (final p in graph['packages'] as List)
        (p as Map)['name']: (p['dependencies'] as List).cast<String>(),
    };
    final all = <String>{}, next = ['mcsm_player'];
    while (next.isNotEmpty) {
      final name = next.removeLast();
      if (all.add(name)) next.addAll(needs[name]!);
    }
    expect(all, contains('lectern_mod'));
    expect(all.intersection(programs.toSet()), isEmpty);
  });
}
