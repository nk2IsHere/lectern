// The copies of a pose store's rows into a store made again, the part of the store that only its remake reads.
part of 'pose_store.dart';

/// Copies the value records and outputs of [id] from [a] into [b].
// alloc-cold: a store too small
void _copyValues(PosesTables a, PosesTables b, int id) {
  b.valueMix.add(id);
  b.valueOut.add(id);
  b.valueMix
    ..setRun(id, a.valueMix.run(id))
    ..setLayers(id, a.valueMix.layers(id));
  _pool32(
    a.valueMix.valsData,
    a.valueMix.valsOffset(id),
    a.valueMix.valsLength(id) * 8,
    (l) => b.valueMix.writeVals(id, l),
  );
  b.valueOut.setCount(id, a.valueOut.count(id));
  _pool64(
    a.valueMix.opsData,
    a.valueMix.opsOffset(id),
    a.valueMix.opsLength(id) * valueWords,
    (l) => b.valueMix.writeOps(id, l),
  );
  _pool64(
    a.valueOut.outData,
    a.valueOut.outOffset(id),
    a.valueOut.outLength(id) * valueWords,
    (l) => b.valueOut.writeOut(id, l),
  );
}

/// Copies the clock or the chore time of [id] from [a] into [b].
// alloc-cold: a store too small
void _copyClock(PosesTables a, PosesTables b, int id) {
  b.choreTimeA.add(id);
  b.choreTimeA
    ..setT(id, a.choreTimeA.t(id))
    ..setRun(id, a.choreTimeA.run(id));
  if (a.rootClock.has(id)) {
    final x = a.rootClock, y = b.rootClock..add(id);
    y
      ..setTime(id, x.time(id))
      ..setLength(id, x.length(id))
      ..setScale(id, x.scale(id))
      ..setScene(id, x.scene(id))
      ..setOwn(id, x.own(id))
      ..setFlags(id, x.flags(id))
      ..setNextFlags(id, x.nextFlags(id))
      ..setEvents(id, x.events(id));
    for (var k = 0; k < 5; k++) {
      y.setFade(id, k, x.fade(id, k));
    }
    for (var k = 0; k < 3; k++) {
      y.setNext(id, k, x.next(id, k));
    }
  }
  if (!a.clock.has(id)) return;
  if (a.routing.has(id)) {
    b.routing
      ..add(id)
      ..setBits(id, a.routing.bits(id));
    b.weight
      ..add(id)
      ..setW(id, a.weight.w(id))
      ..setT(id, a.weight.t(id))
      ..setA(id, a.weight.a(id));
  }
  if (a.soundClock.has(id)) {
    b.soundClock
      ..add(id)
      ..setOrder(id, a.soundClock.order(id));
  }
  b.clock.add(id);
  b.choreTimeB.add(id);
  b.choreTimeB
    ..setT(id, a.choreTimeB.t(id))
    ..setRun(id, a.choreTimeB.run(id));
  final x = a.clock, y = b.clock;
  y
    ..setTime(id, x.time(id))
    ..setOwn(id, x.own(id))
    ..setAdditive(id, x.additive(id))
    ..setChoreTime(id, x.choreTime(id))
    ..setLength(id, x.length(id))
    ..setChore(id, x.chore(id))
    ..setDepth(id, x.depth(id))
    ..setFlags(id, x.flags(id));
  for (var k = 0; k < 3; k++) {
    y
      ..setCurves(id, k, x.curves(id, k))
      ..setHints(id, k, x.hints(id, k));
  }
}

void _pool64(
  Float64List data,
  int at,
  int n,
  void Function(Float64List) write,
) => write(Float64List.fromList(Float64List.sublistView(data, at, at + n)));

void _pool32(
  Float32List data,
  int at,
  int n,
  void Function(Float32List) write,
) => write(Float32List.fromList(Float32List.sublistView(data, at, at + n)));
