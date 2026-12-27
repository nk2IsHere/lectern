// The engine's event logs (formats/telltale/engine-api/saves.md, "Event
// logs"; the `.estore` format in formats/telltale/archives.md, "Event
// stores"): the logger
// that events from Lua (`CreateEventLogEvent`) and the dialog executor
// ("Executing Dialog Node") pass through, the named logs Lua creates over
// event stores (`EventLogCreate`), and the stores themselves — the save
// slot's `_<slot>_id.estore` in the user store, the shipped
// `generatedLog10<n><A|B>.estore` choice logs in the slice — which
// `QueryEventLog` reads. Ep102's ChoiceStats.lua reads Ep101's choices from
// them.
import 'dart:convert';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart' show hex64, symbolOfLua;

/// A logged value: a Symbol (Lua strings are logged as the Symbol of their
/// text), an int64, or a double (see formats/telltale/archives.md, "Event
/// stores").
final class LoggedValue {
  const LoggedValue.symbol(int crc) : kind = 0, value = crc;
  const LoggedValue.integer(int v) : kind = 1, value = v;
  const LoggedValue.number(double v) : kind = 2, value = v;
  final int kind;
  final Object value;

  /// The query and truncation compare: the same kind and value.
  bool sameAs(LoggedValue o) => kind == o.kind && value == o.value;

  Map<String, Object?> toJson() => switch (kind) {
    0 => {'sym': hex64(value as int)},
    1 => {'int': value},
    _ => {'num': value},
  };

  static LoggedValue? fromJson(Map j) => switch (j) {
    {'sym': final String h} => LoggedValue.symbol(_crc(h)),
    {'int': final num i} => LoggedValue.integer(i.toInt()),
    {'num': final num x} => LoggedValue.number(x.toDouble()),
    _ => null,
  };

  @override
  String toString() => switch (kind) {
    0 => hex64(value as int),
    _ => '$value',
  };
}

int _crc(String hex) => BigInt.parse(hex, radix: 16).toSigned(64).toInt();

final _eventOrigins = Expando<(String, int)>('logged event origin');

/// Where [e] was read from (a store file's origin and its index there), or
/// null for an event this run logged.
(String, int)? eventOrigin(LoggedEvent e) => _eventOrigins[e];

/// A stored event: its id in the store and the data the log kept (only the
/// keys in its tags).
class LoggedEvent {
  LoggedEvent(this.id, this.data);
  final int id;
  final List<(int, List<LoggedValue>)> data;

  /// The values of [key], or null.
  List<LoggedValue>? valuesOf(int key) {
    for (final (k, v) in data) {
      if (k == key) return v;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'data': [
      for (final (k, vs) in data)
        {
          'key': {'sym': hex64(k)},
          'values': [for (final v in vs) v.toJson()],
        },
    ],
  };

  static LoggedEvent fromJson(Map j) => LoggedEvent((j['id'] as num).toInt(), [
    for (final d in (j['data'] as List).cast<Map>())
      (
        _crc((d['key'] as Map)['sym'] as String),
        [
          for (final v in (d['values'] as List).cast<Map>())
            ?LoggedValue.fromJson(v),
        ],
      ),
  ]);
}

/// An `EventStorage`: its events in id order and the last id it gave
/// (`mLastEventID`, which keeps counting across sessions).
class EventStore {
  EventStore(this.name, {this.pageSize = 32768});
  final String name;
  int pageSize;
  int lastEventId = 0;
  final events = <LoggedEvent>[];

  /// The id of the last event before each script's start, by the script's
  /// mark (`SaveSlot.scriptMark`), and 0 for a script that began before the
  /// first event. The game does not read them.
  // alloc: once per store
  final scripts = <String, int>{};

  // alloc-cold: at a script's start and at a jump
  /// The event that [script]'s mark gives, or null when it has no mark or the
  /// game has taken that event out of the log.
  int? markOf(String script) {
    final id = scripts[script];
    return id == 0 || events.any((e) => e.id == id) ? id : null;
  }

