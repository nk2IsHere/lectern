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
/// ids run ahead of the port's ([eventLogIdOffsets]). An exe log whose dialog
/// nodes come in runs ([compactNodes], a fixture's) is compared with the
/// session's in the same form.
List<String> compareEventLogs(
  Map<String, Object?> exe,
  Map<String, Object?> port,
) {
  final logs = (port['logs'] as List).cast<Map>();
  if (logs.length != 1) return ['the session has ${logs.length} event logs'];
  if (exe['active'] != true) return ['the exe\'s slot log is not active'];
  var (a, b) = _byId(exe, logs.single);
  if (a.any((e) => e.containsKey('run'))) b = compactNodes(b);
  final out = <String>[];
  String show(Map e) => e.containsKey('run')
      ? '${e['tag']} x${e['run']} ${e['hash']}'
      : '${e['tag']} ${e['data']}';
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : null;
    final y = i < b.length ? b[i] : null;
    if (x == null || y == null) {
      out.add(x == null ? 'port only ${show(y!)}' : 'exe only ${show(x)}');
      continue;
    }
    if (x.containsKey('run') || y.containsKey('run')) {
      if (x['run'] != y['run'] || x['hash'] != y['hash']) {
        out.add('exe ${show(x)} | port ${show(y)}');
      }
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

const _node = 'Executing Dialog Node';

/// The session's [events] in id order with each run of up to 256 dialog node
/// events as one entry `{tag, run, hash}`, the run's length and the 64-bit
/// FNV-1a hash of its symbols as 16 hex digits joined by commas
/// (research/2026-12-02/references/reference_fixture.py).
List<Map> compactNodes(List<Map> events) {
  final out = <Map>[];
  final nodes = <String>[];
  void flush() {
    if (nodes.isEmpty) return;
    var h = 0xcbf29ce484222325;
    for (final c in utf8.encode(nodes.join(','))) {
      h = (h ^ c) * 0x100000001b3;
    }
    out.add({
      'tag': _node,
      'run': nodes.length,
      'hash': BigInt.from(h).toUnsigned(64).toRadixString(16).padLeft(16, '0'),
    });
    nodes.clear();
  }

  for (final e in events) {
    if (e['tag'] != _node) {
      flush();
      out.add(e);
      continue;
    }
    nodes.add(
      BigInt.parse(
        '${e['data']}',
        radix: 16,
      ).toRadixString(16).padLeft(16, '0'),
    );
    if (nodes.length == 256) flush();
  }
  flush();
  return out;
}

(List<Map>, List<Map>) _byId(Map<String, Object?> exe, Map port) {
  int id(Map e) => (e['id'] as num).toInt();
  // A fixture's exe log is in id order already and its node runs have no id.
  final exeEvents = (exe['events'] as List).cast<Map>();
  final a = exeEvents.any((e) => e.containsKey('run'))
      ? exeEvents
      : ([...exeEvents]..sort((x, y) => id(x).compareTo(id(y))));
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
