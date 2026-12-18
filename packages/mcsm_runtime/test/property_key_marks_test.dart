// The key marks of a property store: a value read at a tick reads the same
// while its key's mark stays at or below that tick, on the sim's store and
// on its replica.
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

const kA = 0x1000, kB = 0x2000, kC = 0x3000;
const keys = [kA, kB, kC];

/// Each set's value of each key as read, and the tick it was read at.
final class _Reader {
  _Reader(this.marks, this.sets);
  final KeyMarks marks;
  final List<PropSet> sets;
  final values = <(int, int), Object?>{};
  int tick = 0;

  void read() {
    for (var s = 0; s < sets.length; s++) {
      for (final k in keys) {
        values[(s, k)] = sets[s].get(k)?.value;
      }
    }
    tick = marks.tick;
  }

  /// Checks that every unmarked key reads as it did; returns the count of
  /// keys skipped.
  int check() {
    var skipped = 0;
    for (var s = 0; s < sets.length; s++) {
      for (final k in keys) {
        if (marks.markOf(PropKeys.of(k)) > tick) continue;
        skipped++;
        expect(sets[s].get(k)?.value, values[(s, k)], reason: 'set $s $k');
      }
    }
    return skipped;
  }
}

/// Feeds [replica] the sim's frame as a view does: the reader binds the
/// published frame and the replica takes its tables.
void feed(PropertyStore sim, PropertyStore replica, PropsReader reader) {
  sim.encodePending();
  final t = sim.takeTables();
  reader.apply(t);
  final store = sim.storesMade, f = sim.publish();
  expect(reader.bind(store, f), isTrue);
  replica.applyTables(t);
}

void main() {
  test('the property keys number each Symbol once', () {
    final a = PropKeys.of(0x123456789abcdef0), b = PropKeys.of(-5);
    expect(PropKeys.of(0x123456789abcdef0), a);
    expect(b, isNot(a));
    expect(PropKeys.crcOf(a), 0x123456789abcdef0);
    expect(PropKeys.crcOf(b), -5);
    expect(PropKeys.named('0000000000001000'), PropKeys.of(kA));
    for (var i = 0; i < 5000; i++) {
      expect(PropKeys.crcOf(PropKeys.of(i * 7919 + 1)), i * 7919 + 1);
    }
  });

  test('unmarked keys read the same on the sim and its replica', () {
    final sim = PropertyStore();
    final sets = [for (var i = 0; i < 10; i++) sim.named('s$i')];
    for (var i = 1; i < 6; i++) {
      sets[i].addParent(sets[i ~/ 2]);
    }
    final replica = PropertyStore();
    final reader = PropsReader();
    addTearDown(reader.close);
    replica.backing = reader;
    feed(sim, replica, reader);
    final mirrored = [for (var i = 0; i < 10; i++) replica.named('s$i')];
    final onSim = _Reader(sim.keyMarks, sets)..read();
    final onReplica = _Reader(replica.keyMarks, mirrored)..read();
    var seed = 7;
    int next(int n) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % n;
    }

    var skipped = 0;
    for (var frame = 0; frame < 300; frame++) {
      final writes = next(3);
      for (var w = 0; w < writes; w++) {
        final i = next(sets.length);
        final s = sets[i];
        final k = keys[next(keys.length)];
        switch (next(20)) {
          case 0:
            // A parent with a lower index makes no cycle.
            if (i > 0) s.addParent(sets[next(i)]);
          case 1:
            s.clearLocal();
          case < 7:
            s.removeKey(k);
          default:
            s.setLocal(k, 'int32', next(4));
        }
      }
      feed(sim, replica, reader);
      skipped += onSim.check() + onReplica.check();
      if (frame.isEven) {
        onSim.read();
        onReplica.read();
      }
    }
    expect(skipped, greaterThan(0));
  });

  test('a container changed in place marks its key', () {
    final store = PropertyStore();
    final s = store.named('a');
    final list = <Object?>[1, 2];
    s.setLocal(kA, 'DCArray<int>', list);
    final marks = store.keyMarks;
    final tick = marks.tick;
    list.add(3);
    PropSet.noteValueMutated(list, added: 3);
    expect(marks.markOf(PropKeys.of(kA)), greaterThan(tick));
    expect(marks.markOf(PropKeys.of(kB)), lessThanOrEqualTo(tick));
  });
}