  // alloc-cold: at a jump
  /// Deletes the events that follow the start of [script]. A log in which it
  /// did not begin stays as it is.
  void cutAt(String script) {
    final id = markOf(script);
    if (id != null) events.removeWhere((e) => e.id > id);
  }

  /// `DeleteAllEventsAfterEvent`: the first event (store order) whose [key]
  /// holds [value] gives the id; events from that id ([inclusive]) or the
  /// next one are deleted, to 0xffffffff.
  /// Not found is id 0xffffffff, so a non-inclusive cut from 0 deletes
  /// every event and an inclusive one deletes none.
  void deleteAfter(int key, LoggedValue value, {bool inclusive = false}) {
    var id = 0xffffffff;
    for (final e in events) {
      final vs = e.valuesOf(key);
      if (vs != null && vs.any(value.sameAs)) {
        id = e.id;
        break;
      }
    }
    final from = inclusive ? id : (id + 1) & 0xffffffff;
    events.removeWhere((e) => (e.id & 0xffffffff) >= from);
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'lastEventId': lastEventId,
    'pageSize': pageSize,
    if (scripts.isNotEmpty) 'scripts': scripts,
    'events': [for (final e in events) e.toJson()],
  };

  /// [origin] names where [j] was read (a snapshot names the events by it
  /// and their index instead of writing them: [eventOrigin]).
  static EventStore fromJson(Map j, {String? origin}) {
    final s = _fromJson(j);
    if (origin != null) {
      for (var i = 0; i < s.events.length; i++) {
        _eventOrigins[s.events[i]] = (origin, i);
      }
    }
    return s;
  }

  // alloc-cold: a store read from a file
  static EventStore _fromJson(Map j) =>
      EventStore(
          j['name'] as String,
          pageSize: (j['pageSize'] as num?)?.toInt() ?? 32768,
        )
        ..lastEventId = (j['lastEventId'] as num?)?.toInt() ?? 0
        ..scripts.addAll({
          for (final e in ((j['scripts'] as Map?) ?? const {}).entries)
            '${e.key}': (e.value as num).toInt(),
        })
        ..events.addAll([
          for (final e in (j['events'] as List).cast<Map>())
            LoggedEvent.fromJson(e),
        ]);

  EventStore copy(String name) => EventStore(name, pageSize: pageSize)
    ..lastEventId = lastEventId
    ..scripts.addAll(scripts)
    ..events.addAll(events);
}

/// A named log over a store (`EventLogCreate`): it keeps the data of every
/// event whose keys meet its tags.
class NamedEventLog {
  NamedEventLog(this.name, this.store, this.tags);
  final String name;
  final EventStore store;
  final Set<int> tags;

  /// `EventLogSetPaused`: a paused log takes no events [INF]. Only
  /// SaveLoad.lua's skip to an episode pauses one (the menu's session log),
  /// and resumes it in the same call, so a snapshot never holds it.
  bool paused = false;
}

/// An event between its begin and end.
class _Pending {
  _Pending(this.parent);
  final _Pending? parent;
  final data = <(int, List<LoggedValue>)>[];

  /// Each active log's id for this event, given once (the enclosing open
  /// event is numbered first).
  Map<NamedEventLog, int>? ids;
}

/// `EventLogger`: the open events, the logs (creation order) and
/// the stores, by lower-case file name.
class EventLogger {
  EventLogger({this.sliceRoot});

  /// The slice directory: shipped stores load from its `estores/`.
  final String? sliceRoot;

  final logs = <String, NamedEventLog>{};

  /// The marks of the scripts that began before the slot's log had an event
  /// (`SaveSlot.markScript`).
  // alloc: once per session
  final begun = <String>{};
  final _stores = <String, EventStore?>{};
  _Pending? _open;

