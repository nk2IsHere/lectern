import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// A world matrix in memory order from BufferObject's three sWorldMatrix
/// rows as float bits (row r holds memory elements r, 4 + r, 8 + r, 12 + r).
List<double> _world(List<int> rows) {
  final f = Float32List.view(Uint32List.fromList(rows).buffer);
  return [
    for (var c = 0; c < 4; c++)
      for (var r = 0; r < 4; r++) r < 3 ? f[r * 4 + c] : (c == 3 ? 1 : 0),
  ];
}

/// sPrevWorldMatrix's three rows as float bits.
Uint32List _rows(List<double> m) => Uint32List.view(
  Float32List.fromList([
    for (var r = 0; r < 3; r++)
      for (var c = 0; c < 4; c++) m[c * 4 + r],
  ]).buffer,
);

void main() {
  // Still objects of the exe's frames: sWorldMatrix and sPrevWorldMatrix
  // bits [ORACLE2 ep201 Treasure Room Intro, cs_Enter_1 1.0 s, eids 937,
  // 1678; ep201 recap, cs_Enter_16, eids 1187, 1262]. Rotations match bit
  // for bit; the translations of the second and fourth within 1e-5.
  const still = [
    (
      [
        0x3f6803c9, 0, 0xbed8616c, 0, 0, 0x3f800000, 0, 0, 0x3ed8616c, 0, //
        0x3f6803c9, 0,
      ],
      [0x3f7fffff, 0, 0, 0, 0, 0x3f800000, 0, 0, 0, 0, 0x3f7fffff, 0],
    ),
    (
      [
        0xb5200000, 0, 0xbf800005, 0x41700000, 0, 0x3f800000, 0, 0x40800000, //
        0x3f800005, 0, 0xb5200000, 0xbf800000,
      ],
      [
        0x3f80000a, 0, 0, 0xb7a80000, 0, 0x3f800000, 0, 0, 0, 0, //
        0x3f80000a, 0x36500000,
      ],
    ),
    (
      [
        0x3f5f0e02, 0xbe36c95c, 0xbeea0bd8, 0x3f24d14c, 0xbd60649d, //
        0x3f63ea70, 0xbee77663, 0x3dea1c00, 0x3ef9afe4, 0x3ed67f2f, //
        0x3f4414d0, 0x420cb976,
      ],
      [
        0x3f800000, 0, 0, 0xb5a00000, 0, 0x3f800000, 0xb3000000, 0, 0, //
        0xb3000000, 0x3f800000, 0,
      ],
    ),
    (
      [
        0x3f759e19, 0, 0x3e905543, 0xbf3f99da, 0, 0x3f800000, 0, 0x3e9c0000, //
        0xbe905543, 0, 0x3f759e19, 0x42062daf,
      ],
      [
        0x3f7fffff, 0, 0, 0x34c00000, 0, 0x3f800000, 0, 0, 0, 0, //
        0x3f7fffff, 0x36800000,
      ],
    ),
  ];

  test('a still object last drawn where it is: the exe\'s near-identity', () {
    for (final (world, prev) in still) {
      final w = _world(world);
      for (final got in [s2PrevWorldDelta(w, w), s2PrevWorldDelta(w, null)]) {
        final bits = _rows(got);
        final want = Float32List.view(Uint32List.fromList(prev).buffer);
        for (var i = 0; i < 12; i++) {
          if (i % 4 == 3) {
            expect(Float32List.view(bits.buffer)[i], closeTo(want[i], 1e-5));
          } else {
            expect(bits[i], prev[i]);
          }
        }
      }
    }
  });

  test('a rotated, moved object maps its world positions to last frame\'s', () {
    // Turned 30 degrees about y at (5, 1, -3) now, 20 degrees at (4, 1, -2)
    // last frame (row vectors: p_world = p_local · W).
    List<double> world(double c, double s, double x, double z) => [
      c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, x, 1, z, 1, //
    ];
    final now = world(0.8660254, 0.5, 5, -3);
    final last = world(0.9396926, 0.3420201, 4, -2);
    final d = s2PrevWorldDelta(now, last);
    // The local point (1, 0, 0) is at (5.866, 1, -3.5) now and at
    // (4.940, 1, -2.342) last frame.
    final p = [5.8660254, 1.0, -3.5, 1.0];
    final q = [
      for (var c = 0; c < 4; c++)
        p[0] * d[c] + p[1] * d[4 + c] + p[2] * d[8 + c] + p[3] * d[12 + c],
    ];
    expect(q[0], closeTo(4.9396926, 1e-5));
    expect(q[1], closeTo(1, 1e-5));
    expect(q[2], closeTo(-2.3420201, 1e-5));
  });

  test('BufferObject writes the delta, not the last world', () {
    final members = s2BufferMembers(
      File('../mcsm_convert/lib/effects/buffers.glsl').readAsStringSync(),
    )[3]!;
    final w = Float32List.fromList(_world(still[0].$1));
    final bytes = s2BufferObject(
      members,
      w,
      const S2ObjectInputs(),
      prevWorld: w,
    );
    final at = members['sPrevWorldMatrix']!.offset;
    expect(
      Uint32List.view(bytes.buffer, bytes.offsetInBytes + at * 4, 12),
      still[0].$2,
    );
  });

  test('an agent\'s last world is its own scene\'s, kept in place', () {
    final memory = S2FrameMemory();
    final recap = Object(), room = Object();
    S2SceneAgent jesse(Object set, double x) => S2SceneAgent(
      name: 'Jesse',
      keys: (_) => null,
      position: [x, 0, 0],
      rotation: const [0, 0, 0, 1],
      world: Float32List.fromList([
        1,
        0,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        0,
        1,
        0,
        x,
        0,
        0,
        1,
      ]),
      keysSet: set,
    );
    expect(memory.lastWorld(jesse(recap, 1)), isNull);
    memory.keepWorld(jesse(recap, 1));
    final kept = memory.lastWorld(jesse(recap, 2))!;
    expect(kept[12], 1);
    // The treasure room's Jesse is another render object.
    expect(memory.lastWorld(jesse(room, 1)), isNull);
    memory.keepWorld(jesse(recap, 3));
    expect(identical(memory.lastWorld(jesse(recap, 3)), kept), isTrue);
    expect(kept[12], 3);
  });
}
