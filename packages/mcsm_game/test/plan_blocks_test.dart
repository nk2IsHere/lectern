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

  test('a large block crosses in a native block, freed once released', () {
    final store = NativePlanBlocks(poison: true);
    final w = PlanWriter(sentThroughPort: true, store: store);
    final r = PlanReader();
    Uint8List big(int v) => Uint8List(8192)..fillRange(0, 8192, v);
    DrawPlan draw(Uint8List bytes) => DrawPlan(
      vertex: 'vs',
      pixel: 'ps',
      geometry: InlineGeometry(bytes, 16, const {}, 3),
      state: const DrawState(),
      viewport: const [0, 0, 1, 1, 0, 1],
      vertexResources: StageResources(),
      pixelResources: StageResources(),
    );
    var sentBytes = 0;
    (Uint8List, int) send(Uint8List b) {
      final m = w.write(
        FramePlan(const {}, [
          RenderPassPlan('p', const [], null, [draw(b)]),
        ]),
      );
      sentBytes = m.bytes.length;
      final pass = r.read(m).$1!.passes.single as RenderPassPlan;
      return ((pass.draws.single.geometry as InlineGeometry).bytes, m.index);
    }

    final (a, ia) = send(big(1));
    expect(a, big(1));
    expect(sentBytes, 0, reason: 'no bytes in the message');
    expect(store.liveBlocks, 1);
    // Another block, the same object each frame: by id after the first.
    final two = big(2);
    var last = ia;
    for (var i = 0; i < 6; i++) {
      final (b, at) = send(two);
      expect(b, big(2));
      last = at;
    }
    expect(store.liveBlocks, 2);
    // The first, unnamed since, dropped: freed once released.
    store.release(last + 1);
    expect(store.liveBlocks, 1);
    store.dispose();
  });
}
