@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/oracle_events/branch_replay.dart';
import '../tool/oracle_events/compare.dart';
import '../tool/oracle_events/event_log_dump.dart';
import '../tool/oracle_events/segments.dart';
import 'support/references.dart';

/// A new game of Ep201 from the menu's Start through the recap and the
/// treasure room to BeaconTown, on every branch of the treasure room's
/// choices, and on through BeaconTown's free walk to the caves: each
/// reference run's recorded route (debug_run.dart `--episode --stop=<script>
/// --fixed-idles --choose=…`, with its drive script for the free walk)
/// replayed with the audio bridge against the exe's event log of the same
/// run, scene by scene (segments.dart): every kind on the exe's frames but
/// the residuals the branch's `residuals.txt` names (load-dependent starts),
/// and the save slot's event log as the exe wrote it (areas/s2.md "Episode
/// 201", "How to check it"). The routes and the exe's events are the fixture
/// `test/fixtures/ep201_new_game/`, whose `source.json` gives the oracle run.
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final refs = References('ep201_new_game');
  final manifest = overlayGameFile(slice, 'manifest.json');
  final skip = manifest == null ? 'no Ep201 slice at $slice' : false;
  final names = manifest != null
      ? (jsonDecode(sliceGameFile(slice, 'audio/events.json')!.readAsString())
                as Map)
            .cast<String, String>()
      : const <String, String>{};

  // Every reference's replay starts with the first test, side by side.
  late final replays = replayRoutes(slice, [
    for (final r in refs.runs) refs.route(r),
  ]);
  for (final name in refs.runs) {
    test('$name: each scene on the exe\'s frames, and the slot\'s event '
        'log', () async {
      final run = await replays[refs.route(name)]!;
      final oracleLines = readJsonLines(refs.oracle(name));
      final residuals = {
        for (final l
            in refs.file(name, 'residuals.txt')?.readAsLinesSync() ??
                const <String>[])
          if (l.trim().isNotEmpty && !l.startsWith('#')) l,
      };
      // A reference past BeaconTown names its segment set in segments.txt.
      final set =
          refs.file(name, 'segments.txt')?.readAsStringSync().trim() ??
          'ep201-newgame';
      expect(segmentSets[set], isNotNull, reason: 'segment set $set');
      for (final seg in segmentSets[set]!) {
        final reports = seg.compare(oracleLines, run.lines, names);
        for (final r in reports) {
          if (informationalKinds.contains(r.kind)) continue;
          if (r.kind.startsWith('line') || r.kind == 'chore_start') {
            expect(r.matched, isNotEmpty, reason: '${seg.name} ${r.kind}');
          }
        }
        final diffs = segmentDifferences(seg.name, reports);
        expect(
          diffs.where((d) => !residuals.contains(d)),
          isEmpty,
          reason: '${seg.name}: differences residuals.txt does not name',
        );
      }
      final exe = exeEventLog(oracleLines);
      expect(exe, isNotNull, reason: 'the exe\'s slot log');
      expect(
        compareEventLogs(exe!, (jsonDecode(run.eventLog) as Map).cast()),
        isEmpty,
      );
    }, skip: skip);
  }
}
