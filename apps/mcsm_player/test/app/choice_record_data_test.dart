@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show hex64, symbolOfLua;
import 'package:mcsm_player/src/app/menu/choice_record.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';

/// An event of [key] with one value, a node id's symbol or a number.
Map<String, Object> _event(int id, String key, Object value) => {
  'id': id,
  'data': [
    {
      'key': {'sym': hex64(symbolOfLua(key))},
      'values': [
        value is String ? {'sym': value} : {'num': value},
      ],
    },
  ],
};

void main() {
  final catalog = readCatalog();
  final episodes = [
    for (final e in catalog[2] ?? const <CatalogEntry>[])
      if (e.isEpisode) (number: e.number, path: e.path, set: e.episodeSet),
  ];
  final ready = episodes.any((e) => e.number == 3);

  test('a slot\'s log gives each finished episode the options it took '
      'before a notification, as its last run took them', () {
    final dir = Directory.systemTemp.createTempSync('marks');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Ep203's warden in env_prisonOffice: "Were you always like this?" and
    // the node after it that shows "You made him admit the truth."
    const truth = '4a72f974dbefe413';
    var id = 0;
    Directory('${dir.path}/estores').createSync();
    File('${dir.path}/estores/_saveslot2_id.estore.json').writeAsStringSync(
      jsonEncode({
        'name': '_saveslot2_id.estore',
        'lastEventId': 9,
        'pageSize': 32768,
        'events': [
          _event(++id, 'Begin Episode', 3.0),
          _event(++id, 'Executing Dialog Node', truth),
          _event(++id, 'End Episode', 3.0),
          // A later run that does not reach the end keeps the finished one.
          _event(++id, 'Begin Episode', 3.0),
          _event(++id, 'Executing Dialog Node', '0000000000000001'),
        ],
      }),
    );
    final marks = choiceMarks(dir.path, episodes);
    expect(
      [for (final m in marks) (m.slot, m.episode, m.option, m.note)],
      [
        (
          'saveslot2.bundle',
          3,
          'Were you always like this?',
          'You made him admit the truth.',
        ),
      ],
    );
  }, skip: !ready);
}
