import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

void main() {
  final edn = symbolOfLua('Executing Dialog Node');
  final serial = symbolOfLua('Save Serial');
  final press = symbolOfLua('Button Press');

  EventLogger slotLog() {
    final logger = EventLogger();
    final store = logger.ensureStore('_saveslot1_id.estore');
    logger.logs['_saveslot1_id'] = NamedEventLog('_saveslot1_id', store, {
      edn,
      serial,
    });
    return logger;
  }

  test('a log keeps its tags\' keys; every event takes an id', () {
    final l = slotLog();
    final store = l.store('_SAVESLOT1_ID.estore')!;
    l.event(edn, const LoggedValue.symbol(7), frame: 1);
    l.event(press, const LoggedValue.symbol(8), frame: 1);
    l.event(serial, const LoggedValue.number(1), frame: 2, time: 3);
    expect([for (final e in store.events) e.id], [1, 3]);
    expect(store.lastEventId, 3);
    // "Time" and "EventFrame" aren't tags.
    expect(store.events.last.data, hasLength(1));
  });

  test('a paused log takes no events', () {
    final l = slotLog();
    final store = l.store('_saveslot1_id.estore')!;
    l.logs['_saveslot1_id']!.paused = true;
    l.event(edn, const LoggedValue.symbol(7), frame: 1);
    l.logs['_saveslot1_id']!.paused = false;
    l.event(edn, const LoggedValue.symbol(8), frame: 2);
    expect([for (final e in store.events) e.data.single.$2.single.value], [8]);
  });

  test('the open event is numbered before one that ends inside it', () {
    final l = slotLog();
    final store = l.store('_saveslot1_id.estore')!;
    l
      ..begin()
      ..add(edn, const LoggedValue.symbol(1));
    l.event(edn, const LoggedValue.symbol(2), frame: 0);
    l.end(frame: 0);
    expect(
      [for (final e in store.events) (e.id, e.data.single.$2.single.value)],
      [(2, 2), (1, 1)],
    );
  });

  test('queries match tag and data, in store order', () {
    final l = slotLog();
    final store = l.store('_saveslot1_id.estore')!;
    for (final v in [5, 6, 5]) {
      l.event(edn, LoggedValue.symbol(v), frame: 0);
    }
    l.event(serial, const LoggedValue.number(2), frame: 0);
    final r = l.query(store, [
      (edn, const LoggedValue.symbol(5)),
      (serial, null),
      (edn, const LoggedValue.symbol(5)),
    ]);
    expect(
      [for (final (id, _, v) in r) (id, v.value)],
      [(1, 5), (3, 5), (4, 2.0)],
    );
    // A number never equals a Symbol.
    expect(l.query(store, [(serial, const LoggedValue.symbol(2))]), isEmpty);
  });

  test('DeleteAllEventsAfterEvent: after, inclusive, and not found', () {
    EventStore fresh() {
      final l = slotLog();
      for (final v in [1.0, 2.0, 3.0]) {
        l.event(serial, LoggedValue.number(v), frame: 0);
      }
      return l.store('_saveslot1_id.estore')!;
    }

    final a = fresh()..deleteAfter(serial, const LoggedValue.number(2));
    expect([for (final e in a.events) e.id], [1, 2]);
    final b = fresh()
      ..deleteAfter(serial, const LoggedValue.number(2), inclusive: true);
    expect([for (final e in b.events) e.id], [1]);
    // Not found is id 0xffffffff: + 1 wraps to 0, so everything goes.
    final c = fresh()..deleteAfter(serial, const LoggedValue.number(9));
    expect(c.events, isEmpty);
    final d = fresh()
      ..deleteAfter(serial, const LoggedValue.number(9), inclusive: true);
    expect(d.events, hasLength(3));
  });

  test('a store round-trips through its JSON', () {
    final l = slotLog();
    l.event(edn, const LoggedValue.symbol(-5), frame: 0);
    l.event(serial, const LoggedValue.number(1.5), frame: 0);
    final s = l.store('_saveslot1_id.estore')!;
    final back = EventStore.fromJson(s.toJson());
    expect(back.toJson(), s.toJson());
  });
}
