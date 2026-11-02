// The shadow map atlas: its layout for the casters in view and its textures.
part of 'shadows.dart';

/// The atlas the frame's maps are drawn into ([TtShadows.layoutFor]), owned
/// by one [TtShadows].
class _ShadowAtlas {
  int cols = TtShadows.minGrid, rows = TtShadows.minGrid;
  var _smallerFor = 0;

  /// The layouts the atlas has had (made or changed; the run log's summary),
  /// the last 16, and the largest number of tiles.
  final layouts = <String>[];
  var largestTiles = 0;

  /// Atlases of earlier layouts by (columns, rows), with the frame each was
  /// put aside: a layout that comes back within [TtShadows.spareFrames]
  /// takes its atlas again (perf4: TownFairHall's crowd moves between 7×7,
  /// 6×6 and 7×6 every few seconds, and each change made a new 150–200 MB
  /// atlas; GPU memory goes only when the Dart object is collected, so it
  /// piled up between collections). At most [TtShadows.maxSpares] are kept.
  /// Every frame that reads the atlas clears it first (the pass opens with
  /// the first map drawn; a frame with none reads no caster row), so an
  /// atlas taken again draws as a new one.
  final _spareAtlases = <(int, int), (gpu.Texture, int)>{};
  (int, int)? _atlasSize;
  var _layoutFrame = 0;

  /// The maps' atlas and its depth, made when the first map is drawn: a
  /// scene host that is preloaded, or never has a caster in view, holds none
  /// (36 MB at 3 × 3).
  gpu.Texture? texture;
  gpu.Texture? depth;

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
  void layout(int casters) {
    _layoutFrame++;
    if (_spareAtlases.isNotEmpty) _dropSpares();
    final (c, r) = TtShadows.layoutFor(casters);
    if (c == cols && r == rows) {
      _smallerFor = 0;
      return;
    }
    // A smaller layout: the larger atlas still holds every map (tile i at
    // (i % cols, i ~/ cols)); keep it a while (no churn at a shot's edge).
    if (math.min(casters, TtShadows.maxCasters) <= cols * rows &&
        ++_smallerFor < TtShadows.shrinkAfter) {
      return;
    }
    _smallerFor = 0;
    cols = c;
    rows = r;
    if (texture != null) allocate();
  }

  void _dropSpares() {
    _spareAtlases.removeWhere(
      (_, v) => _layoutFrame - v.$2 > TtShadows.spareFrames,
    );
  }

  void allocate() {
    if ((texture, _atlasSize) case (final old?, final size?)) {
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
    final size = (cols, rows);
    texture = _spareAtlases.remove(size)?.$1 ?? _atlasTexture(cols, rows);
    _atlasSize = size;
    depth = _depthTexture(cols, rows);
    if (layouts.length == 16) layouts.removeAt(0);
    layouts.add('$cols×$rows');
    largestTiles = math.max(largestTiles, cols * rows);
  }
}
