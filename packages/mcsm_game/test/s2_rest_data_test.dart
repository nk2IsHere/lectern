@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/oracle_events/branch_replay.dart';
import '../tool/oracle_events/compare.dart';

/// Ep201 past CaveWonders from the shipped debug menu's starts: each
/// reference run's recorded route (debug_run.dart from a debug start with
/// the rest drive, areas/s2.md "Episode 201") replayed against
/// the exe's event log of the same drive, segment by segment from each
/// segment's anchor chore: every line starts and ends on the exe's frame
/// and in its order, and the segment's cutscene and dialog chores start on
/// it (areas/s2.md "Past CaveWonders"). A reference is a folder of
/// `$MCSM_DATA/reference/s2g/rest` with route.jsonl, oracle_events.jsonl and
/// segments.json (`[{"anchor": <chore>, "until": <s after it>}, …]`).
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201', season: 's2');
  final ref =
      Platform.environment['MCSM_S2G_REST_REF'] ??
      mcsmPath('reference/s2g/rest');
  final manifest = File('$slice/manifest.json');
  final runs = Directory(ref).existsSync()
      ? [
          for (final d in Directory(ref).listSync().whereType<Directory>())
            if (File('${d.path}/segments.json').existsSync()) d.path,
        ]
      : <String>[];
  runs.sort();
  final skip = !manifest.existsSync()
      ? 'no Ep201 slice at $slice'
      : runs.isEmpty
      ? 'no references in $ref'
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

  // Every reference's replay starts with the first test, side by side.
  late final replays = replayRoutes(slice, [
    for (final d in runs) '$d/route.jsonl',
  ]);
  for (final dir in runs.isEmpty ? [''] : runs) {
    test('${dir.split('/').last}: lines and cutscene chores on the exe\'s '
        'frames', () async {
      final run = await replays['$dir/route.jsonl']!;
      final oracleLines = readJsonLines('$dir/oracle_events.jsonl');
      final segments =
          (jsonDecode(File('$dir/segments.json').readAsStringSync()) as List)
              .cast<Map>();
      for (final s in segments) {
        final anchor = s['anchor'] as String;
        final until = (s['until'] as num).toDouble();
        final reports = compareLogs(
          oracleEvents(oracleLines, anchor, names),
          portEvents(run.lines, anchor),
          until: until,
        );
        for (final r in reports) {
          final cut = r.kind == 'chore_start';
          if (!r.kind.startsWith('line_') && !cut) continue;
          bool kept(LogEvent e) =>
              !cut || e.name.startsWith('env_') || e.name.startsWith('bg_');
          expect(r.matched, isNotEmpty, reason: '$anchor ${r.kind}');
          expect(
            [...r.onlyOracle.where(kept), ...r.onlyPort.where(kept)],
            isEmpty,
            reason: '$anchor ${r.kind}: unmatched',
          );
          expect(
            [
              for (final (a, b) in r.matched)
                if (kept(a) && (a.t - b.t).abs() > 1 / 60) '${a.name} ${a.t}',
            ],
            isEmpty,
            reason: '$anchor ${r.kind}: off the exe\'s frame',
          );
        }
      }
    }, skip: skip);
  }
}
