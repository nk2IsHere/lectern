@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep106 =
    Platform.environment['MCSM_EP106_SLICE'] ??
    convertedSlice('ep106', season: 's1');

/// The Ep105 → Ep106 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep106 starts with the PreviouslyOn recap; the boot's
/// PersistentLogic_SetGameLogic reads persistent.prop's Minecraft106 keys
/// ("Episode 105 - Saw Soren Book in Book Case", "Destroyed Lava House")
/// besides the earlier episodes' keys, from the shipped generatedLog101…105A/B
/// (105A's last flushed page is stored compressed) for the episodes the slot
/// skipped and from the slot's own log for the ones it finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep106, 'estores/generatedLog105A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep106 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep106(String choices, {UserStore? store}) {
    final s = GameSession(_ep106, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft106', choices: choices);
    s.controls.focused = true;
    // Past the boot's PersistentLogic_SetGameLogic.
    while (s.runtime.time < 5) {
      s.tick(1 / 30);
    }
    return (s, used);
  }

  EventStore shipped(String name) => EventStore.fromJson(
    jsonDecode(
          File(
            sliceFile(_ep106, 'estores/$name.estore.json'),
          ).readAsStringSync(),
        )
        as Map,
  );

  // ChoiceStats.lua queries "Executing Dialog Node" with data "{<id>}".
  bool logged(EventStore s, String node) {
    final crc = symbolOfLua('{$node}');
    return s.events.any(
      (e) => e.data.any((d) => d.$2.any((v) => v.kind == 0 && v.value == crc)),
    );
  }

  test('the shipped 105 logs: 105A reads (its compressed page included)', () {
    // persistent.prop's Minecraft106 entries.
    const lava = '7D787D97-6B87-42C5-AAAF-DAE85D6009B8';
    const book = '0D450063-39A9-4771-8AA7-742F4E0929B6';
    final a = shipped('generatedLog105A'), b = shipped('generatedLog105B');
    expect(a.events.length, greaterThan(1000));
    expect(b.events.length, greaterThan(1000));
    // 105A destroyed the lava house; neither set saw the book.
    expect([logged(a, book), logged(a, lava)], [false, true]);
    expect([logged(b, book), logged(b, lava)], [false, false]);
  }, skip: skip);

  test('the shipped sets: the Ep105 keys and earlier keys', () {
    for (final (set, lava, magnus, maze, petra, build, cake) in [
      ('A', 'true', 'false', 'false', 'true', 'Creeper', 'false'),
      ('B', 'false', 'true', 'true', 'false', 'Enderman', 'true'),
    ]) {
      final (s, used) = ep106(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2,3,4,5',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 to Ep105',
      );
      expect(
        q(s, 'LogicGet("Episode 105 - Saw Soren Book in Book Case")'),
        'false',
      );
      expect(q(s, 'LogicGet("Episode 105 - Destroyed Lava House")'), lava);
      expect(q(s, 'LogicGet("Episode 104 - Took Cake")'), cake);
      expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), magnus);
      expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), maze);
      expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), petra);
      expect(q(s, 'LogicGet("Episode 101 - Build Choice")'), build);
    }
  }, skip: skip);

  // A slot log: [parts] in order, renumbered, each followed by "End
  // Episode" <n> as Menu_EndEpisode logs it.
  UserStore slot(Directory dir, List<(String, int)> parts) {
    final log = EventStore('_saveslot1_id.estore');
    var id = 0;
    for (final (name, episode) in parts) {
      for (final e in shipped(name).events) {
        log.events.add(LoggedEvent(++id, e.data));
      }
      log.events.add(
        LoggedEvent(++id, [
          (
            symbolOfLua('End Episode'),
            [LoggedValue.number(episode.toDouble())],
          ),
        ]),
      );
    }
    log.lastEventId = id;
    File('${dir.path}/estores/_saveslot1_id.estore.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(log.toJson()));
    File('${dir.path}/store.json').writeAsStringSync(
      jsonEncode({
        'created': ['_saveslot1_id.estore'],
        'locations': <String, String>{},
        'children': {},
      }),
    );
    return UserStore(dir.path);
  }

  test('a slot that finished Ep101 to Ep105 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101A', 1),
      ('generatedLog102B', 2),
      ('generatedlog103B', 3),
      ('generatedLog104B', 4),
      ('generatedLog105A', 5),
    ]);
    final (s, used) = ep106('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(q(s, 'LogicGet("Episode 104 - Took Cake")'), 'true');
    expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
  }, skip: skip);
}
