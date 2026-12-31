// The memory that the game shares with the part of a mod.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:lectern_mod/host.dart';

/// The blocks of one mod in one game. [free] it when the mod's part is gone.
final class HostMemory {
  // alloc-cold: once per game and mod
  HostMemory() {
    for (var i = 0; i < blockCount; i++) {
      grow(blocks[i], _sizes[i]);
    }
  }

  static const _sizes = [
    frameWords * 8, 65536, 65536, 131072, 16384, //
    256 * agentWords * 8, 256 * valueWords * 8, 1024 * playWords * 8,
    512 * turnWords * 8, 4096, 256 * boneWords * 8, 4096,
  ];

  final _directory = calloc<Int64>(directorySlots);
  late final Int64List slots = _directory.asTypedList(directorySlots);
  late final List<Block> blocks = [
    for (var i = 0; i < blockCount; i++) Block(slots, i * blockSlots, grow),
  ];

  late final Block frame = blocks[frameBlock];
  late final Block orders = blocks[ordersBlock];
  late final Block changes = blocks[changesBlock];
  late final Block agents = blocks[agentsBlock];
  late final Block values = blocks[valuesBlock];
  late final Block playing = blocks[playingBlock];
  late final Block turns = blocks[turnsBlock];
  late final Block poses = blocks[posesBlock];
  late final Block bones = blocks[bonesBlock];
  late final Block walks = blocks[walksBlock];
  late final WireReader take = WireReader(blocks[toHostBlock]);
  late final WireWriter give = WireWriter(blocks[toModBlock]);

  int get address => _directory.address;

  // alloc-cold: a block that is too small
  /// Gives [block] room for [bytes] bytes and keeps what is in it.
  void grow(Block block, int bytes) {
    final old = block.size, more = old + (old >> 1);
    final size = ((bytes > more ? bytes : more) + 63) & ~63;
    final to = calloc<Uint8>(size);
    if (old > 0) to.asTypedList(old).setAll(0, block.bytes);
    final from = block.address;
    block.moveTo(to.address, size);
    if (from != 0) calloc.free(Pointer<Void>.fromAddress(from));
    slots[movedSlot]++;
  }

  // alloc-cold: once per game and mod
  void free() {
    for (final block in blocks) {
      calloc.free(Pointer<Void>.fromAddress(block.address));
    }
    calloc.free(_directory);
  }
}
