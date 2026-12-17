import 'dart:typed_data';

import 'package:mcsm_look/src/render/builder/caster_box_math.dart';
import 'package:mcsm_look/src/render/ecs/agent_boxes.dart';
import 'package:test/test.dart';

/// PoseBounds writes the box and corners of each agent whose pose changed,
/// as AgentBoxes.boxOf makes them, and keeps the others.
void main() {
  final skin = CasterSkin(
    const ['j'],
    Float32List.fromList([0.5, 1, -2, 0.25, 3, 0, 1, 1]),
    Int32List.fromList([0, -1]),
    Float32List.fromList([2, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 2, 3, 1]),
    union: Float32List.fromList([-1, -1, -1, 1, 1, 1]),
    hasUnion: true,
  );
  final table = Float32List.fromList([
    1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 4, 5, 6, 1, //
  ]);
  final idx = Int32List.fromList([0]);
  Float32List world(double x) =>
      Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, 0, 0, 1]);

  test('boxes of changed poses, kept boxes and unplaced worlds', () {
    final boxes = AgentBoxes(capacity: 8)..beginFrame();
    final a = boxes.spawn(), b = boxes.spawn();
    boxes
      ..pose(a, world(1), skin, 7, table, 0, idx)
      ..pose(b, world(2), skin, unposedBox, null, 0, null)
      ..run();
    final want = Float32List(24), got = Float32List(24);
    final box = Float32List(6);
    expect(AgentBoxes.boxOf(skin, 7, table, 0, idx, world(1), box, want), 3);
    expect(boxes.hasCorners(a), isTrue);
    boxes.readCorners(a, got);
    expect(got, want);
    // The meshes' boxes through b's world.
    CasterBoxMath.corners(want, 0, skin.union, world(2));
    boxes.readCorners(b, got);
    expect(got, want);
    // A frame that moves b alone and gives a a world of zeros.
    boxes
      ..beginFrame()
      ..pose(a, Float32List(16), skin, unplacedBox, null, 0, null)
      ..pose(b, world(3), skin, unposedBox, null, 0, null)
      ..run();
    expect(boxes.hasCorners(a), isFalse);
    CasterBoxMath.corners(want, 0, skin.union, world(3));
    boxes.readCorners(b, got);
    expect(got, want);
  });

  test('lit objects keep their bounds and lighting from frame to frame', () {
    final boxes = AgentBoxes(capacity: 8)..beginFrame();
    final o = boxes.spawnObject();
    final lit = Float32List.fromList([for (var i = 0; i < 104; i++) i * 0.5]);
    boxes.t
      ..setBounds.setCenter(o, 2, -1.5)
      ..setBounds.setRadius(o, 2.25)
      ..lit.writeSh(o, lit)
      ..lit.writeLight(o, lit, 48);
    boxes.beginFrame();
    expect(boxes.t.setBounds.center(o, 2), -1.5);
    expect(boxes.t.setBounds.radius(o), 2.25);
    final out = Float32List(136);
    boxes.t.lit
      ..readSh(o, out, 32)
      ..readLight(o, out, 80);
    expect(out.sublist(32, 76), lit.sublist(0, 44));
    expect(out.sublist(80, 136), lit.sublist(48, 104));
  });

  test('a frame that asks for more room than the store has makes it again', () {
    final boxes = AgentBoxes(capacity: 8)..beginFrame();
    final stores = boxes.stores;
    boxes.beginFrame(20);
    // 16 entities hold less than 20, 32 hold them.
    expect(boxes.stores, stores + 2);
    expect(boxes.capacity, 32);
  });

  test('a store that is nearly full is made again at twice the size', () {
    final boxes = AgentBoxes(capacity: 4)..beginFrame();
    for (var i = 0; i < 4; i++) {
      expect(boxes.spawn(), i);
    }
    expect(boxes.spawn(), -1);
    final stores = boxes.stores;
    boxes.beginFrame();
    expect(boxes.stores, stores + 1);
    expect(boxes.capacity, 8);
    expect(boxes.spawn(), 0);
  });
}
