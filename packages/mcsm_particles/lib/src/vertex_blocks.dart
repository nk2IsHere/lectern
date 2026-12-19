import 'dart:typed_data';

/// Native memory that a fill writes its vertices into, which the block store
/// of the plan writer then takes without a copy.
abstract interface class VertexBlocks {
  /// A block of [length] bytes, the caller's until the store takes it.
  Uint8List reserve(int length);

  /// The address of the reserved [block].
  int addressOf(Uint8List block);

  /// The first [length] bytes of the reserved [block], reserved in its
  /// place.
  Uint8List trim(Uint8List block, int length);

  /// Frees [block] unless the store took it.
  void unreserve(Uint8List block);
}

/// The blocks of the plan writer's store on this isolate, null when its
/// plans carry their bytes. The fills of each frame reserve their vertices
/// from it.
VertexBlocks? vertexBlocks;
