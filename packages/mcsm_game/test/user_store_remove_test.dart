import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('remove deletes the files of the named resources and their entries '
      'in the index, and keeps the rest', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store_remove');
    addTearDown(() => dir.deleteSync(recursive: true));
    final d = dir.path;
    void write(String path, Object json) => (File(
      '$d/$path',
    )..parent.createSync(recursive: true)).writeAsStringSync(jsonEncode(json));
    for (final b in ['saveslot2.bundle', '_saveslot2_autosave.bundle']) {
      write('bundles/$b.json', {'name': b, 'entries': {}});
    }
    write('bundles/saveslot1.bundle.json', {'name': 'saveslot1.bundle'});
    write('estores/_saveslot2_id.estore.json', {});
    write('estores/_saveslot1_id.estore.json', {});
    File('$d/previews/_saveslot2_autosave.bundle.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0]);
    write('store.json', {
      'created': ['_saveslot1_id.estore', '_saveslot2_id.estore'],
      'locations': {
        'saveslot1.bundle': '<user>',
        'saveslot2.bundle': '<user>',
        '_saveslot2_autosave.bundle': '<user>',
        '_saveslot2_id.estore': '<user>',
      },
      'children': {
        'saveslot1.bundle': ['a.bundle'],
        'saveslot2.bundle': ['b.bundle'],
      },
    });
    UserStore(d).remove({
      'saveslot2.bundle',
      '_saveslot2_autosave.bundle',
      '_saveslot2_id.estore',
    });
    List<String> names(String sub) => [
      for (final f in Directory('$d/$sub').listSync()) f.uri.pathSegments.last,
    ]..sort();
    expect(names('bundles'), ['saveslot1.bundle.json']);
    expect(names('estores'), ['_saveslot1_id.estore.json']);
    expect(names('previews'), isEmpty);
    final index = jsonDecode(File('$d/store.json').readAsStringSync()) as Map;
    expect(index['created'], ['_saveslot1_id.estore']);
    expect((index['locations'] as Map).keys, ['saveslot1.bundle']);
    expect(index['children'], {
      'saveslot1.bundle': ['a.bundle'],
    });
  });

  test('a store that is not writable removes nothing', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store_remove');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/bundles/a.bundle.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{}');
    UserStore(dir.path, writable: false).remove({'a.bundle'});
    expect(f.existsSync(), isTrue);
  });

  test('a save keeps the mods that ran as it was made', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store_mods');
    addTearDown(() => dir.deleteSync(recursive: true));
    const save = '_saveslot1_autosave.bundle';
    List<String> mods() => UserStore.modsOf(dir.path, save);
    final store = UserStore(dir.path);
    expect(mods(), isEmpty);
    store.noteMods(save, ['Dialog Log', 'Red Sky']);
    expect(mods(), ['Dialog Log', 'Red Sky']);
    store.noteMods(save, []);
    expect(mods(), isEmpty);
    store
      ..noteMods(save, ['Red Sky'])
      ..remove({save});
    expect(mods(), isEmpty);
  });

  test('a damaged file and the hidden files of a copy made on a Mac cost no '
      'other save', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store_damaged');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bundles = Directory('${dir.path}/bundles')..createSync();
    void write(String name, List<int> bytes) =>
        File('${bundles.path}/$name').writeAsBytesSync(bytes);
    write(
      'saveslot1.bundle.json',
      utf8.encode(jsonEncode({'name': 'saveslot1.bundle', 'entries': {}})),
    );
    write('saveslot2.bundle.json', utf8.encode('{"name": "savesl'));
    write('._saveslot1.bundle.json', [0, 5, 22, 7, 0, 2, 0xFF, 0xFE]);
    write('saveslot3.bundle.json.tmp', utf8.encode('{'));
    final f = SessionFixture(store: UserStore(dir.path));
    addTearDown(f.close);
    expect(f.session.resources.bundles.keys, ['saveslot1.bundle']);
    expect(f.log.where((l) => l.startsWith('store:')).single, contains('2'));
  });
}
