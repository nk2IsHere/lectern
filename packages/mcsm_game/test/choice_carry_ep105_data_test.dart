@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep105 =
    Platform.environment['MCSM_EP105_SLICE'] ??
    convertedSlice('ep105', season: 's1');

/// The Ep104 → Ep105 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep105 has no recap; its first script JungleFortressNight
/// calls PersistentLogic_SetGameLogic, which reads persistent.prop's
/// Minecraft105 keys ("Episode 104 - Lukas Left", "Lukas Pissed", "Took
/// Cake" and the "Armor Choice" map "1"…"8") besides the earlier episodes'
/// keys, from the shipped generatedLog101…104A/B for the episodes the slot
/// skipped and from the slot's own log for the ones it finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep105, 'estores/generatedLog104A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep105 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep105(String choices, {UserStore? store}) {
    final s = GameSession(_ep105, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft105', choices: choices);
    s.controls.focused = true;
    // Past JungleFortressNight's PersistentLogic_SetGameLogic.
    while (s.runtime.time < 3) {
      s.tick(1 / 30);
    }
    return (s, used);
  }

  EventStore shipped(String name) => EventStore.fromJson(
    jsonDecode(
          File(
            sliceFile(_ep105, 'estores/$name.estore.json'),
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

  test('the shipped 104 logs hold the nodes persistent.prop names', () {
    // persistent.prop's Minecraft105 entries.
    const left = 'C73C5FC3-E205-4B31-9DF1-778F6D3E1782';
    const pissed = '2D240827-02A4-4BF2-9800-01609A43B4D4';
    const cake = 'D39D9658-ED9D-491E-9465-3C3E40FE6462';
    // "Armor Choice" "3" (the map's other values are in neither log).
    const armor3 = 'F908A0E1-D1A5-4911-9E0B-1FFFBD912B9C';
    const armor1 = 'F966EB56-30B2-4C00-BA5E-04DBE9A5FE38';
    final a = shipped('generatedLog104A'), b = shipped('generatedLog104B');
    expect(
      [
        for (final n in [left, pissed, cake, armor3, armor1]) logged(a, n),
      ],
      [false, false, false, true, false],
    );
    expect(
      [
        for (final n in [left, pissed, cake, armor3, armor1]) logged(b, n),
      ],
      [true, true, true, true, false],
    );
  }, skip: skip);

  test('the shipped sets: Lukas, the cake, the armor, earlier keys', () {
    for (final (set, left, pissed, cake, magnus, maze, petra, build) in [
      ('A', 'false', 'false', 'false', 'false', 'false', 'true', 'Creeper'),
      ('B', 'true', 'true', 'true', 'true', 'true', 'false', 'Enderman'),
    ]) {
      final (s, used) = ep105(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2,3,4',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 to Ep104',
      );
      expect(q(s, 'LogicGet("Episode 104 - Lukas Left")'), left);
      expect(q(s, 'LogicGet("Episode 104 - Lukas Pissed")'), pissed);
      expect(q(s, 'LogicGet("Episode 104 - Took Cake")'), cake);
      expect(q(s, 'LogicGet("Episode 104 - Armor Choice")'), '3');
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

  test('a slot that finished Ep101 to Ep104 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101A', 1),
      ('generatedLog102B', 2),
      ('generatedlog103B', 3),
      ('generatedLog104B', 4),
    ]);
    final (s, used) = ep105('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(q(s, 'LogicGet("Episode 104 - Lukas Left")'), 'true');
    expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'true');
    expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
  }, skip: skip);

  test('a slot that finished Ep101 to Ep103 gets Ep104 from a shipped set', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101B', 1),
      ('generatedLog102A', 2),
      ('generatedlog103B', 3),
    ]);
    final (s, used) = ep105('A', store: store);
    expect(used, 'A');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), ',4');
    // Ep101–103 from the slot (B, A, B), Ep104 from generatedLog104A.
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'false');
    expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'false');
    expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'true');
    expect(q(s, 'LogicGet("Episode 104 - Lukas Left")'), 'false');
    expect(q(s, 'LogicGet("Episode 104 - Took Cake")'), 'false');
  }, skip: skip);
}
