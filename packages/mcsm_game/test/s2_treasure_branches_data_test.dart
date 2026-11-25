@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/oracle_events/branch_replay.dart';
import '../tool/oracle_events/compare.dart';
import '../tool/oracle_events/event_log_dump.dart';

/// The treasure room from its debug start to the scene's end on every
/// branch: each reference branch's recorded route (debug_run.dart
/// `--choose=n,n,n,n`) replayed with the audio bridge against the
/// exe's event log of the same choices (the harness's branch script,
/// areas/s2.md "How to check it"): every kind on the exe's frames, the scene's end on
/// its frame and the save slot's event log as the exe wrote it
/// (areas/s2.md "Playback").
void main() {
  final slice =
      Platform.environment['MCSM_S2_SLICE'] ??
      convertedSlice('adv_orderHallTreasureRoom201', season: 's2');
  final ref =
      Platform.environment['MCSM_S2C_REF'] ?? mcsmPath('reference/s2c/current');
  final manifest = File('$slice/manifest.json');
  final branches = Directory(ref).existsSync()
      ? [
          for (final d in Directory(ref).listSync().whereType<Directory>())
            if (File('${d.path}/route.jsonl').existsSync() &&
                File('${d.path}/oracle_events.jsonl').existsSync())
              d.path,
        ]
      : <String>[];
  branches.sort();
  final skip = !manifest.existsSync()
      ? 'no S2 slice at $slice'
      : !manifest.readAsStringSync().contains('ui_dialog.scene')
      ? 'the S2 slice lacks the added scenes (--add-scenes)'
      : branches.isEmpty
      ? 'no S2c branch references in $ref'
      : false;
  final names = manifest.existsSync()
      ? (jsonDecode(
                  File(
                    sliceFile(slice, 'audio/events.json'),
                  ).readAsStringSync(),
                )
                as Map)
            .cast<String, String>()
      : const <String, String>{};
  const anchor = 'env_orderHallTreasureRoom_intro_cs_Enter_1.chore';

  for (final dir in branches.isEmpty ? [''] : branches) {
    final name = dir.split('/').last;
    test('$name: every kind on the exe\'s frames to the scene\'s end, and '
        'the slot\'s event log', () {
      final run = replayRoute(slice, '$dir/route.jsonl');
      expect(run.sliceEnded, isNotNull, reason: 'the scene ends');
      final oracleLines = readJsonLines('$dir/oracle_events.jsonl');
      final oracle = oracleEvents(oracleLines, anchor, names);
      final port = portEvents(run.lines, anchor);
      // Every kind but those reported apart (chore ends, stops, footsteps
      // and the first mix events, compare.dart's informationalKinds).
      for (final r in compareLogs(oracle, port)) {
        if (informationalKinds.contains(r.kind)) continue;
        if (r.kind != 'scene_close') {
          expect(r.matched, isNotEmpty, reason: r.kind);
        }
        expect(r.onlyOracle, isEmpty, reason: '${r.kind}: exe only');
        expect(r.onlyPort, isEmpty, reason: '${r.kind}: port only');
        expect(r.late(1 / 60), isEmpty, reason: '${r.kind}: off by a frame');
      }
      final exe = exeEventLog(oracleLines);
      expect(exe, isNotNull, reason: 'the exe\'s scene_end');
      expect(
        compareEventLogs(exe!, (jsonDecode(run.eventLog) as Map).cast()),
        isEmpty,
      );
    }, skip: skip);
  }
}
