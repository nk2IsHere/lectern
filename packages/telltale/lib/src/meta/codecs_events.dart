// Event logs: an event's data, a page's events and a store's unflushed page.
part of 'codecs.dart';

/// One key of an event's data and its values (the `EventLoggerEvent` tail;
/// see formats/telltale/archives.md, "Event stores"). [flags] is a u32 written
/// before the key; every shipped event has 0.
class EventEntry {
  const EventEntry(this.flags, this.key, this.values);
  final int flags;
  final MetaSymbol key;
  final List<EventValue> values;
}

/// An event value: [kind] 0 a Symbol ([value] a [MetaSymbol]; Lua strings
/// become Symbols), 1 an int64 (an int), 2 a double; [level] the byte the
/// logger stores with it (0x0a from Lua and the dialog log).
class EventValue {
  const EventValue(this.kind, this.value, this.level);
  final int kind;
  final Object value;
  final int level;
}

EventEntry _readEventEntry(MetaReader r) {
  final flags = r.u32();
  final key = MetaSymbol(r.u64());
  final n = r.u32();
  final values = <EventValue>[];
  for (var i = 0; i < n; i++) {
    final kind = r.u8();
    final Object value = switch (kind) {
      0 => MetaSymbol(r.u64()),
      1 => r.u64(),
      2 => r.f64(),
      _ => r.fail('event value of unknown kind $kind'),
    };
    values.add(EventValue(kind, value, r.u8()));
  }
  return EventEntry(flags, key, values);
}

void _writeEventEntry(MetaWriter w, EventEntry e) {
  w
    ..u32(e.flags)
    ..u64(e.key.crc)
    ..u32(e.values.length);
  for (final v in e.values) {
    w.u8(v.kind);
    switch (v.value) {
      case final MetaSymbol s:
        w.u64(s.crc);
      case final int i:
        w.u64(i);
      case final double d:
        w.f64(d);
    }
    w.u8(v.level);
  }
}

void _registerEventsCodecs() {
  // Event logs (docs/formats/metastream-and-files.md "Event stores"): an
  // event's data after its id and severity, a page's events after its
  // members, a store's unflushed page after its members.
  postCodecs['EventLoggerEvent'] = PostCodec(
    (r, o) => o.extra['data'] = r.block(() {
      final n = r.u32();
      return [for (var i = 0; i < n; i++) _readEventEntry(r)];
    }, 'EventLoggerEvent.data'),
    (w, o) => w.block(() {
      final data = (o.extra['data'] as List).cast<EventEntry>();
      w.u32(data.length);
      for (final e in data) {
        _writeEventEntry(w, e);
      }
    }),
  );
  postCodecs['EventStoragePage'] = PostCodec(
    (r, o) {
      final n = r.u32();
      o.extra['events'] = [
        for (var i = 0; i < n; i++) r.readClass('EventLoggerEvent'),
      ];
    },
    (w, o) {
      final events = (o.extra['events'] as List).cast<MetaObject>();
      w.u32(events.length);
      events.forEach(w.writeClass);
    },
  );
  postCodecs['EventStorage'] = PostCodec(
    (r, o) =>
        o.extra['page'] = r.boolean() ? r.readClass('EventStoragePage') : null,
    (w, o) {
      final page = o.extra['page'] as MetaObject?;
      w.boolean(page != null);
      if (page != null) w.writeClass(page);
    },
  );
}
