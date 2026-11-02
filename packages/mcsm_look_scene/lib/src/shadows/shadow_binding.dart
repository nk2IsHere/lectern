part of 'shadows.dart';

extension _ShadowBinding on TtShadows {
  /// The depth surfaces' TtDepthParams (gathered from [m]'s block) and
  /// diffuse map, as the material would bind them.
  /// [m]'s TtDepthParams block, gathered from its MaterialParams (the same
  /// bytes every call until the next gather).
  Uint8List _gatherDepthParams(PreprocessedMaterial m) {
    final p = m.parameters;
    final offsets = _depthOffsets[m] ??= [
      for (final n in TtShadows.depthParams) p.offsetOf(n),
    ];
    final raw = p.rawBlock;
    final src = raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
    for (var i = 0; i < offsets.length; i++) {
      _depthBytes.setRange(i * 16, i * 16 + 16, src, offsets[i]);
    }
    return _depthBytes;
  }

  void _bindDepthCommon(
    PreprocessedMaterial m,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    _gatherDepthParams(m);
    final p = m.parameters;
    pass.bindUniform(
      fragment.cachedUniformSlot('TtDepthParams'),
      transients.emplace(_depthBlock),
    );
    final (texture, sampler) = p.resolvedSampler('diffuse_map');
    // Consecutive sets often share their diffuse map (the block atlas).
    _bindShared(
      pass,
      fragment,
      _syncBindCache(),
      4,
      'diffuse_map',
      texture,
      sampler,
    );
  }

  /// tt_shadow_caster.frag's inputs (the maps); other surfaces (not TtMesh)
  /// bind as their material does.
  bool _bindCasterSurface(
    RenderItem item,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    if (!identical(fragment, _casterShader)) return false;
    _bindDepthCommon(
      item.material as PreprocessedMaterial,
      pass,
      fragment,
      transients,
    );
    return true;
  }

  /// tt_shadow_occlusion.frag's inputs: a receiver's atlas, this frame's info
  /// and sRandomLookup; other materials get the placeholders their (former)
  /// default_white / default_black samplers bound.
  bool _bindOcclusionSurface(
    RenderItem item,
    gpu.RenderPass pass,
    gpu.Shader fragment,
    TransientWriter transients,
  ) {
    final merged = identical(fragment, _occlusionDepthShader);
    if (!merged && !identical(fragment, _occlusionShader)) return false;
    final m = item.material as PreprocessedMaterial;
    _bindDepthCommon(m, pass, fragment, transients);
    // What the pass's slots hold since the encoder last cleared them (a new
    // pipeline, flutter_scene P20): the frame's shared inputs are bound once
    // per pipeline run, not per draw (perf).
    final epoch = _syncBindCache();
    if (merged && !_prepassBound) {
      pass.bindUniform(
        fragment.cachedUniformSlot('TtPrepassInfo'),
        transients.emplace(ByteData.sublistView(_prepassForward)),
      );
      _prepassBound = epoch >= 0;
    }
    final receives = _receiving.contains(m);
    _bindShared(
      pass,
      fragment,
      epoch,
      0,
      'tt_shadow_atlas',
      receives ? atlas : Material.whitePlaceholder(null),
      receives ? _ShadowBinding._atlasSampler : _ShadowBinding._defaultSampler,
    );
    _bindInfo(pass, fragment, receives, epoch);
    _bindShared(
      pass,
      fragment,
      epoch,
      2,
      'random_lookup',
      receives ? _randomLookup! : Material.getBlackPlaceholderTexture(),
      receives ? _ShadowBinding._randomSampler : _ShadowBinding._defaultSampler,
    );
    _bindShared(
      pass,
      fragment,
      epoch,
      3,
      'tt_gobo_map',
      receives
          ? _goboMap ?? TtShadows.whitePlaceholder
          : TtShadows.whitePlaceholder,
      _ShadowBinding._goboSampler,
    );
    _bindShared(
      pass,
      fragment,
      epoch,
      5,
      'tt_shadow_tiles',
      receives ? tilesTexture : Material.getBlackPlaceholderTexture(),
      receives ? _ShadowBinding._infoSampler : _ShadowBinding._defaultSampler,
    );
    return true;
  }

