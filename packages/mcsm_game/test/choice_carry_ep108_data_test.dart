@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep108 =
    Platform.environment['MCSM_EP108_SLICE'] ??
    convertedSlice('ep108', season: 's1');

/// The Ep107 → Ep108 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep108 starts with the PreviouslyOn recap; the boot's
/// PersistentLogic_SetGameLogic reads persistent.prop's Minecraft108 keys
/// ("Episode 107 - Harper Going Back to Crown Mesa", "Episode 107 - Saved
/// Petra", "Episode 106 - Teamwork Makes the Dream Work" and the maps
/// "Episode 107 - Potion Choice", "Episode 107 - Redstone Heart Appraisal"
/// and "Episode 101 - Chickens or Zombies") besides the earlier episodes'
/// keys, from the shipped generatedLog101…107A/B for the episodes the slot
/// skipped and from the slot's own log for the ones it finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep108, 'estores/generatedLog107A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep108 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep108(String choices, {UserStore? store}) {
    final s = GameSession(_ep108, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft108', choices: choices);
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
            sliceFile(_ep108, 'estores/$name.estore.json'),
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

  test('the shipped 107 logs: Harper, Petra, the potion', () {
    // persistent.prop's Minecraft108 keys.
    const harper = 'FAAA89A3-3233-4AFC-BDBD-C9881DF418C6';
    const petra = 'C19253CF-AAD7-4953-9105-1F0B2480AD55';
    const speed = '6FA11A50-90D4-40F0-95EE-A7C6ED66D24F';
    const invisibility = 'E3A6ECD4-6C95-4E8E-80A0-C4B3486A9404';
    final a = shipped('generatedLog107A'), b = shipped('generatedLog107B');
    expect(a.events.length, greaterThan(1000));
    expect(b.events.length, greaterThan(1000));
    expect(logged(a, harper), isFalse);
    expect(logged(b, harper), isTrue);
    expect(logged(a, petra), isFalse);
    expect(logged(b, petra), isTrue);
    expect(logged(a, speed), isTrue);
    expect(logged(b, invisibility), isTrue);
  }, skip: skip);

  test('the shipped sets: the Ep107 keys and earlier keys', () {
    for (final (
          set,
          harper,
          petra107,
          potion,
          appraisal,
          teamwork,
          chickens,
          pumpkin,
          magnus,
          petra,
        )
        in [
          (
            'A',
            'false',
            'false',
            'Speed',
            '',
            'true',
            'Neither',
            'true',
            'false',
            'true',
          ),
          (
            'B',
            'true',
            'true',
            'Invisibility',
            'Elaborate',
            'false',
            'Zombies',
            'false',
            'true',
            'false',
          ),
        ]) {
      final (s, used) = ep108(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2,3,4,5,6,7',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 to Ep107',
      );
      expect(
        q(s, 'LogicGet("Episode 107 - Harper Going Back to Crown Mesa")'),
        harper,
      );
      expect(q(s, 'LogicGet("Episode 107 - Saved Petra")'), petra107);
      expect(q(s, 'LogicGet("Episode 107 - Potion Choice")'), potion);
      // 107A answers none of the appraisal's four options: the map's
      // string is left empty.
      expect(
        q(s, 'LogicGet("Episode 107 - Redstone Heart Appraisal")'),
        appraisal,
      );
      expect(
        q(s, 'LogicGet("Episode 106 - Teamwork Makes the Dream Work")'),
        teamwork,
      );
      expect(q(s, 'LogicGet("Episode 101 - Chickens or Zombies")'), chickens);
      expect(q(s, 'LogicGet("Episode 106 - Slashed White Pumpkin")'), pumpkin);
      expect(q(s, 'LogicGet("Episode 103 - Chose Magnus")'), magnus);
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

  test('a slot that finished Ep101 to Ep107 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [
      ('generatedLog101A', 1),
      ('generatedLog102B', 2),
      ('generatedlog103B', 3),
      ('generatedLog104B', 4),
      ('generatedLog105A', 5),
      ('generatedLog106B', 6),
      ('generatedLog107B', 7),
    ]);
    final (s, used) = ep108('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(
      q(s, 'LogicGet("Episode 107 - Harper Going Back to Crown Mesa")'),
      'true',
    );
    expect(q(s, 'LogicGet("Episode 107 - Potion Choice")'), 'Invisibility');
    expect(
      q(s, 'LogicGet("Episode 106 - Teamwork Makes the Dream Work")'),
      'false',
    );
    expect(q(s, 'LogicGet("Episode 105 - Destroyed Lava House")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Chickens or Zombies")'), 'Neither');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
  }, skip: skip);
}
