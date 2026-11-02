// The shadow map atlas: its layout for the casters in view and its textures.
part of 'shadows.dart';

extension _ShadowAtlas on TtShadows {
  static gpu.Texture _atlasTexture(int cols, int rows) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        cols * TtShadows.tile,
        rows * TtShadows.tile,
        format: gpu.PixelFormat.r32Float,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );

  static gpu.Texture _depthTexture(int cols, int rows) =>
      gpu.gpuContext.createTexture(
        gpu.StorageMode.deviceTransient,
        cols * TtShadows.tile,
        rows * TtShadows.tile,
        format: gpu.gpuContext.defaultDepthStencilFormat,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: false,
      );

  /// Sizes the atlas for this frame's [casters] maps.
  void _layout(int casters) {
    _layoutFrame++;
    if (_spareAtlases.isNotEmpty) _dropSpares();
    final (c, r) = TtShadows.layoutFor(casters);
    if (c == _cols && r == _tileRows) {
      _smallerFor = 0;
      return;
    }
    // A smaller layout: the larger atlas still holds every map (tile i at
    // (i % cols, i ~/ cols)); keep it a while (no churn at a shot's edge).
    if (math.min(casters, TtShadows.maxCasters) <= _cols * _tileRows &&
        ++_smallerFor < TtShadows.shrinkAfter) {
      return;
    }
    _smallerFor = 0;
    _cols = c;
    _tileRows = r;
    if (_atlas != null) _allocate();
  }

  void _dropSpares() {
    _spareAtlases.removeWhere(
      (_, v) => _layoutFrame - v.$2 > TtShadows.spareFrames,
    );
  }

  void _allocate() {
    if ((_atlas, _atlasSize) case (final old?, final size?)) {
      _spareAtlases[size] = (old, _layoutFrame);
      if (_spareAtlases.length > TtShadows.maxSpares) {
        (int, int)? oldest;
        var at = 0;
        _spareAtlases.forEach((k, v) {
          if (oldest == null || v.$2 < at) {
            oldest = k;
            at = v.$2;
          }
        });
        _spareAtlases.remove(oldest);
      }
    }
    final size = (_cols, _tileRows);
    _atlas = _spareAtlases.remove(size)?.$1 ?? _atlasTexture(_cols, _tileRows);
    _atlasSize = size;
    _depth = _depthTexture(_cols, _tileRows);
    if (layouts.length == 16) layouts.removeAt(0);
    layouts.add('$_cols×$_tileRows');
    largestTiles = math.max(largestTiles, _cols * _tileRows);
  }
}
