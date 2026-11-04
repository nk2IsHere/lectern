// A session's event logs as JSON, the stored events by the tags S2's
// EventLog.lua logs, for comparison with the exe's (the branch script's
// `scene_end` event, which queries the slot's log tag by tag).
import 'dart:convert';

import 'package:mcsm_game/mcsm_game.dart';

/// EventLog.lua's mEventTags, in its order (the branch script's query
/// order), then the tags a new game's menus add or log to the slot (the
/// save file creator's and Episode Select's).
const eventLogTags = [
  'Executing Dialog Node',
  'Begin Episode',
  'End Episode',
  'Save Serial',
  'Debug',
  'Dialog Choice',
  'Dialog Choice Time',
  'Dialog Choice Timeout',
  'Start Scene',
  'Start Scene Save',
  'End Scene',
  'Checkpoint',
  'Death',
  'Previous Game Data Begin',
  'Previous Game Data End',
  'Save File Start Story',
  'Save File Creator Button Executed',
  'Episodes Menu Player Command',
];

/// Each named log: its name, store and, tag by tag in [eventLogTags]' order
/// as QueryEventLog answers one tag, `{id, tag, data}` per stored value
/// (a Symbol as its hex CRC, a number as itself).
String eventLogDump(EventLogger logger) {
  final logs = [
    for (final log in logger.logs.values)
      {
        'name': log.name,
        'store': log.store.name,
        'lastEventId': log.store.lastEventId,
        'events': [
          for (final tag in eventLogTags)
            for (final (id, _, v) in logger.query(log.store, [
              (symbolOfLua(tag), null),
            ]))
              {
                'id': id,
                'tag': tag,
                'data': v.kind == 0 ? v.toString() : v.value,
              },
        ],
      },
  ];
  return const JsonEncoder.withIndent(' ').convert({'logs': logs});
}

/// The exe's slot log in [oracleLines] (its QueryEventLog answers: `{id,
/// tag, kind, data}`, a Symbol's data as `symbol: "<unsigned decimal
/// CRC>"`, a number's as Lua's `tostring`): the run's end query when it
/// made one (a run past scene swaps, which load the next location's script
/// as the session's end dump sees it, areas/s2.md "How to check it"), else
/// the branch script's first `scene_end`; null when it has neither.
Map<String, Object?>? exeEventLog(Iterable<Map<String, Object?>> oracleLines) {
  Map<String, Object?>? end, last;
  for (final e in oracleLines) {
    if (e['type'] == 'scene_end') end ??= (e['log'] as Map?)?.cast();
    if (e['type'] == 'slot_log') last = (e['log'] as Map?)?.cast();
  }
  return last ?? end;
}

/// The differences between the exe's slot log ([exe], [exeEventLog]) and
/// the session's ([port], [eventLogDump] decoded): the same events in the
/// same order of id, tag by tag, with the same data (a number to the 14
/// significant digits of Lua's `tostring`). The ids themselves are left
/// out: the exe numbers engine-side events the port does not make, so its
/// ids run ahead of the port's ([eventLogIdOffsets]).
List<String> compareEventLogs(
  Map<String, Object?> exe,
  Map<String, Object?> port,
) {
  final logs = (port['logs'] as List).cast<Map>();
  if (logs.length != 1) return ['the session has ${logs.length} event logs'];
  if (exe['active'] != true) return ['the exe\'s slot log is not active'];
  final (a, b) = _byId(exe, logs.single);
  final out = <String>[];
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : null;
    final y = i < b.length ? b[i] : null;
    if (x == null || y == null) {
      out.add(
        x == null
            ? 'port only ${y!['tag']} ${y['data']}'
            : 'exe only ${x['tag']} ${x['data']}',
      );
      continue;
    }
    if (x['tag'] != y['tag'] ||
        !_sameData(
          '${x['data']}',
          y['data'],
          x['tag'] == 'Dialog Choice Time',
        )) {
      out.add('exe ${x['tag']} ${x['data']} | port ${y['tag']} ${y['data']}');
    }
  }
  return out;
}

/// Each matched event's exe id less the port's, in id order.
List<int> eventLogIdOffsets(
  Map<String, Object?> exe,
  Map<String, Object?> port,
) {
  final (a, b) = _byId(exe, (port['logs'] as List).cast<Map>().single);
  return [
    for (var i = 0; i < a.length && i < b.length; i++)
      (a[i]['id'] as num).toInt() - (b[i]['id'] as num).toInt(),
  ];
}

(List<Map>, List<Map>) _byId(Map<String, Object?> exe, Map port) {
  int id(Map e) => (e['id'] as num).toInt();
  final a = [for (final e in (exe['events'] as List).cast<Map>()) e]
    ..sort((x, y) => id(x).compareTo(id(y)));
  final b = [for (final e in (port['events'] as List).cast<Map>()) e]
    ..sort((x, y) => id(x).compareTo(id(y)));
  return (a, b);
}

/// A choice's time is a difference of two float total times, whose size
/// counts the time since the engine started, menus included, which a new
/// game's session sets: it is the same within the float spacing of a total
/// time up to 1024 s ([time]).
bool _sameData(String exe, Object? port, [bool time = false]) {
  final sym = RegExp(r'^symbol: "(\d+)"$').firstMatch(exe);
  if (sym != null) {
    return port is String &&
        BigInt.parse(port, radix: 16) == BigInt.parse(sym.group(1)!);
  }
  final x = double.tryParse(exe);
  if (x == null || port is! num) return false;
  final y = port.toDouble();
  if (time && (x - y).abs() <= 1 / 16384) return true;
  return y == x ||
      (x - y).abs() <= 1e-13 * y.abs().clamp(1e-300, double.infinity);
}
