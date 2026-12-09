@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101_male', season: 's1');
final _ep102 =
    Platform.environment['MCSM_EP102_SLICE'] ??
    convertedSlice('ep102_male', season: 's1');

/// The Ep101 → Ep102 choice hand-over (docs/formats/engine-api.md "Event
/// logs"): the save slot's event log is recorded during play and kept in
/// the user store; Ep102's Lua reads it, or a shipped generated log when the
/// slot skipped Ep101.
void main() {
  final hasLogs =
      (sliceGameFile(_ep102, 'estores/generatedLog101A.estore.json') != null);
  int crc(String hex) => BigInt.parse(hex, radix: 16).toSigned(64).toInt();
  final ellieBranch = crc('fb9768eb958e8994');
  final magnusBranch = crc('eca2e5657b8a89fd');
  final edn = symbolOfLua('Executing Dialog Node');

  String q(GameSession s, String expr) {
    final r = s.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  (GameSession, String?) ep102(String choices, {UserStore? store}) {
    final s = GameSession(_ep102, timeSeed: fixedTimeSeed, store: store);
    final used = s.bootEpisode('Minecraft102', choices: choices);
    s.controls.focused = true;
    // Past PersistentLogic_SetGameLogic and the recap's Ellie/Magnus
    // conditional (60 s).
    while (s.runtime.time < 70) {
      s.tick(1 / 30);
    }
    return (s, used);
  }

  Set<int> nodes(GameSession s) => {
    for (final e in s.events.store('_saveslot1_id.estore')!.events)
      for (final v in e.valuesOf(edn) ?? const <LoggedValue>[]) v.value as int,
  };

  test('the shipped sets: Chose Ellie and the recap branch follow them', () {
    for (final (set, ellie) in [('A', false), ('B', true)]) {
      final (s, used) = ep102(set);
      expect(used, set);
      expect(q(s, 'LogicGet("Episode 101 - Chose Ellie")'), '$ellie');
      expect(
        q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'),
        ',1',
        reason: 'Menu_EpisodeSelect_GenerateChoices skips Ep101',
      );
      final n = nodes(s);
      expect(n.contains(ellieBranch), ellie, reason: set);
      expect(n.contains(magnusBranch), !ellie, reason: set);
    }
  }, skip: hasLogs ? false : 'the Ep102 slice has no estores/ (reslice)');

  test('a slot that finished Ep101 reads its own log, not a shipped set', () {
    final dir = Directory.systemTemp.createTempSync('mcsm_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    // The slot's log: set B's events, then "End Episode" 1 (Menu_EndEpisode).
    final b = EventStore.fromJson(
      jsonDecode(
            sliceGameFile(
              _ep102,
              'estores/generatedLog101B.estore.json',
            )!.readAsString(),
          )
          as Map,
    );
    final slot = b.copy('_saveslot1_id.estore')
      ..events.add(
        LoggedEvent(b.lastEventId + 1, [
          (symbolOfLua('End Episode'), [const LoggedValue.number(1)]),
        ]),
      )
      ..lastEventId = b.lastEventId + 1;
    File('${dir.path}/estores/_saveslot1_id.estore.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(slot.toJson()));
    File('${dir.path}/store.json').writeAsStringSync(
      jsonEncode({
        'created': ['_saveslot1_id.estore'],
        'locations': <String, String>{},
        'children': {},
      }),
    );
    // `random` (the menu's offer) finds no skipped episode.
    final (s, used) = ep102('random', store: UserStore(dir.path));
    expect(used, 'save');
    expect(q(s, 'LogicGet("Episode 101 - Chose Ellie")'), 'true');
    expect(q(s, 'SaveLoad_GetSlotValue("Episodes Skipped")'), '');
  }, skip: hasLogs ? false : 'the Ep102 slice has no estores/ (reslice)');

  test(
    'Ep101 play logs into the slot, saved with the store',
    () {
      final dir = Directory.systemTemp.createTempSync('mcsm_store');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = GameSession(
        _ep101,
        timeSeed: fixedTimeSeed,
        store: UserStore(dir.path),
      );
      expect(a.bootEpisode('Minecraft101'), isNull);
      a.controls.focused = true;
      while (a.runtime.time < 5) {
        a.tick(1 / 30);
      }
      // The prologue's checkpoint saved the slot's log (OnSave: "Save
      // Serial", EventLog_Save).
      final f = File('${dir.path}/estores/_saveslot1_id.estore.json');
      expect(f.existsSync(), isTrue);
      final saved = EventStore.fromJson(
        jsonDecode(f.readAsStringSync()) as Map,
      );
      final keys = [for (final e in saved.events) e.data.first.$1];
      expect(keys.first, symbolOfLua('Begin Episode'));
      expect(
        saved.events.first.data.first.$2.single.value,
        symbolOfLua('Minecraft101'),
      );
      expect(keys, contains(edn));
      expect(keys, contains(symbolOfLua('Save Serial')));
      // TheEnd's first nodes, as generatedLog101A/B log them.
      final first = [
        for (final e in saved.events)
          if (e.valuesOf(edn) case final v?) v.single.value as int,
      ].take(3);
      expect(first, [
        for (final h in [
          '74d47db52dd9d10b',
          '29d825585e7e3c46',
          '9c366bd4300a97d6',
        ])
          crc(h),
      ]);
    },
    skip: overlayGameFile(_ep101, 'manifest.json') == null
        ? 'no Ep101 slice at $_ep101'
        : false,
  );
}
