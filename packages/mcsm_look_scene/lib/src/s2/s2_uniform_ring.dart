import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;

/// The S2 frame's constant-buffer data: a bump allocator over host-visible
/// blocks, four frames in turn (two frames on the GPU, one recording, one
/// spare). It stands in for flutter_gpu's HostBuffer, which writes past a
/// block's end when an emplacement doesn't fit its remainder (it checks the
/// start, not the end) and grows a frame's block list on every overflow;
/// S2's frames emplace 12 KB light blocks thousands of times.
class S2UniformRing {
  static const _blockBytes = 4 << 20;
  static const _frames = 4;

  final _blocks = List.generate(_frames, (_) => <gpu.DeviceBuffer>[]);
  int _frame = 0, _block = 0, _offset = 0;

  /// Starts the next frame's blocks.
  void reset() {
    _frame = (_frame + 1) % _frames;
    _block = 0;
    _offset = 0;
  }

  /// [bytes] copied into this frame's blocks, aligned for a uniform binding.
  gpu.BufferView emplace(ByteData bytes) {
    final n = bytes.lengthInBytes;
    final align = gpu.gpuContext.minimumUniformByteAlignment;
    var at = (_offset + align - 1) ~/ align * align;
    final list = _blocks[_frame];
    if (n > _blockBytes) {
      final own = gpu.gpuContext.createDeviceBuffer(
        gpu.StorageMode.hostVisible,
        n,
      )..overwrite(bytes);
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
    final buffer = list[_block];
    if (!buffer.overwrite(bytes, destinationOffsetInBytes: at)) {
      throw StateError('S2 uniform write at $at ($n bytes) failed');
    }
    _offset = at + n;
    return gpu.BufferView(buffer, offsetInBytes: at, lengthInBytes: n);
  }
}
