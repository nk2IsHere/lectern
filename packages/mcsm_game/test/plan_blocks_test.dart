import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

void main() {
  test("a role's bytes cross in native blocks, freed once released", () {
    final store = NativePlanBlocks(poison: true);
    final w = PlanWriter(sentThroughPort: true, store: store);
    final r = PlanReader();
    final role = FrameRole('test native role');
    Uint8List bytes(int v) => Uint8List.fromList([v, 1, 2, 3, 4, 5, 6, 7, 8]);
    (Uint8List, int) send(Uint8List b) {
      final m = w.write(
        FramePlan(const {}, const [], frameBlocks: {role.block: b}),
      );
      return (r.read(m).$1!.frameBlocks[role.block]!, m.index);
    }

    final (a, ia) = send(bytes(1));
    expect(a, bytes(1));
    expect(store.liveBlocks, 1);
    // The same bytes again: the same block, by id.
    final (again, _) = send(bytes(1));
    expect(again, same(a));
    expect(store.liveBlocks, 1);
    // New bytes: a new block; the first stays until dropped and released.
    final (b, ib) = send(bytes(2));
    expect(b, bytes(2));
    expect(store.liveBlocks, 2);
    // Unnamed for long enough, the first is dropped; freed only when the
    // reader has run every plan that could name it.
    var last = ib;
    for (var i = 0; i < 6; i++) {
      last = send(bytes(2)).$2;
    }
    expect(store.liveBlocks, 2);
    store.release(ia);
    expect(store.liveBlocks, 2, reason: 'dropped after message $ia');
    store.release(last + 1);
    expect(store.liveBlocks, 1);
    store.dispose();
    expect(store.liveBlocks, 0);
  });
}
