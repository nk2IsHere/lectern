// Poses in native memory both isolates address: the sim writes each packed
// pose into a block it owns, the snapshot names the block (address and
// length, plain ints), the UI reads it in place, and the block comes back to
// the sim once the UI has released the frame that stopped using it. One writer at a time
// per block; the handover is the snapshot's message, the return is the UI's
// ReleaseOp in its next request (message passing orders both).
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:mcsm_chore/mcsm_chore.dart' show JointValue;
import 'package:prismarine_kept/prismarine_kept.dart';

/// Floats per joint: rotation x, y, z, w and translation x, y, z.
const poseFloatsPerJoint = 7;

// Blocks are a multiple of a cache line (128 B on Apple Silicon, 64 on
// x86: 128 covers both) and start on one, so two blocks never share a line.
const _line = 128;

/// A block's capacity in floats for a pose of [floats]: whole cache lines.
int poseBlockCapacity(int floats) =>
    ((floats * 4 + _line - 1) ~/ _line) * _line ~/ 4;

final class _Block {
  _Block(this.raw, this.address, this.capacity);

  /// The allocation (freed with [malloc.free]) and its first aligned byte.
  final Pointer<Uint8> raw;
  final int address;

  /// Floats it holds.
  final int capacity;

  /// Snapshot slots (a state's pose, the world's pose of an agent…) whose
  /// last sent value names it.
  int refs = 0;

  /// The frame whose snapshot dropped the last of those (-1: in use, or
  /// never sent).
  int droppedAt = -1;

  /// In [PoseStore._dropped].
  bool waiting = false;

  /// The frame it came back to its pool ([PoseStore._recycle]).
  int idleSince = 0;

  /// The block as ints ([PoseStore.writeRecords]).
  late final Int64List ints = Pointer<Int64>.fromAddress(
    address,
  ).asTypedList(capacity ~/ 2);

  Float32List? _view;
  Float32List get view =>
      _view ??= Pointer<Float>.fromAddress(address).asTypedList(capacity);

  Uint8List? _bytes;
  Uint8List get bytes => _bytes ?? _bytesView();

  // alloc-cold: once per block
  Uint8List _bytesView() =>
      _bytes = Pointer<Uint8>.fromAddress(address).asTypedList(capacity * 4);
}

/// A snapshot slot of a [PoseStore]: the block that its last sent value
/// names.
final class PoseSlot {
  PoseSlot._();
  int _address = 0;
}

/// The sim side: blocks, the slots that hold them, and the UI's releases.
final class PoseStore {
  PoseStore({bool? poison})
    : poison = poison ?? Platform.environment['MCSM_POSE_POISON'] == '1';

  /// Debug: a block coming back is filled with NaN, so a read of a
  /// released pose shows (captures, fingerprints, `--mirror`).
  final bool poison;

  final _blocks = <int, _Block>{};

  /// Free blocks by capacity.
  final _free = <int, KeptList<_Block>>{};

  /// The snapshot slots by name.
  final _slots = <String, PoseSlot>{};

  /// Blocks dropped from every slot, waiting for the UI's release.
  final _dropped = KeptList<_Block>();

  /// The UI's latest released frame.
  int released = -1;

  int get blocks => _blocks.length;

  // alloc-cold: a diagnostics line now and then.
  /// The native bytes the blocks take, in use and pooled (the memory
  /// census).
  int get bytes => _blocks.values.fold(0, (n, b) => n + b.capacity * 4);
  int get freeBlocks => _free.values.fold(0, (n, l) => n + l.length);

  /// [joints]' values in a block of their own: its address and float count.
  (int address, int floats) write(List<JointValue> joints) =>
      (writeAddress(joints), joints.length * poseFloatsPerJoint);

  /// [write]'s block address alone (perf: a record per pose a frame).
  int writeAddress(List<JointValue> joints) {
    final n = joints.length * poseFloatsPerJoint;
    final b = _take(n);
    final d = b.view;
    for (var i = 0, o = 0; i < joints.length; i++, o += poseFloatsPerJoint) {
      final q = joints[i].rotation.storage, t = joints[i].translation.storage;
      d
        ..[o] = q[0]
        ..[o + 1] = q[1]
        ..[o + 2] = q[2]
        ..[o + 3] = q[3]
        ..[o + 4] = t[0]
        ..[o + 5] = t[1]
        ..[o + 6] = t[2];
    }
    return b.address;
  }

  /// [b] in a block of its own (an Enlighten map's texels: the renderer's
  /// isolate reads them in place); its address. A slot must hold it
  /// ([hold]) for it to come back.
  int writeBytes(Uint8List b) {
    final blk = _take((b.length + 3) >> 2);
    blk.bytes.setRange(0, b.length, b);
    return blk.address;
  }