  /// A snapshot of the logs and stores (an event open across frames is an
  /// error: events open and close within a frame).
  void snapWrite(SnapWriter w) {
    if (_open != null) throw SnapError('an event log event is open');
    w.map(logs, w.str, w.ref);
    w.map(_stores, w.str, w.ref);
  }

  void snapRead(SnapReader r) {
    r.mapInto(logs, r.str, r.ref<NamedEventLog>);
    r.mapInto(_stores, r.str, r.ref<EventStore?>);
    _open = null;
  }

  // alloc-cold: a snapshot
  /// The marks of the scripts by their store's name, and under an empty name
  /// the ones in [begun]. A snapshot holds them in its header.
  Map<String, Map<String, int>> get marks => {
    if (begun.isNotEmpty) '': {for (final key in begun) key: 0},
    for (final MapEntry(:key, :value) in _stores.entries)
      if (value != null && value.scripts.isNotEmpty) key: value.scripts,
  };

  // alloc-cold: a snapshot's read
  set marks(Map<String, Map<String, int>> of) {
    begun.addAll(of['']?.keys ?? const []);
    for (final MapEntry(:key, :value) in of.entries) {
      _stores[key]?.scripts.addAll(value);
    }
  }

  /// Every log event as it is stored (a Dart observer for run logs; no exe
  /// counterpart): the log, the stored event.
  void Function(NamedEventLog log, LoggedEvent e)? onStored;

  static final timeKey = symbolOfLua('Time');
  static final frameKey = symbolOfLua('EventFrame');

  /// The store named [file] (lower-cased): one already known, or a shipped
  /// one from the slice; null when there is none.
  EventStore? store(String file) {
    final lower = file.toLowerCase();
    if (_stores.containsKey(lower)) return _stores[lower];
    return _stores[lower] = _sliceStore(lower);
  }

  /// The store named [file] when this logger holds it. It does not look in the
  /// slice.
  EventStore? held(String file) => _stores[file.toLowerCase()];

  /// The shipped store [lower] read from the slice, or null.
  EventStore? _sliceStore(String lower) {
    final root = sliceRoot;
    if (root == null) return null;
    final match =
        sliceGameFile(root, 'estores/$lower.json') ??
        sliceFiles(
          root,
          'estores',
        ).where((x) => x.baseName.toLowerCase() == '$lower.json').firstOrNull;
    if (match == null) return null;
    return loadStore(
      jsonDecode(match.readAsString()) as Map<String, Object?>,
      origin: 'slice:$lower',
    );
  }

  /// Makes [s] the store named [file] until [forgetStore], such as the
  /// previous season's slot log that a new game of S2 copies its choices
  /// from (SaveFileImporter.lua's import of a local save).
  void addStore(String file, EventStore s) => _stores[file.toLowerCase()] = s;

  void forgetStore(String file) => _stores.remove(file.toLowerCase());

  // The events of every store read from a file, by origin (a snapshot's
  // reader finds a read event by its origin and index).
  final _read = <String, List<LoggedEvent>>{};

  /// A store read from [j] (a file), its events named by [origin].
  EventStore loadStore(Map j, {required String origin}) {
    final s = EventStore.fromJson(j, origin: origin);
    _read.putIfAbsent(origin, () => List.of(s.events));
    return s;
  }

  /// The event [origin] holds at [index] ([eventOrigin]): from the store
  /// this logger read (a slice store is read again when it wasn't).
  LoggedEvent snapEventAt(String origin, int index) {
    var events = _read[origin];
    // The stores keep their order, which the next snapshot writes.
    if (events == null && origin.startsWith('slice:')) {
      _sliceStore(origin.substring(6));
      events = _read[origin];
    }
    if (events == null || index >= events.length) {
      throw StateError('no stored event $origin #$index');
    }
    return events[index];
  }

  /// The store named [file], made empty when there is none (a `Create`d
  /// user resource).
  EventStore ensureStore(String file) =>
      store(file) ?? (_stores[file.toLowerCase()] = EventStore(file));

