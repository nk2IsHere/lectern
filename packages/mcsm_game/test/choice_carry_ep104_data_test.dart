@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep104 =
    Platform.environment['MCSM_EP104_SLICE'] ??
    convertedSlice('ep104', season: 's1');

/// The Ep103 → Ep104 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep104's persistent.prop reads "Episode 103 - Chose
/// Magnus", "Let Lukas Lead" and "Said Dont Touch Pig" besides the earlier
/// episodes' keys, from the shipped generatedLog101/102/103A/B (the 103 pair
/// ships as `generatedlog103A/B`; resource names are case-blind) for the
/// episodes the slot skipped and from the slot's own log for the ones it
/// finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep104, 'estores/generatedlog103A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep104 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep104(String choices, {UserStore? store}) {
    final s = GameSession(_ep104, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft104', choices: choices);
    s.controls.focused = true;
    // Past PreviouslyOn's PersistentLogic_SetGameLogic.
    while (s.runtime.time < 3) {
      s.tick(1 / 30);
    }
    return (s, used);
  }

  EventStore shipped(String name) => EventStore.fromJson(
    jsonDecode(
          File(
            sliceFile(_ep104, 'estores/$name.estore.json'),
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

  test('the shipped 103 logs hold the nodes persistent.prop names', () {
    // persistent.prop's Minecraft104 entries: Chose Magnus, Let Lukas Lead,
    // Said Dont Touch Pig.
    const magnus = '862C85D4-DF40-499E-B30B-7835E2955298';
    const lukas = 'D5701FB4-1D46-4C88-BCAC-4C610025066E';
    const pig = 'C07F27A1-21BA-4C7A-881E-11D69D6A3161';
    final a = shipped('generatedlog103A'), b = shipped('generatedlog103B');
    expect(
      [logged(a, magnus), logged(a, lukas), logged(a, pig)],
      [false, true, false],
    );
    expect(
      [logged(b, magnus), logged(b, lukas), logged(b, pig)],
      [true, false, true],
    );
  }, skip: skip);

  test('the shipped sets: Chose Magnus, Lukas, the pig, earlier keys', () {
    for (final (set, magnus, lukas, pig, maze, petra) in [
      ('A', 'false', 'true', 'false', 'false', 'true'),
      ('B', 'true', 'false', 'true', 'true', 'false'),
    ]) {
      final (s, used) = ep104(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2,3',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 to Ep103',
      );
      expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), magnus);
      expect(q(s, 'LogicGet("Episode 103 - Let Lukas Lead")'), lukas);
      expect(q(s, 'LogicGet("Episode 103 - Said Dont Touch Pig")'), pig);
      expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), maze);
      expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), petra);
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

  test('a slot that finished Ep101 to Ep103 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101A', 1),
      ('generatedLog102B', 2),
      ('generatedlog103B', 3),
    ]);
    final (s, used) = ep104('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'true');
    expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
  }, skip: skip);

  test(
    'a slot that finished Ep101 and Ep102 gets Ep103 from a shipped set',
    () {
      final dir = Directory.systemTemp.createTempSync('mcsm_store');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = slot(dir, [
        ('generatedLog101B', 1),
        ('generatedLog102A', 2),
      ]);
      final (s, used) = ep104('A', store: store);
      expect(used, 'A');
      expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), ',3');
      // Ep101/Ep102 from the slot (B's and A's choices), Ep103 from
      // generatedlog103A.
      expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'false');
      expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'false');
      expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), 'false');
      expect(q(s, 'LogicGet("Episode 103 - Let Lukas Lead")'), 'true');
    },
    skip: skip,
  );
}