  _Block _take(int floats) {
    // Capacity in whole cache lines.
    final cap = poseBlockCapacity(floats);
    final pool = _free[cap];
    if (pool != null && pool.isNotEmpty) return pool.removeLast();
    final raw = malloc<Uint8>(cap * 4 + _line);
    final aligned = (raw.address + _line - 1) & ~(_line - 1);
    final b = _Block(raw, aligned, cap);
    _blocks[aligned] = b;
    return b;
  }

  /// The snapshot slot of [name], made on the first ask.
  PoseSlot slot(String name) => _slots[name] ?? _newSlot(name);

  // alloc-cold: once per slot name
  PoseSlot _newSlot(String name) => _slots[name] = PoseSlot._();

  /// The block that slot [slot] names, 0 for none.
  int held(String slot) => _slots[slot]?._address ?? 0;

  /// Snapshot slot [slot] now names [address] (0: no block) in the
  /// snapshot of [frame]; the block it named before is dropped by it.
  void hold(String slot, int address, int frame) =>
      holdAt(this.slot(slot), address, frame);

  /// [hold] of a slot that [slot] gave.
  void holdAt(PoseSlot slot, int address, int frame) {
    final prev = slot._address;
    if (prev == address) return;
    if (prev != 0) {
      final b = _blocks[prev]!;
      if (--b.refs == 0) {
        b.droppedAt = frame;
        if (!b.waiting) {
          b.waiting = true;
          _dropped.add(b);
        }
      }
    }
    slot._address = address;
    if (address == 0) return;
    final b = _blocks[address]!;
    if (b.refs++ == 0) b.droppedAt = -1;
  }

  /// The first [n] of [ints] in a block of their own, held by the records
  /// slot for [frame] (the last frame's records dropped by it): a frame's
  /// pose records cross as an address (perf: the records copied, then
  /// copied again by the send, each frame).
  int writeRecords(Int64List ints, int n, int frame) {
    final b = _take(n * 2);
    b.ints.setRange(0, n, ints);
    hold(_recordsSlot, b.address, frame);
    return b.address;
  }

  static const _recordsSlot = '#pose records';

  /// A block written this frame that no slot took (a pose packed but not
  /// sent): back to the pool at once.
  void discardUnheld(int address) {
    final b = _blocks[address];
    if (b == null || b.refs > 0 || b.droppedAt >= 0) return;
    _recycle(b, released);
  }

  /// The UI applied the snapshot of [frame] and no longer reads what it
  /// replaced: blocks dropped by that frame or earlier come back.
  void release(int frame) {
    if (frame <= released) return;
    released = frame;
    var keep = 0;
    for (var i = 0; i < _dropped.length; i++) {
      final b = _dropped[i];
      if (b.refs > 0) {
        // Held again since it was dropped: it stays with its slots.
        b.waiting = false;
      } else if (b.droppedAt <= frame) {
        b.waiting = false;
        _recycle(b, frame);
      } else {
        _dropped[keep++] = b;
      }
    }
    _dropped.length = keep;
    if (frame - _sweptAt >= _idleFrames) {
      _sweptAt = frame;
      _freeIdle(frame - _idleFrames);
    }
  }

  /// Blocks back in their pools this many frames are freed: the pools are
  /// by size, and each scene's Enlighten maps and characters bring sizes of
  /// their own, so pools of closed scenes' sizes kept their native memory
  /// for good. A block's views by address are made again if a later block
  /// takes its address.
  static const _idleFrames = 600;
  int _sweptAt = 0;

  // alloc-cold: every few hundred frames.
  void _freeIdle(int before) {
    for (final pool in _free.values) {
      pool.removeWhere((b) {
        if (b.idleSince >= before) return false;
        _blocks.remove(b.address);
        malloc.free(b.raw);
        return true;
      });
    }
    _free.removeWhere((_, pool) => pool.isEmpty);
  }

  void _recycle(_Block b, int frame) {
    b
      ..droppedAt = -1
      ..idleSince = frame;
    if (poison) b.view.fillRange(0, b.capacity, double.nan);
    (_free[b.capacity] ??= KeptList<_Block>()).add(b);
  }

  /// Frees every block (the session is over and the UI holds none).
  void dispose() {
    for (final b in _blocks.values) {
      malloc.free(b.raw);
    }
    _blocks.clear();
    _free.clear();
    _slots.clear();
    _dropped.clear();
  }
}

/// Pose records' ints at [address] ([PoseStore.writeRecords]) as a view
/// over the block's capacity, kept per address in the reading isolate.
Int64List poseRecordInts(int address, int n) {
  final cap = poseBlockCapacity(n * 2) ~/ 2;
  final had = _recordViews[address];
  if (had != null && had.length == cap) return had;
  // Blocks idle for a while are freed and their addresses come again in
  // others: the views stay a handful.
  if (_recordViews.length > _maxViews) _recordViews.clear();
  return _recordViews[address] = Pointer<Int64>.fromAddress(
    address,
  ).asTypedList(cap);
}

final _recordViews = <int, Int64List>{};

/// How many views by address a reading isolate keeps before it starts over.
const _maxViews = 4096;
