@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'game_update_stand_in.dart';

/// A first conversion of both seasons with 4 runs at once, stopped at each
/// boundary of its steps and continued, gives the folder of a conversion
/// that was not stopped. The stand-in keeps the order of the tool's writes
/// on the disk.
void main() {
  late Directory tmp;
  late Map<String, String> whole;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('game_update_stop');
    final t = StandIn('${tmp.path}/whole');
    final (code, out) = await t.update();
    expect(code, 0, reason: out);
    whole = t.files();
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  for (final (at, what) in [
    ('start s2', "while the new seasons' first episodes are made"),
    ('slicing ep103_male', 'while slices are staged'),
    ('stage-end ep103_male', 'while staged slices wait for their season'),
    ('mid ep102_male', 'while a staged slice is put in place'),
    ('end s1', "while S2's first episode is made and S1's are put in place"),
    ('balance s1', "during S1's balance"),
  ]) {
    test('a stop $what is continued to the same folder', () async {
      final t = StandIn('${tmp.path}/${at.replaceAll(' ', '_')}');
      expect(await t.stopAt(at), isTrue);
      final (code, out) = await t.update();
      expect(code, 0, reason: out);
      expect(differ(t.files(), whole), isEmpty, reason: out);
      // No overlay is left beside its folder.
      expect(
        Directory(
          t.game,
        ).listSync().whereType<Directory>().where((d) => d.path.contains('.')),
        isEmpty,
      );
    });
  }

  test('an episode whose put in place failed is left to the next update, '
      'which makes it', () async {
    final t = StandIn('${tmp.path}/failed_put', failsPut: 'ep103_male');
    final (code, out) = await t.update();
    expect(code, 1, reason: out);
    expect(t.lines(), contains('put ep103_male failed'));
    expect(File('${t.game}/ep103_male/manifest.json').existsSync(), isFalse);
    expect(out, contains('ep103_male: not made, the next update makes it'));
    final (again, outAgain) = await StandIn('${tmp.path}/failed_put').update();
    expect(again, 0, reason: outAgain);
    expect(differ(t.files(), whole), isEmpty, reason: outAgain);
  });

  test('a slice staged by a stop is taken by the next update', () async {
    final t = StandIn('${tmp.path}/taken');
    expect(await t.stopAt('stage-end ep103_male'), isTrue);
    // A slice that its take put in place before the stop keeps its mark, and
    // the next update deletes it, as no make takes it.
    final staged = [
      for (final e in ['ep102_male', 'ep103_male'])
        if (File('${t.staging}/s1/slices/$e.made.ok').existsSync() &&
            !File('${t.game}/$e/manifest.json').existsSync())
          e,
    ];
    expect(staged, contains('ep103_male'));
    final before = t.lines().length;
    final (code, out) = await t.update();
    expect(code, 0, reason: out);
    for (final e in staged) {
      expect(out, contains('$e staged'));
      final again = t.lines().skip(before);
      expect(again, isNot(contains('stage-start $e')));
      expect(again, contains(startsWith('start $e 1 1')));
    }
  });

  test('an unfinished staged slice is deleted by the next update', () async {
    final t = StandIn('${tmp.path}/unfinished');
    expect(await t.stopAt('slicing ep103_male'), isTrue);
    expect(Directory('${t.staging}/s1/slices/ep103_male').existsSync(), isTrue);
    expect(
      File('${t.staging}/s1/slices/ep103_male.made.ok').existsSync(),
      isFalse,
    );
    final (code, out) = await t.update();
    expect(code, 0, reason: out);
    expect(
      out,
      contains('ep103_male: its staged slice deleted, as no make takes it'),
    );
    expect(differ(t.files(), whole), isEmpty);
  });
}

/// The paths whose text differs between [a] and [b], or that one of them
/// lacks, each with both texts.
List<String> differ(Map<String, String> a, Map<String, String> b) => [
  for (final p in {...a.keys, ...b.keys}.toList()..sort())
    if (a[p] != b[p]) '$p: ${a[p]} | ${b[p]}',
];
