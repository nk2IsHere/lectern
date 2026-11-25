@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep107 =
    Platform.environment['MCSM_EP107_SLICE'] ??
    convertedSlice('ep107', season: 's1');

/// The Ep106 → Ep107 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep107 starts with the PreviouslyOn recap; the boot's
/// PersistentLogic_SetGameLogic reads persistent.prop's Minecraft107 keys
/// ("Episode 106 - Slashed White Pumpkin" and the "Episode 105 - Potion
/// Choice" map) besides the earlier episodes' keys, from the shipped
/// generatedLog101…106A/B for the episodes the slot skipped and from the
/// slot's own log for the ones it finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep107, 'estores/generatedLog106A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep107 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep107(String choices, {UserStore? store}) {
    final s = GameSession(_ep107, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft107', choices: choices);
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
            sliceFile(_ep107, 'estores/$name.estore.json'),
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

  test('the shipped 106 logs: the pumpkin', () {
    // persistent.prop's Minecraft107 "Episode 106 - Slashed White Pumpkin".
    const pumpkin = 'CC46A679-6DB5-41A4-838B-2805D8FF3B47';
    final a = shipped('generatedLog106A'), b = shipped('generatedLog106B');
    expect(a.events.length, greaterThan(1000));
    expect(b.events.length, greaterThan(1000));
    expect(logged(a, pumpkin), isTrue);
    expect(logged(b, pumpkin), isFalse);
  }, skip: skip);

  test('the shipped sets: the Ep106 keys and earlier keys', () {
    for (final (set, pumpkin, lava, magnus, maze, petra, build, cake) in [
      ('A', 'true', 'true', 'false', 'false', 'true', 'Creeper', 'false'),
      ('B', 'false', 'false', 'true', 'true', 'false', 'Enderman', 'true'),
    ]) {
      final (s, used) = ep107(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2,3,4,5,6',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 to Ep106',
      );
      expect(q(s, 'LogicGet("Episode 106 - Slashed White Pumpkin")'), pumpkin);
      expect(q(s, 'LogicGet("Episode 105 - Potion Choice")'), 'Leaping');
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

  test('a slot that finished Ep101 to Ep106 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101A', 1),
      ('generatedLog102B', 2),
      ('generatedlog103B', 3),
      ('generatedLog104B', 4),
      ('generatedLog105A', 5),
      ('generatedLog106B', 6),
    ]);
    final (s, used) = ep107('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(q(s, 'LogicGet("Episode 106 - Slashed White Pumpkin")'), 'false');
    expect(q(s, 'LogicGet("Episode 105 - Destroyed Lava House")'), 'true');
    expect(q(s, 'LogicGet("Episode 104 - Took Cake")'), 'true');
    expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
  }, skip: skip);
}
