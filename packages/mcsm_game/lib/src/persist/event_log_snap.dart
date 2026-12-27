// The event log's codecs of a snapshot, formats/port/snapshot.md.
import 'package:prismarine_snap/prismarine_snap.dart';

import '../session/session.dart';
import 'event_log.dart';

/// Registers the codecs of the logs, their stores and the events. The marks
/// of the scripts ([EventLogger.marks]) stand in the snapshot's header.
void registerEventLogSnap(SnapRegistry reg) {
  reg
    ..codec<NamedEventLog>(
      'game.NamedEventLog',
      writeNew: (w, o) {
        w
          ..str(o.name)
          ..ref(o.store)
          ..iter(o.tags, w.int_);
      },
      make: (r) =>
          NamedEventLog(r.str(), r.ref<EventStore>(), r.ints().toSet()),
    )
    ..codec<EventStore>(
      'game.EventStore',
      writeNew: (w, o) => w.str(o.name),
      make: (r) => EventStore(r.str()),
      write: (w, o) {
        w
          ..int_(o.pageSize)
          ..int_(o.lastEventId)
          ..list(o.events, w.ref);
      },
      read: (r, o) {
        o
          ..pageSize = r.int_()
          ..lastEventId = r.int_();
        r.listInto(o.events, r.ref<LoggedEvent>);
      },
    )
    ..codec<LoggedEvent>(
      'game.LoggedEvent',
      writeNew: (w, o) {
        // An event read from a store file: its origin and index (the
        // reader's session reads the same files).
        final origin = eventOrigin(o);
        w.boolean(origin != null);
        if (origin != null) {
          w
            ..str(origin.$1)
            ..uint(origin.$2);
          return;
        }
        w.int_(o.id);
        w.list(o.data, (d) {
          w.int_(d.$1);
          w.list(d.$2, (v) {
            w.uint(v.kind);
            v.kind == 2 ? w.f64(v.value as double) : w.int_(v.value as int);
          });
        });
      },
      make: (r) => r.boolean()
          ? (r.env[GameSession]! as GameSession).events.snapEventAt(
              r.str(),
              r.uint(),
            )
          : LoggedEvent(
              r.int_(),
              r.list(
                () => (
                  r.int_(),
                  r.list(() {
                    final kind = r.uint();
                    return switch (kind) {
                      0 => LoggedValue.symbol(r.int_()),
                      1 => LoggedValue.integer(r.int_()),
                      _ => LoggedValue.number(r.f64()),
                    };
                  }),
                ),
              ),
            ),
    );
}