  /// Puts [s] in as [file] (the user store's load, `ResourceCopy`).
  void putStore(String file, EventStore s) => _stores[file.toLowerCase()] = s;

  void removeStore(String file) => _stores[file.toLowerCase()] = null;

  /// The user-made stores (for the user store's save).
  Iterable<EventStore> get stores => _stores.values.whereType<EventStore>();

  /// `BeginEvent`.
  void begin() => _open = _Pending(_open);

  /// `AddData` on the open event.
  void add(int key, LoggedValue value) {
    final e = _open;
    if (e == null) return;
    for (final (k, vs) in e.data) {
      if (k == key) {
        vs.add(value);
        return;
      }
    }
    e.data.add((key, [value]));
  }

  /// `EndEvent`: an event with data gets "EventFrame" = [frame],
  /// is numbered (its open parents first), and goes to every log, which
  /// stores the keys its tags name.
  void end({required int frame}) {
    final e = _open;
    if (e == null) return;
    _open = e.parent;
    if (e.data.isEmpty || logs.isEmpty) return;
    e.data.add((frameKey, [LoggedValue.integer(frame)]));
    final ids = _number(e);
    for (final log in logs.values) {
      if (log.paused) continue;
      final kept = [
        for (final (k, vs) in e.data)
          if (log.tags.contains(k)) (k, [...vs]),
      ];
      if (kept.isEmpty) continue;
      final id = ids[log];
      if (id == null) continue;
      final stored = LoggedEvent(id, kept);
      log.store.events.add(stored);
      onStored?.call(log, stored);
    }
  }

  Map<NamedEventLog, int> _number(_Pending e) {
    final p = e.parent;
    if (p != null && p.ids == null) _number(p);
    return e.ids ??= {
      for (final log in logs.values) log: ++log.store.lastEventId,
    };
  }

  /// One event of a single key (`CreateEventLogEvent`): [value];
  /// with [time], "Time" = [clock] too.
  void event(int key, LoggedValue value, {required int frame, double? time}) {
    begin();
    add(key, value);
    if (time != null) add(timeKey, LoggedValue.number(time));
    end(frame: frame);
  }

  /// `QueryEventLog`: for each event of [store] in order, each
  /// query (a std::map: sorted, one per (tag, data)) whose tag the event
  /// holds and whose data, when given, equals the value: `(id, tag, value)`.
  List<(int, int, LoggedValue)> query(
    EventStore store,
    List<(int, LoggedValue?)> queries,
  ) {
    final qs = <(int, LoggedValue?)>[];
    for (final q in queries) {
      if (!qs.any(
        (x) =>
            x.$1 == q.$1 &&
            (x.$2 == null ? q.$2 == null : q.$2 != null && x.$2!.sameAs(q.$2!)),
      )) {
        qs.add(q);
      }
    }
    // Map order [INF: the comparator isn't traced]: tag, then no
    // data first, then by kind and value.
    int cmpValue(LoggedValue? a, LoggedValue? b) {
      if (a == null || b == null) return a == null ? (b == null ? 0 : -1) : 1;
      if (a.kind != b.kind) return a.kind.compareTo(b.kind);
      final x = a.value, y = b.value;
      if (x is int && y is int) {
        return x.toUnsigned(64).compareTo(y.toUnsigned(64));
      }
      return (x as num).compareTo(y as num);
    }

    qs.sort((a, b) {
      final t = a.$1.toUnsigned(64).compareTo(b.$1.toUnsigned(64));
      return t != 0 ? t : cmpValue(a.$2, b.$2);
    });
    final out = <(int, int, LoggedValue)>[];
    for (final e in store.events) {
      for (final (tag, data) in qs) {
        final vs = e.valuesOf(tag);
        if (vs == null) continue;
        for (final v in vs) {
          if (data != null && !data.sameAs(v)) continue;
          out.add((e.id, tag, v));
        }
      }
    }
    return out;
  }
}