  /// The occlusion surface's shared textures, as [_bindOcclusionSurface]
  /// binds them, each bound (retained draws record every binding).
  void _bindOcclusionTextures(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    bool receives,
  ) {
    void bind(String name, gpu.Texture t, gpu.SamplerOptions s) =>
        pass.bindTexture(fragment.cachedUniformSlot(name), t, sampler: s);
    bind(
      'tt_shadow_atlas',
      receives ? atlas : Material.whitePlaceholder(null),
      receives ? _ShadowBinding._atlasSampler : _ShadowBinding._defaultSampler,
    );
    _bindInfo(pass, fragment, receives, -2);
    bind(
      'random_lookup',
      receives ? _randomLookup! : Material.getBlackPlaceholderTexture(),
      receives ? _ShadowBinding._randomSampler : _ShadowBinding._defaultSampler,
    );
    bind(
      'tt_gobo_map',
      receives
          ? _goboMap ?? TtShadows.whitePlaceholder
          : TtShadows.whitePlaceholder,
      _ShadowBinding._goboSampler,
    );
    bind(
      'tt_shadow_tiles',
      receives ? tilesTexture : Material.getBlackPlaceholderTexture(),
      receives ? _ShadowBinding._infoSampler : _ShadowBinding._defaultSampler,
    );
  }

  void _bindShared(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    int epoch,
    int i,
    String name,
    gpu.Texture texture,
    gpu.SamplerOptions sampler,
  ) {
    if (identical(_boundTextures[i], texture) &&
        identical(_boundSamplers[i], sampler)) {
      return;
    }
    pass.bindTexture(
      fragment.cachedUniformSlot(name),
      texture,
      sampler: sampler,
    );
    if (epoch < 0) return;
    _boundTextures[i] = texture;
    _boundSamplers[i] = sampler;
  }

  /// The current encoder's bindings epoch (-1 without one: nothing is
  /// cached), the cache cleared when it moved.
  int _syncBindCache() {
    final enc = _encoder;
    final epoch = enc?.bindingsEpoch ?? -1;
    if (!identical(enc, _boundEncoder) || epoch != _boundEpoch || epoch < 0) {
      _boundEncoder = enc;
      _boundEpoch = epoch;
      _boundTextures.fillRange(0, _boundTextures.length, null);
      _boundSamplers.fillRange(0, _boundSamplers.length, null);
      _boundInfo = null;
      _prepassBound = false;
    }
    return epoch;
  }

  /// The rows a non-receiver reads (the black placeholder texture's zeros).
  static gpu.BufferView? _zeroInfo;

  /// [info]'s rows as a uniform block (its ring slot's buffer).
  gpu.BufferView get _infoView {
    while (_infoBuffers.length < _ring.length) {
      _infoBuffers.add(
        gpu.BufferView(
          gpu.gpuContext.createDeviceBuffer(
            gpu.StorageMode.hostVisible,
            TtShadows._infoBytes,
          ),
          offsetInBytes: 0,
          lengthInBytes: TtShadows._infoBytes,
        ),
      );
    }
    return _infoBuffers[_cursor];
  }

  static gpu.BufferView get _zeroInfoView => _zeroInfo ??= gpu.BufferView(
    gpu.gpuContext.createDeviceBufferWithCopy(ByteData(TtShadows._infoBytes)),
    offsetInBytes: 0,
    lengthInBytes: TtShadows._infoBytes,
  );

  /// Binds the caster rows for [fragment] (a receiver's, else zeros), as a
  /// uniform block or the [info] texture; [epoch] as [_bindShared] takes it
  /// (-2: bound unconditionally, the retained draws' recording).
  void _bindInfo(
    gpu.RenderPass pass,
    gpu.Shader fragment,
    bool receives,
    int epoch,
  ) {
    if (_infoBlock) {
      final view = receives ? _infoView : _zeroInfoView;
      if (epoch >= 0 && identical(_boundInfo, view)) return;
      pass.bindUniform(fragment.cachedUniformSlot('TtShadowInfo'), view);
      _boundInfo = epoch >= 0 ? view : null;
      return;
    }
    if (epoch == -2) {
      pass.bindTexture(
        fragment.cachedUniformSlot('tt_shadow_info'),
        receives ? info : Material.getBlackPlaceholderTexture(),
        sampler: receives ? _infoSampler : _defaultSampler,
      );
      return;
    }
    _bindShared(
      pass,
      fragment,
      epoch,
      1,
      'tt_shadow_info',
      receives ? info : Material.getBlackPlaceholderTexture(),
      receives ? _infoSampler : _defaultSampler,
    );
  }

  static final _atlasSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  static final _randomSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );
  static final _infoSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
  );

  /// The projector texture's sampler: linear, wrap (fx_bridgeShadow2_GOBO's
  /// header: filter linear, wrap repeat).
  static final _goboSampler = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.repeat,
    heightAddressMode: gpu.SamplerAddressMode.repeat,
  );

  static final _defaultSampler = gpu.SamplerOptions();

  /// The filter's taps on the RGBA32F layout: LINEAR, CLAMP
  /// (FX_OcclusionFilter's sampler).
  static final _linearClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.linear,
    magFilter: gpu.MinMagFilter.linear,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );

  static final _nearestClamp = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
}
