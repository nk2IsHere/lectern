import 'dart:io';

import 'package:mcsm_tool/src/store/store.dart';
import 'package:mcsm_tool/src/store/store_parts.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('store_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String path, String text) => (File(
    '${tmp.path}/$path',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test('two episodes keep each content once and their own paths', () async {
    write('a/textures/x.png', 'same');
    write('a/json/clip.json', 'a version');
    Directory('${tmp.path}/a/shaders/empty').createSync(recursive: true);
    write('b/textures/y.png', 'same');
    write('b/json/clip.json', 'b version');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/a', 's1/a');
    final (n, added, _) = await store.add('${tmp.path}/b', 's1/b');
    expect(n, 2);
    // b's texture is a's content: only its clip is new.
    expect(added, 1);
    store.make('s1/a', '${tmp.path}/ta');
    store.make('s1/b', '${tmp.path}/tb');
    expect(
      File('${tmp.path}/ta/json/clip.json').readAsStringSync(),
      'a version',
    );
    expect(
      File('${tmp.path}/tb/json/clip.json').readAsStringSync(),
      'b version',
    );
    expect(Directory('${tmp.path}/ta/shaders/empty').existsSync(), isTrue);
    expect(await store.checkTree('s1/a', '${tmp.path}/ta'), isEmpty);
    expect(await store.checkTree('s1/b', '${tmp.path}/tb'), isEmpty);
    expect(await store.checkObjects(), isEmpty);
    final stats = store.stats();
    expect(
      stats.store,
      'same'.length + 'a version'.length + 'b version'.length,
    );
    expect(store.episodes(), ['s1/a', 's1/b']);
  });

  test('a tree that differs from its map is found', () async {
    write('a/x.txt', 'one');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/a', 's2/a');
    store.make('s2/a', '${tmp.path}/t');
    File('${tmp.path}/t/x.txt')
      ..deleteSync()
      ..writeAsStringSync('two');
    File('${tmp.path}/t/extra.txt').writeAsStringSync('e');
    final problems = await store.checkTree('s2/a', '${tmp.path}/t');
    expect(problems, contains('extra extra.txt'));
    File('${tmp.path}/t/extra.txt').deleteSync();
    expect(await store.checkTree('s2/a', '${tmp.path}/t'), ['content x.txt']);
  });

  test('a targeted add keeps the rest of the map', () async {
    write('a/x.txt', 'one');
    write('a/y.txt', 'two');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/a', 's1/a');
    write('a/y.txt', 'three');
    await store.add('${tmp.path}/a', 's1/a', only: ['y.txt']);
    final map = {for (final e in store.readMap('s1/a')) e.path: e.size};
    expect(map, {'x.txt': 3, 'y.txt': 5});
  });

  test('replace puts a new tree in the live one\'s place', () async {
    write('live/x.txt', 'one');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/live', 's1/e');
    write('copy/x.txt', 'two');
    write('copy/y.txt', 'new');
    await store.add('${tmp.path}/copy', 's1/e');
    expect(await store.replace('s1/e', '${tmp.path}/live'), isEmpty);
    expect(File('${tmp.path}/live/x.txt').readAsStringSync(), 'two');
    expect(File('${tmp.path}/live/y.txt').readAsStringSync(), 'new');
    expect(Directory('${tmp.path}/live.store-old').existsSync(), isFalse);
  });

  test('parts are stamped by the paths an add took', () async {
    write('a/textures/x.png', 'x');
    write('a/audio/y.wav', 'y');
    write('a/manifest.json', '{}');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/a', 's1/a');
    store.stamp('s1/a', 'unknown');
    store.stamp('s1/a', 'abc123', paths: ['textures/x.png']);
    final stamps = store.readStamps('s1/a');
    expect(stamps.keys, ['audio', 'episode', 'textures']);
    expect(stamps['textures']!['commit'], 'abc123');
    expect(stamps['audio']!['commit'], 'unknown');
    expect(partOf('manifest.json'), 'episode');
  });

  test('prune removes only objects no map names', () async {
    write('a/x.txt', 'one');
    final store = Store('${tmp.path}/store');
    await store.add('${tmp.path}/a', 's1/a');
    write('a/x.txt', 'two');
    await store.add('${tmp.path}/a', 's1/a');
    expect(store.prune(), (1, 3));
    expect(store.prune(dryRun: false), (1, 3));
    expect(store.prune(), (0, 0));
    expect(await store.checkObjects(), isEmpty);
  });
}
