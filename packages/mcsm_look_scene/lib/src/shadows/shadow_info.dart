// The info ring: each frame's caster rows and screen tiles as the GPU reads them.
part of 'shadows.dart';

/// tt_shadow_info's rows and the apply passes' screen tiles, written from
/// the CPU once per [TtShadows.render] into the next slot of a ring, so a
/// slot is not rewritten while a frame in flight may still read it.
class _InfoRing {
  _InfoRing()
    : this._(
        [for (var i = 0; i < 3; i++) _newInfoTexture()],
        [for (var i = 0; i < 3; i++) _newTileTexture()],
      );
  _InfoRing._(this.textures, this.tiles)
    : texture = textures[0],
      tileTexture = tiles[0];

  /// The rows ([TtShadows.info]), one texture per slot.
  final List<gpu.Texture> textures;

  /// The apply passes' screen tiles (shadow_tiles.dart): per map row, 20 × 10
  /// cells of two texels, the cell's rectangle (u0, v0, u1, v1; empty when
  /// the map has no quad there) and the quad's depth max(cell min, a). One
  /// per slot.
  final List<gpu.Texture> tiles;
  var cursor = 0;

  /// The current slot's rows and tiles (kept with [cursor], so a draw's
  /// bind reads them without indexing).
  gpu.Texture texture, tileTexture;

  // Per slot, the newest submission when the ring moved past it (the last
  // that may read the slot's rows, tiles and retained draws' buffer).
  final List<int> _readThrough = [];

  /// Whether the occlusion surfaces read the rows as a uniform block
  /// (TtShadowInfo: Metal, tt_shadow_occlusion8*.frag) instead of the
  /// texture: the same float32 values, each slot with a buffer of its own.
  bool block = false;
  final _buffers = <gpu.BufferView>[];

  /// The block a pass bound last ([TtShadows] resets it with its bindings).
  Object? bound;

  /// The rows a non-receiver reads (the black placeholder texture's zeros).
  static gpu.BufferView? _zero;

  /// The rows the surfaces read: casters, the camera, the projectors
  /// (TtShadowInfo's 81 of the texture's 96; impellerc caps a shader's
  /// uniforms at 6208 bytes).
  static const _blockRows = TtShadows.lightRow + TtShadows.maxLights;
  static const _bytes = 4 * _blockRows * 16;

  static gpu.Texture _newInfoTexture() => gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    4,
    TtShadows.infoRows,
    format: gpu.PixelFormat.r32g32b32a32Float,
  );

  static gpu.Texture _newTileTexture() => gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    TtShadows.tileTexels,
    TtShadows.maxCasters,
    format: gpu.PixelFormat.r32g32b32a32Float,
  );

  /// This frame's rows as a uniform block (its slot's buffer).
  gpu.BufferView get view {
    while (_buffers.length < textures.length) {
      _buffers.add(
        gpu.BufferView(
          gpu.gpuContext.createDeviceBuffer(
            gpu.StorageMode.hostVisible,
            _bytes,
          ),
          offsetInBytes: 0,
          lengthInBytes: _bytes,
        ),
      );
    }
    return _buffers[cursor];
  }

  static gpu.BufferView get zeroView => _zero ??= gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData(_bytes)),
    offsetInBytes: 0,
    lengthInBytes: _bytes,
  );

  /// Grows the ring to three slots per view ([TtShadows.reserveViews]).
  void reserve(int views) {
    final want = 3 * views;
    while (textures.length < want) {
      textures.add(_newInfoTexture());
      tiles.add(_newTileTexture());
    }
  }

  /// Moves to the next slot and uploads this frame's [rows], and [tileRows]
  /// when the frame staged them.
  void advance(Float32List rows, Float32List? tileRows) {
    while (_readThrough.length < textures.length) {
      _readThrough.add(0);
    }
    _readThrough[cursor] = rendererSubmissions.latestSubmission;
    cursor = (cursor + 1) % textures.length;
    texture = textures[cursor];
    tileTexture = tiles[cursor];
    if (GpuWriteHazards.unsafe(_readThrough[cursor])) {
      GpuWriteHazards.note('shadow info ring');
    }
    if (block) {
      view.buffer.overwrite(ByteData.sublistView(rows, 0, 4 * _blockRows * 4));
    } else {
      texture.overwrite(ByteData.sublistView(rows));
    }
    if (tileRows != null) {
      tileTexture.overwrite(ByteData.sublistView(tileRows));
    }
  }
}
