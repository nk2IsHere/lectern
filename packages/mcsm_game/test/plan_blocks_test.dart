import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

void main() {
  test('a reserved block crosses in place, an untaken one is let go', () {
    final store = NativePlanBlocks();
    final w = PlanWriter(sentThroughPort: true, store: store);
    final r = PlanReader();
    final role = FrameRole('test reserved role');
    final b = store.reserve(8)..setAll(0, [9, 8, 7, 6, 5, 4, 3, 2]);
    final m = w.write(
      FramePlan(const {}, const [], frameBlocks: {role.block: b}),
    );
    final read = r.read(m).$1!.frameBlocks[role.block]!;
    expect(read, [9, 8, 7, 6, 5, 4, 3, 2]);
    expect(store.reservedBlocks, 0);
    expect(store.liveBlocks, 1);
    // The reader's bytes are the reserved block's, written in place.
    b[0] = 1;
    expect(read[0], 1);
    // Letting go of a block that the store took leaves it.
    store.unreserve(b);
    expect(store.liveBlocks, 1);
    final unsent = store.reserve(4);
    expect(store.reservedBlocks, 1);
    store.unreserve(unsent);
    expect(store.reservedBlocks, 0);
    expect(store.liveBlocks, 1);
    store.dispose();
  });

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

  test('blocks are freed in any order, many at a time', () {
    final store = NativePlanBlocks(poison: true);
    final addresses = [
      for (var i = 0; i < 3000; i++) store.put(Uint8List.fromList([i & 255])),
    ];
    expect(store.liveBlocks, 3000);
    // Every third block dropped at message 1, the others at 2 and 3.
    for (var i = 0; i < addresses.length; i++) {
      store.drop(addresses[i], 1 + i % 3);
    }
    store.release(1);
    expect(store.liveBlocks, 2000);
    store.release(3);
    expect(store.liveBlocks, 0);
    final again = store.put(Uint8List(4));
    expect(store.liveBlocks, 1);
    store.drop(again, 4);
    store.release(4);
    expect(store.liveBlocks, 0);
    store.dispose();
  });

  test("a draw's block crosses in the message, whatever its size", () {
    // A kept draw holds its block on the reader for as long as the reader
    // keeps it, which no message count bounds: not the store's to free.
    final store = NativePlanBlocks(poison: true);
    final w = PlanWriter(sentThroughPort: true, store: store);
    final r = PlanReader();
    final big = Uint8List(8192)..fillRange(0, 8192, 1);
    final m = w.write(
      FramePlan(const {}, [
        RenderPassPlan('p', const [], null, [_draw(geometry: big)]),
      ]),
    );
    expect(m.bytes, hasLength(1));
    final pass = r.read(m).$1!.passes.single as RenderPassPlan;
    expect((pass.draws.single.geometry as InlineGeometry).bytes, big);
    expect(store.liveBlocks, 0);
    store.dispose();
  });

  test("a draw naming a role's bytes object keeps its own block", () {
    // A kept pass's draw that binds the very object a role's bytes are
    // (an agent's BufferObject) read the role's block in place; the role's
    // block was freed while the reader kept the draw (ep201's caves: kept
    // rows drawn with freed bytes after a resize).
    final store = NativePlanBlocks(poison: true);
    final w = PlanWriter(sentThroughPort: true, store: store);
    final r = PlanReader();
    final role = FrameRole('test aliased role');
    final object = Uint8List.fromList([9, 8, 7, 6, 5, 4, 3, 2]);
    final draw = _draw(object: object);
    Uint8List? drawn;
    for (var i = 0; i < 3; i++) {
      final m = w.write(
        FramePlan(
          const {},
          [
            RenderPassPlan('p', const [], null, [draw]),
          ],
          frameBlocks: {role.block: object},
        ),
      );
      final pass = r.read(m).$1!.passes.single as RenderPassPlan;
      drawn = pass.draws.single.vertexResources.blocks['BufferObject'];
    }
    // The role moves on: its block is dropped, then released and poisoned.
    var last = 0;
    for (var i = 0; i < 8; i++) {
      final m = w.write(
        FramePlan(
          const {},
          [
            RenderPassPlan('p', const [], null, [draw]),
          ],
          frameBlocks: {
            role.block: Uint8List.fromList([i, 0, 0, 0]),
          },
        ),
      );
      r.read(m);
      last = m.index;
    }
    store.release(last + 1);
    expect(drawn, [9, 8, 7, 6, 5, 4, 3, 2]);
    store.dispose();
  });
}

DrawPlan _draw({Uint8List? geometry, Uint8List? object}) => DrawPlan(
  vertex: 'vs',
  pixel: 'ps',
  geometry: InlineGeometry(geometry ?? Uint8List(48), 16, const {}, 3),
  state: const DrawState(),
  viewport: const [0, 0, 1, 1, 0, 1],
  vertexResources: StageResources(blocks: {'BufferObject': ?object}),
  pixelResources: StageResources(),
);
