import 'dart:typed_data';

import 'package:lectern_mod/host.dart';
import 'package:mcsm_game/src/ext/program/host_memory.dart';
import 'package:test/test.dart';

/// The memory between the game and a mod.
void main() {
  late HostMemory memory;
  setUp(() => memory = HostMemory());
  tearDown(() => memory.free());

  test('values come back in their order, also when the block has to grow', () {
    final to = WireWriter(memory.blocks[toModBlock])..begin();
    final long = 'ä' * 50000, moved = memory.slots[movedSlot];
    to
      ..integer(-3)
      ..text(long)
      ..flag(true)
      ..number(0.1)
      ..numbers([1.5, -2])
      ..texts(['a', '', 'three'])
      ..bytes([1, 2, 3, 4, 5, 6, 7, 8, 9])
      ..end();
    expect(memory.slots[movedSlot], greaterThan(moved));
    // The other side has a view of its own.
    final from = WireReader(
      Block(memory.slots, toModBlock * blockSlots, (_, _) => fail('grows')),
    )..begin();
    expect(from.integer(), -3);
    expect(from.text(), long);
    expect(from.flag(), isTrue);
    expect(from.number(), 0.1);
    expect(from.numbers(), [1.5, -2]);
    expect(from.texts(), ['a', '', 'three']);
    expect(from.bytes(), Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9]));
    expect(from.isDone, isTrue);
  });

  test('a block that grows keeps its rows', () {
    final rows = memory.agents,
        other = Block(memory.slots, agentsBlock * blockSlots, (_, _) {});
    rows.floats[7] = 2.5;
    rows.reserve(rows.size + 1);
    expect(rows.floats[7], 2.5);
    other.refresh();
    expect(other.floats[7], 2.5);
    expect(other.size, rows.size);
  });
}
