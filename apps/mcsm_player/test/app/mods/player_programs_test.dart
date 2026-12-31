// No code of a program runs before the player confirmed that very file, and
// Lectern goes on after a program that does not run.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart' show modApi;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/player_programs.dart';
import 'package:mcsm_player/src/app/mods/program_state.dart';
import 'package:prismarine_programs/compile.dart' show CompileException;
import 'package:prismarine_programs/host.dart' show ProgramException;

import 'mods_fixture.dart';

void main() {
  late ModsFixture f;
  late PlayerPrograms programs;

  /// What each start got, the text of the program, and what ended.
  late List<String> ran, ended, lines;
  late Future<void> Function(String text) during;
  setUp(() {
    f = ModsFixture();
    ran = [];
    ended = [];
    lines = [];
    during = (_) async {};
    programs = PlayerPrograms(
      copies: '${f.tmp.path}/copies',
      log: lines.add,
      run: (m, kernel) async {
        final text = kernel.readAsStringSync();
        await during(text);
        ran.add('${m.id} $text');
        return _Program(() => ended.add('${m.id} $text'));
      },
    );
  });
  tearDown(() => f.close());

  PlayerMod mod(String id) => PlayerMods.all().firstWhere((m) => m.id == id);
  void confirm(String id) {
    ModTrust.add(mod(id).dir, mod(id).programHash);
    PlayerMods.forget();
  }

  /// Another program writes [text] as the program of the mod [id].
  void overwrite(String id, String text) {
    File('${f.root}/$id/${ModProgram.file}').writeAsStringSync(text);
    PlayerMods.forget();
  }

  ProgramStage stage(String id) => programs.stateOf(mod(id)).stage;

  test('a mod that was copied by hand waits, on or off', () async {
    f.mod('a', title: 'A', program: 'one');
    await programs.sync();
    PlayerMods.setOn('a', true);
    await programs.sync(again: true);
    expect(ran, isEmpty);
    expect(stage('a'), ProgramStage.waits);
    // Its scripts and its data take no part either.
    expect(PlayerMods.activeOver({'s1'}), isEmpty);
    confirm('a');
    await programs.sync();
    expect(ran, ['a one']);
    expect(stage('a'), ProgramStage.ready);
    expect(PlayerMods.activeOver({'s1'}).single.id, 'a');
  });

  test('a mod of Lectern starts without a question while it is on, also when '
      "the player's own wait", () async {
    final repo = SliceOverlays.repo;
    addTearDown(() => SliceOverlays.repo = repo);
    SliceOverlays.repo = '${slashed(f.tmp.path)}/lectern';
    PlayerMods.shipped = true;
    final own = '${f.tmp.path}/lectern/mods/ours';
    Directory(own).createSync(recursive: true);
    File('$own/metadata.yml').writeAsStringSync(
      'title: O\napi: 1\non: false\ndependencies: [s1]\n'
      'program: {api: 1, dart: ${ModProgram.lecternDart}}\n',
    );
    File('$own/${ModProgram.file}').writeAsStringSync('ours');
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    var asked = 0;
    programs
      ..held = true
      ..onStart = () => asked++;
    await programs.sync();
    expect(ran, isEmpty);
    PlayerMods.setOn('ours', true);
    await programs.sync();
    expect(ran, ['ours ours']);
    expect(asked, 0);
    expect(stage('ours'), ProgramStage.ready);
    expect(stage('a'), ProgramStage.held);
    PlayerMods.setOn('ours', false);
    await programs.sync();
    expect(ended, ['ours ours']);
    // A checkout in which nobody has built it.
    File('$own/${ModProgram.file}').deleteSync();
    PlayerMods.setOn('ours', true);
    lines.clear();
    await programs.sync();
    expect(ran, ['ours ours']);
    expect(stage('ours'), ProgramStage.stopped);
    expect(lines.single, contains('Run mcsm mods build $own.'));
  });

  test('a folder of mods cannot bring its own answer', () async {
    f.mod('a', title: 'A', program: 'one');
    final hash = mod('a').programHash;
    for (final name in ['trusted_programs.json', 'trusted.json', 'mods.json']) {
      File('${f.root}/$name').writeAsStringSync(
        '{"trusted": {"$hash": "a"}, "own": {"${f.root}/a": "$hash"}, '
        '"mods": [{"id": "a", "on": true, "trusted": true}]}',
      );
    }
    PlayerMods.forget();
    expect(mod('a').on, isTrue);
    await programs.sync();
    expect(ran, isEmpty);
  });

  test('a changed file ends the running program and waits', () async {
    f.mod('a', title: 'A', program: 'one');
    PlayerMods.setOn('a', true);
    confirm('a');
    await programs.sync();
    overwrite('a', 'two');
    await programs.sync();
    expect(ran, ['a one']);
    expect(ended, ['a one']);
    expect(stage('a'), ProgramStage.changed);
    // The old file is trusted still.
    overwrite('a', 'one');
    await programs.sync();
    expect(ran, ['a one', 'a one']);
  });

  test(
    'a file that changes between the look and the start does not run',
    () async {
      f.mod('a', title: 'A', program: 'one');
      PlayerMods.setOn('a', true);
      confirm('a');
      expect(mod('a').runs, isTrue);
      // Lectern has not looked at the folder again.
      File('${f.root}/a/${ModProgram.file}').writeAsStringSync('two');
      await programs.sync();
      expect(ran, isEmpty);
      // What the compiler reads is Lectern's own copy.
      overwrite('a', 'one');
      during = (_) async =>
          File('${f.root}/a/${ModProgram.file}').writeAsStringSync('two');
      await programs.sync();
      expect(ran, ['a one']);
      expect(Directory('${f.tmp.path}/copies').listSync(), isEmpty);
    },
  );

  test('a mod that is off or for another version does not run', () async {
    f
      ..mod('off', title: 'Off', program: 'one')
      ..mod('api', title: 'Api', program: 'two', programApi: 99)
      ..mod('dart', title: 'Dart', program: 'three', programDart: '3.12.0')
      ..mod('none', title: 'None', program: 'four', programDart: '');
    for (final id in ['off', 'api', 'dart', 'none']) {
      confirm(id);
      if (id != 'off') PlayerMods.setOn(id, true);
    }
    await programs.sync();
    expect(ran, isEmpty);
    expect(PlayerMods.activeOver({'s1'}), isEmpty);
    for (final id in ['api', 'dart', 'none']) {
      expect(stage(id), ProgramStage.otherVersion, reason: id);
    }
    expect(
      programs.stateOf(mod('api')).reason,
      'It was made for interface 99. This Lectern has interface '
      '${ModProgram.lecternApi}.',
    );
    expect(
      programs.stateOf(mod('dart')).reason,
      'It was made for Dart 3.12.0. This Lectern has Dart '
      '${ModProgram.lecternDart}.',
    );
  });

  test('the number of the interface is that of lectern_mod', () {
    expect(ModProgram.lecternApi, modApi);
  });

  test('Lectern goes on after each program that does not run', () async {
    during = (text) async => switch (text) {
      'broken' => throw CompileException('It does not compile, exit 254.'),
      'throws' => throw ProgramException('It was not ready after 10000 ms.'),
      'disk' => throw const FileSystemException('No space left on device'),
      'full' => throw CompileException('Error: Unable to write snapshot file'),
      _ => null,
    };
    for (final id in ['broken', 'throws', 'disk', 'full', 'well']) {
      f.mod(id, title: id, program: id);
      confirm(id);
      PlayerMods.setOn(id, true);
    }
    await programs.sync();
    expect(ran, ['well well']);
    expect(stage('broken'), ProgramStage.broken);
    expect(stage('throws'), ProgramStage.stopped);
    expect(stage('disk'), ProgramStage.stopped);
    expect(programs.stateOf(mod('disk')).reason, contains('No space left'));
    expect(stage('full'), ProgramStage.stopped);
    expect(programs.stateOf(mod('full')).reason, contains('may be full'));
    expect(Directory('${f.tmp.path}/copies').listSync(), isEmpty);
    // It is not tried again until the player asks.
    during = (_) async {};
    await programs.sync();
    expect(ran, hasLength(1));
    await programs.sync(again: true);
    expect(ran, hasLength(5));
  });

  test('a program that ends while it runs is told once', () async {
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    await programs.sync();
    var told = 0;
    programs.addListener(() => told++);
    _Program.reason = 'It hung.';
    addTearDown(() => _Program.reason = null);
    _Program.last!.onEnd!('It hung.');
    expect(told, 0, reason: 'the call can come from a build');
    await Future<void>.value();
    expect(told, 1);
    expect(stage('a'), ProgramStage.stopped);
    expect(lines.last, 'mod a: stopped. It hung.');
  });

  test('a program that ended says so and starts again when asked', () async {
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    _Program.reason = 'It did not answer in 250 ms.';
    addTearDown(() => _Program.reason = null);
    await programs.sync();
    expect(programs.stateOf(mod('a')), (
      stage: ProgramStage.stopped,
      reason: 'It did not answer in 250 ms.',
    ));
    await programs.sync();
    expect(ran, hasLength(1));
    await programs.sync(again: true);
    expect(ran, hasLength(2));
  });

  test('turning a mod off ends its program', () async {
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    await programs.sync();
    PlayerMods.setOn('a', false);
    await programs.sync();
    expect(ended, ['a one']);
    expect(programs.running, isEmpty);
  });

  test(
    'own work starts again after a change, with Developer Options alone',
    () async {
      f.mod('a', title: 'A', program: 'one');
      PlayerMods.setOn('a', true);
      confirm('a');
      ModTrust.setOwn(mod('a').dir, mod('a').programHash);
      await programs.sync();
      overwrite('a', 'two');
      await programs.sync();
      expect(ran, ['a one']);
      expect(stage('a'), ProgramStage.changed);
      programs.developer = true;
      await programs.sync();
      expect(ran, ['a one', 'a two']);
      // The mark is for this folder and no other.
      f.mod('b', title: 'B', program: 'three');
      PlayerMods.setOn('b', true);
      await programs.sync();
      expect(ran, hasLength(2));
      // Without the mark the last program stays trusted and the next one asks.
      ModTrust.dropOwn(mod('a').dir, keeps: true);
      PlayerMods.forget();
      expect(mod('a').isConfirmed, isTrue);
      overwrite('a', 'four');
      await programs.sync();
      expect(ran, hasLength(2));
    },
  );

  test('nothing starts while the question after a crash is open', () async {
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    programs.held = true;
    await programs.sync();
    expect(ran, isEmpty);
    expect(stage('a'), ProgramStage.held);
    programs.held = false;
    await programs.sync();
    expect(ran, hasLength(1));
  });

  test('the reason of an end is in words for the player', () {
    expect(
      reasonOf('/a b/programs/12-34.dylib: Its main ended.'),
      'Its main ended.',
    );
    expect(
      reasonOf('player took longer than 50 ms.'),
      'It took longer than 50 ms.',
    );
    expect(
      withoutStack('Bad state: no\n#0      main (a.dart:1)\n#1  b'),
      'Bad state: no',
    );
  });

  test('the mark is set before a program starts', () async {
    f.mod('a', title: 'A', program: 'one');
    confirm('a');
    PlayerMods.setOn('a', true);
    final order = <String>[];
    programs.onStart = () => order.add('mark');
    during = (_) async => order.add('run');
    await programs.sync();
    expect(order, ['mark', 'run']);
  });
}

final class _Program implements RunningProgram {
  _Program(this._stopped) {
    last = this;
  }

  static _Program? last;

  final void Function() _stopped;
  static String? reason;

  @override
  String? get endReason => reason;
  @override
  void Function(String reason)? onEnd;
  @override
  Future<void> stop() async => _stopped();
}
