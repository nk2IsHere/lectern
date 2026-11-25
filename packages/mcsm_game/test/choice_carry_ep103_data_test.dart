@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep103 =
    Platform.environment['MCSM_EP103_SLICE'] ??
    convertedSlice('ep103', season: 's1');

/// The Ep102 → Ep103 choice hand-over (docs/formats/lua-and-resdesc.md
/// "Episode boot"): Ep103's persistent.prop reads "Episode 102 - Fell into
/// Maze" and "Episode 101 - Build Choice" (a Map of values to expressions)
/// besides Ep101's keys, from the shipped generatedLog101/102A/B for the
/// episodes the slot skipped and from the slot's own log for the ones it
/// finished.
void main() {
  final hasSlice = File(
    sliceFile(_ep103, 'estores/generatedLog102A.estore.json'),
  ).existsSync();
  final skip = hasSlice ? false : 'no Ep103 slice with estores/';

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep103(String choices, {UserStore? store}) {
    final s = GameSession(_ep103, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft103', choices: choices);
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
            sliceFile(_ep103, 'estores/$name.estore.json'),
          ).readAsStringSync(),
        )
        as Map,
  );

  test('the shipped sets: Fell into Maze, Build Choice, Saved Petra', () {
    for (final (set, maze, build, petra) in [
      ('A', 'false', 'Creeper', 'true'),
      ('B', 'true', 'Enderman', 'false'),
    ]) {
      final (s, used) = ep103(set);
      expect(used, set);
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1,2',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101 and Ep102',
      );
      expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), maze);
      expect(q(s, 'LogicGet("Episode 101 - Build Choice")'), build);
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

  test('a slot that finished Ep101 and Ep102 reads its own log', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [('generatedLog101B', 1), ('generatedLog102B', 2)]);
    final (s, used) = ep103('random', store: store);
    expect(used, 'save');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
    expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'true');
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'false');
  }, skip: skip);

  test('a slot that finished only Ep101 gets Ep102 from a shipped set', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = slot(dir, [('generatedLog101A', 1)]);
    final (s, used) = ep103('B', store: store);
    expect(used, 'B');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), ',2');
    // Ep101 from the slot (set A's choices), Ep102 from generatedLog102B.
    expect(q(s, 'LogicGet("Episode 101 - Saved Petra")'), 'true');
    expect(q(s, 'LogicGet("Episode 102 - Fell into Maze")'), 'true');
  }, skip: skip);
}
