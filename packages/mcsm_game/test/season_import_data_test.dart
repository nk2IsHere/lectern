@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A new game of S2's first episode takes a Season One save slot's choices
/// as the save file creator's Import of a local save does.
void main() {
  final slice = '${gameDir()}/ep201';
  final ready = (overlayGameFile(slice, 'manifest.json') != null);

  String q(GameSession g, String expr) {
    final r = g.lua.sm.doString('return tostring($expr)');
    return r.isEmpty ? '?' : r.first;
  }

  test('import:<n>:<store> of an empty S1 slot log leaves the slot without '
      'previous data', () {
    final s1 = Directory.systemTemp.createTempSync('mcsm_s1_store');
    addTearDown(() => s1.deleteSync(recursive: true));
    // A Season One slot log without events.
    Directory('${s1.path}/estores').createSync();
    final log = EventStore.fromJson({
      'name': '_saveslot3_id.estore',
      'lastEventId': 0,
      'pageSize': 32768,
      'events': const [],
    }, origin: 'test');
    File(
      '${s1.path}/estores/_saveslot3_id.estore.json',
    ).writeAsStringSync(jsonEncode(log.toJson()));
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
    final used = g.bootEpisode(
      g.bootEpisodeSet,
      choices: 'import:3:${s1.path}',
    );
    expect(used, 'import:3:${s1.path}');
    // An empty log imports nothing, as the game's failed import leaves the
    // slot without previous data.
    expect(
      q(
        g,
        '(function() require("SaveFileImporter.lua") return '
        'SaveFileImporter_SlotContainsPreviousGameData(SaveLoad_GetSlot()) end)()',
      ),
      'false',
    );
  }, skip: !ready);

  test('the default store\'s first Season One slot imports its nodes', () {
    final store = mcsmPath('saves/default');
    final file = File('$store/estores/_saveslot1_id.estore.json');
    if (!file.existsSync()) {
      markTestSkipped('no Season One slot log at ${file.path}');
      return;
    }
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
    g.bootEpisode(g.bootEpisodeSet, choices: 'import:1:$store');
    expect(
      q(
        g,
        '(function() require("SaveFileImporter.lua") return '
        'SaveFileImporter_SlotContainsPreviousGameData(SaveLoad_GetSlot()) end)()',
      ),
      'true',
    );
    // The slot's log holds the S1 log's dialog nodes after its own.
    final nodes = int.parse(
      q(
        g,
        '(function() require("EventLog.lua") return '
        '#QueryEventLog(EventLog_GetLogName(SaveLoad_GetSlot()), '
        '{{tag = "Executing Dialog Node"}}) end)()',
      ),
    );
    expect(nodes, greaterThan(10));
  }, skip: !ready);
}
