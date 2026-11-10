import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;

/// The S2 frame's constant-buffer data: a bump allocator over host-visible
/// blocks, four frames in turn (two frames on the GPU, one recording, one
/// spare). It stands in for flutter_gpu's HostBuffer, which writes past a
/// block's end when an emplacement doesn't fit its remainder (it checks the
/// start, not the end) and grows a frame's block list on every overflow;
/// S2's frames emplace 12 KB light blocks thousands of times.
///
/// An emplacement copies into a CPU copy of its block, and [flush] writes
/// each block's used bytes to the GPU once, before the frame is submitted:
/// a heavy shot's thousands of emplacements each crossed into the engine
/// (a non-leaf call) to write their own few hundred bytes.
class S2UniformRing {
  static const _blockBytes = 4 << 20;
  static const _frames = 4;

  final _blocks = List.generate(_frames, (_) => <gpu.DeviceBuffer>[]);

  /// Each block's bytes as this frame writes them, and how far.
  final _staging = <Uint8List>[];
  final _used = <int>[];
  int _frame = 0, _block = 0, _offset = 0;

  /// The context's uniform alignment, asked once (a call into the engine).
  late final int _align = gpu.gpuContext.minimumUniformByteAlignment;

  /// Starts the next frame's blocks.
  void reset() {
    _frame = (_frame + 1) % _frames;
    _block = 0;
    _offset = 0;
    _used.fillRange(0, _used.length, 0);
  }

  /// [bytes] placed in this frame's blocks, aligned for a uniform binding;
  /// on the GPU once [flush]ed.
  gpu.BufferView emplace(Uint8List bytes) {
    final n = bytes.length;
    final align = _align;
    var at = (_offset + align - 1) ~/ align * align;
    final list = _blocks[_frame];
    if (n > _blockBytes) {
      final own = gpu.gpuContext.createDeviceBuffer(
        gpu.StorageMode.hostVisible,
        n,
      )..overwrite(ByteData.sublistView(bytes));
      return gpu.BufferView(own, offsetInBytes: 0, lengthInBytes: n);
    }
    if (list.isEmpty || at + n > _blockBytes) {
      if (list.isNotEmpty) _block++;
      at = 0;
    }
    while (list.length <= _block) {
      list.add(
        gpu.gpuContext.createDeviceBuffer(
          gpu.StorageMode.hostVisible,
          _blockBytes,
        ),
      );
    }
    while (_staging.length <= _block) {
      _staging.add(Uint8List(_blockBytes));
      _used.add(0);
    }
    _staging[_block].setRange(at, at + n, bytes);
    _offset = at + n;
    if (_offset > _used[_block]) _used[_block] = _offset;
    return gpu.BufferView(list[_block], offsetInBytes: at, lengthInBytes: n);
  }

  /// Writes this frame's blocks to the GPU: before the frame that binds
  /// them is submitted.
  void flush() {
    final list = _blocks[_frame];
    for (var b = 0; b < list.length && b < _used.length; b++) {
      final n = _used[b];
      if (n == 0) continue;
      if (!list[b].overwrite(ByteData.sublistView(_staging[b], 0, n))) {
        throw StateError('S2 uniform write of $n bytes failed');
      }
    }
  }
}
