// Compares the exe's event log with a session's (usage: --help).
import 'dart:convert';
import 'dart:io';

import 'oracle_events/compare.dart';
import 'oracle_events/event_log_dump.dart';
import 'oracle_events/segments.dart';

const _usage = '''
The exe's event log (the S2 harness's events.log) against a session's
runtime log (events.jsonl): chores, lines, sounds and scenes, kind by kind,
in order from the anchor (a chore's first start or a scene's last open), with the largest time
difference of each kind's matched pairs.

dart run tool/oracle_events.dart <oracle events.jsonl> <port events.jsonl>
    <slice> --anchor=<chore|scene> [--until=<s>] [--until-close=<scene>]
    [--ignore=<kind>:<name>,…] [--segments=<set>] [--tol=<s>] [--list]
    [--eventlog=<eventlog.json>]

--until: compare up to this many seconds after the anchor.
--until-close: compare up to the frame a scene closes (a swap to the next
    location: the frames after it follow the next scene's loads).
--ignore: <kind>:<name>,… left out on both sides (a scene_close the swap's
    load-dependent frame puts on either side of the anchor).
--segments=<set>: a multi-scene run scene by scene (oracle_events/
    segments.dart: ep201-newgame), each segment's differences listed in the
    form a reference's residuals.txt takes.
--tol: the time a matched pair may differ by (default half a frame, 1/60 s:
    the exe's times are float, so the same frame can differ by 1e-5 s).
--list: print every unmatched event and every pair over --tol.
--eventlog: the session's event logs (debug_run.dart's eventlog.json)
    against the slot log the exe's `scene_end` event holds (the branch
    script, research/2026-11-03/s2c4/treasure-branch.txt).
''';

void main(List<String> args) {
  if (args.contains('--help') || args.length < 3) {
    stdout.write(_usage);
    return;
  }
  String? opt(String name) {
    for (final a in args) {
      if (a.startsWith('--$name=')) return a.substring(name.length + 3);
    }
    return null;
  }

  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final anchor = opt('anchor') ?? '';
  final until = double.tryParse(opt('until') ?? '') ?? double.infinity;
  final tol = double.tryParse(opt('tol') ?? '') ?? 1 / 60;
  final names =
      (jsonDecode(File('${pos[2]}/audio/events.json').readAsStringSync())
              as Map)
          .cast<String, String>();
  final oracleLines = readJsonLines(pos[0]);
  if (segmentSets[opt('segments')] case final segments?) {
    final portLines = readJsonLines(pos[1]);
    var same = true;
    for (final seg in segments) {
      final diffs = segmentDifferences(
        seg.name,
        seg.compare(oracleLines, portLines, names),
      );
      same &= diffs.isEmpty;
      stdout.writeln('${seg.name}: ${diffs.length} differences');
      for (final d in diffs) {
        stdout.writeln('  $d');
      }
    }
    stdout.writeln(same ? 'SAME' : 'DIFFERENT');
    exitCode = same ? 0 : 1;
    return;
  }
  var oracle = oracleEvents(oracleLines, anchor, names);
  var port = portEvents(readJsonLines(pos[1]), anchor);
  if (opt('until-close') case final scene?) {
    oracle = untilClose(oracle, scene);
    port = untilClose(port, scene);
  }
  // --ignore=<kind>:<name>,…: events left out on both sides.
  final ignored = {
    for (final i in (opt('ignore') ?? '').split(','))
      if (i.contains(':')) i.toLowerCase(),
  };
  bool keep(LogEvent e) => !ignored.contains('${e.kind}:${e.name}');
  oracle = oracle.where(keep).toList();
  port = port.where(keep).toList();
  final reports = compareLogs(oracle, port, until: until);
  var ok = true;
  for (final r in reports) {
    final late = r.late(tol).length;
    final same = r.onlyOracle.isEmpty && r.onlyPort.isEmpty && late == 0;
    if (!informationalKinds.contains(r.kind)) ok &= same;
    stdout.writeln(
      '${r.kind.padRight(12)} matched ${r.matched.length}, exe only '
      '${r.onlyOracle.length}, port only ${r.onlyPort.length}, over tol '
      '$late, max dt ${(r.maxDt * 30).toStringAsFixed(2)} frames'
      '${same
          ? ''
          : informationalKinds.contains(r.kind)
          ? '  (info)'
          : '  DIFF'}',
    );
    if (!args.contains('--list')) continue;
    for (final e in r.onlyOracle) {
      stdout.writeln('  exe  only $e');
    }
    for (final e in r.onlyPort) {
      stdout.writeln('  port only $e');
    }
    for (final (a, b) in r.late(tol)) {
      stdout.writeln(
        '  late ${b.name}: exe ${a.t.toStringAsFixed(3)} port '
        '${b.t.toStringAsFixed(3)}',
      );
    }
  }
  if (opt('eventlog') case final path?) {
    final exe = exeEventLog(oracleLines);
    final diffs = exe == null
        ? ['the exe\'s log has no scene_end']
        : compareEventLogs(
            exe,
            (jsonDecode(File(path).readAsStringSync()) as Map).cast(),
          );
    ok &= diffs.isEmpty;
    final offsets = exe == null
        ? const <int>[]
        : eventLogIdOffsets(
            exe,
            (jsonDecode(File(path).readAsStringSync()) as Map).cast(),
          );
    stdout.writeln(
      'event log    ${diffs.isEmpty ? 'same' : '${diffs.length} differences  DIFF'}'
      '${offsets.isEmpty ? '' : ', exe ids ahead by ${offsets.first} to ${offsets.last}'}',
    );
    if (args.contains('--list')) {
      for (final d in diffs) {
        stdout.writeln('  $d');
      }
    }
  }
  stdout.writeln(ok ? 'SAME' : 'DIFFERENT');
  exitCode = ok ? 0 : 1;
}
