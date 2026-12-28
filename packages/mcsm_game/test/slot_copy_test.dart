import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

/// A copy of a playthrough holds what the original had at the save.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('slot_copy'));
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> prop(String type, String key, Object value) => {
    'type': type,
    'key': {r'$sym': hex64(symbolOfLua(key))},
    'value': value,
  };
  Map<String, Object?> set(List<Map<String, Object?>> props) => {
    'flags': 0,
    'props': props,
  };
  Map<String, Object?> save(String name, int serial, int episode) => {
    'name': name,
    'entries': {
      'metadata_save.prop': set([
        prop('String', 'Saved Game Date', '2026-12-28 09:00:00'),
        prop('int32', 'Saved Game Episode', episode),
        prop('int32', 'Saved Game Serial', serial),
      ]),
    },
    'save': {'script': 'Scene$serial.lua'},
  };
  void write(String path, Object json) => File('${dir.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(json));
  Map read(String path) =>
      jsonDecode(File('${dir.path}/$path').readAsStringSync()) as Map;

  LoggedEvent event(int id, String key, num value) => LoggedEvent(id, [
    (symbolOfLua(key), [LoggedValue.number(value.toDouble())]),
  ]);

  void playthrough() {
    write('bundles/saveslot1.bundle.json', {
      'name': 'saveslot1.bundle',
      'entries': {
        'metadata_slot.prop': set([
          prop('String', 'Latest Save', '_saveslot1_checkpoint3.bundle'),
          prop('int32', 'Latest Serial', 9),
          prop('int32', 'Episode in Progress', 2),
          prop('String', 'Last Episode Finished', '1'),
          prop('int32', 'Player Choice', 7),
        ]),
      },
    });
    for (final (n, serial, episode) in [(1, 2, 1), (2, 5, 1), (3, 9, 2)]) {
      final name = '_saveslot1_checkpoint$n.bundle';
      write('bundles/$name.json', save(name, serial, episode));
    }
    // Another playthrough whose number starts with the same digit.
    write(
      'bundles/_saveslot10_autosave.bundle.json',
      save('_saveslot10_autosave.bundle', 4, 1),
    );
    final log = EventStore('_saveslot1_id.estore')
      ..lastEventId = 8
      ..scripts.addAll({'a/one': 0, 'a/two': 4, 'a/three': 7})
      ..events.addAll([
        event(1, 'Begin Episode', 1),
        event(2, 'Save Serial', 2),
        event(3, 'Executing Dialog Node', 77),
        event(4, 'Save Serial', 5),
        event(5, 'Executing Dialog Node', 78),
        event(6, 'End Episode', 1),
        event(7, 'Begin Episode', 2),
        event(8, 'Save Serial', 9),
      ]);
    write('estores/_saveslot1_id.estore.json', log.toJson());
    write('store.json', {
      'created': ['_saveslot1_id.estore', '_saveslot10_id.estore'],
      'locations': {
        'saveslot1.bundle': '<user>',
        '_saveslot1_checkpoint1.bundle': '<user>',
      },
      'children': {
        '_saveslot1_checkpoint1.bundle': ['saveslot1.bundle'],
      },
    });
  }

  Object? value(Map bundle, String key) {
    final props =
        ((bundle['entries'] as Map)['metadata_slot.prop'] as Map)['props'];
    for (final p in (props as List).cast<Map>()) {
      if ((p['key'] as Map)[r'$sym'] == hex64(symbolOfLua(key))) {
        return p['value'];
      }
    }
    return null;
  }

  test('it has the saves, the choices and the values up to the save', () {
    playthrough();
    final bundle = copyPlaythrough(
      dir.path,
      from: 'saveslot1.bundle',
      to: 'saveslot11.bundle',
      save: 5,
    );
    expect(bundle, '_saveslot11_checkpoint2.bundle');
    expect(slotSaves(dir.path, 'saveslot11.bundle').keys.toSet(), {2, 5});
    final slot = read('bundles/saveslot11.bundle.json');
    expect(value(slot, 'Latest Save'), bundle);
    expect(value(slot, 'Latest Serial'), 5);
    expect(value(slot, 'Episode in Progress'), 1);
    expect(value(slot, 'Last Episode Finished'), isNull);
    expect(value(slot, 'Player Choice'), 7);
    final log = EventStore.fromJson(read('estores/_saveslot11_id.estore.json'));
    expect(log.name, '_saveslot11_id.estore');
    expect([for (final e in log.events) e.id], [1, 2, 3, 4]);
    expect(log.scripts, {'a/one': 0, 'a/two': 4});
    final index = read('store.json');
    expect(index['created'], contains('_saveslot11_id.estore'));
    expect((index['locations'] as Map).keys, contains(bundle));
    expect((index['children'] as Map)['_saveslot11_checkpoint1.bundle'], [
      'saveslot11.bundle',
    ]);
  });

  test('a later save keeps the finished episode, the original stays', () {
    playthrough();
    final before = {
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (!f.path.endsWith('store.json')) f.path: f.readAsStringSync(),
    };
    copyPlaythrough(
      dir.path,
      from: 'saveslot1.bundle',
      to: 'saveslot2.bundle',
      save: 9,
    );
    final slot = read('bundles/saveslot2.bundle.json');
    expect(value(slot, 'Last Episode Finished'), '1');
    expect(value(slot, 'Episode in Progress'), 2);
    for (final MapEntry(key: path, value: text) in before.entries) {
      expect(File(path).readAsStringSync(), text);
    }
  });

  test('a save that was written over comes from its kept copy', () async {
    playthrough();
    const name = '_saveslot1_autosave.bundle';
    await keepSave(dir.path, name, jsonEncode(save(name, 7, 1)));
    expect(slotSaves(dir.path, 'saveslot1.bundle')[7]!.bundle, isNull);
    final bundle = copyPlaythrough(
      dir.path,
      from: 'saveslot1.bundle',
      to: 'saveslot2.bundle',
      save: 7,
    );
    expect(bundle, '_saveslot2_autosave.bundle');
    final made = read('bundles/$bundle.json');
    expect(made['name'], bundle);
    expect((made['save'] as Map)['script'], 'Scene7.lua');
    // The copy can go back to it again.
    expect(File('${dir.path}/kept/saveslot2/7.json.gz').existsSync(), isTrue);
  });

  test('a save that is gone makes no playthrough', () {
    playthrough();
    expect(
      () => copyPlaythrough(
        dir.path,
        from: 'saveslot1.bundle',
        to: 'saveslot2.bundle',
        save: 6,
      ),
      throwsStateError,
    );
    expect(slotSaves(dir.path, 'saveslot2.bundle'), isEmpty);
  });
}
