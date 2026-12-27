import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/mods/mods_mark.dart';

/// The mark of a session with the player's mods.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String slice;
  File mark() => File('${root.path}/${ModsMark.file}');

  setUp(() {
    root = Directory.systemTemp.createTempSync('mods_mark');
    final game = Directory('${root.path}/.game/s9')
      ..createSync(recursive: true);
    File('${game.path}/metadata.yml').writeAsStringSync('order: 1\n');
    slice = game.path;
    File('${root.path}/hello/metadata.yml')
      ..parent.createSync()
      ..writeAsStringSync('api: 1\ntitle: Hello\ndependencies: [s9]\n');
    PlayerMods.shipped = false;
    PlayerMods.root = root.path;
  });

  tearDown(() {
    PlayerMods.root = null;
    ModsMark.start();
    root.deleteSync(recursive: true);
  });

  test('a session without a mod that is on sets no mark', () {
    ModsMark.set(slice);
    expect(mark().existsSync(), isFalse);
  });

  test('the mark of a session that did not end asks until the answer', () {
    PlayerMods.setOn('hello', true);
    ModsMark.set(slice);
    ModsMark.clear();
    ModsMark.start();
    expect(ModsMark.left, isFalse);

    ModsMark.set(slice);
    ModsMark.start();
    expect(ModsMark.left, isTrue);
    ModsMark.answered();
    expect(ModsMark.left, isFalse);
    expect(mark().existsSync(), isFalse);
  });

  test('a run without mods leaves the mark for the next one', () {
    PlayerMods.setOn('hello', true);
    ModsMark.set(slice);
    PlayerMods.root = null;
    ModsMark.start();
    ModsMark.clear();
    expect(ModsMark.left, isFalse);
    expect(mark().existsSync(), isTrue);
  });
}
