part of 's2_frame_runner.dart';

/// sRGB views of 8-bit RGBA targets. flutter_gpu views cannot change a
/// texture's format (the spec's engine gaps), so each such target gets an
/// sRGB twin of the same bytes: a pass that draws through an sRGB view
/// draws into the twin (encoding as it writes, blending linear) and its
/// bytes go back to the target after the pass; a pass that samples through
/// one samples the twin, refreshed from the target first. The copies go
/// through a buffer, since a texture copy needs equal formats.
/// A draw's target textures, its vertex stage's then its pixel stage's in
/// binding order (a plan's draws are not changed once made).
List<S2TargetTexture> _targetTexturesOf(S2DrawPlan d) => [
  for (final res in [d.vertexResources, d.pixelResources])
    for (final t in res.textures.values)
      if (t is S2TargetTexture) t,
];

extension _RunnerSrgb on S2FrameRunner {
  bool _srgbCapable(String target) {
    final f = _specs[target]?.format;
    return f == 'R8G8B8A8_UNORM' || f == 'RGBA8';
  }

  gpu.Texture _twin(String target) {
    final base = targets[target]!;
    final had = _srgbTwins[target];
    if (had != null && had.width == base.width && had.height == base.height) {
      return had;
    }
    _texGen++;
    return _srgbTwins[target] = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      base.width,
      base.height,
      format: gpu.PixelFormat.r8g8b8a8UNormIntSRGB,
      enableRenderTargetUsage: true,
      enableShaderReadUsage: true,
    );
  }

  gpu.DeviceBuffer _staging(int bytes) {
    final had = _srgbStaging;
    if (had != null && had.sizeInBytes >= bytes) return had;
    return _srgbStaging = gpu.gpuContext.createDeviceBuffer(
      gpu.StorageMode.devicePrivate,
      bytes,
    );
  }

  /// Copies [from]'s bytes into [to] (same size, 4 bytes a texel).
  void _copyBytes(gpu.CommandBuffer cb, gpu.Texture from, gpu.Texture to) {
    _copies++;
    final bytes = from.width * from.height * 4;
    final buf = _staging(bytes);
    cb
      ..copyTextureRegionToBuffer(
        from,
        buf,
        x: 0,
        y: 0,
        width: from.width,
        height: from.height,
      )
      ..copyBufferToTexture(
        gpu.BufferView(buf, offsetInBytes: 0, lengthInBytes: bytes),
        gpu.TextureRegion(to),
      );
  }

  /// Brings target [t]'s own bytes up to date when its twin holds newer
  /// ones (drawn through an sRGB view since), before a pass reads or keeps
  /// them as stored.
  void _srgbSyncBase(gpu.CommandBuffer cb, String t) {
    if (!_baseStale.remove(t)) return;
    _copyBytes(cb, _twin(t), targets[t]!);
    _passLog?.add('blit srgb out $t');
  }

  /// Brings [t]'s twin up to date when the target holds newer bytes.
  void _srgbSyncTwin(gpu.CommandBuffer cb, String t) {
    if (_srgbTwins.containsKey(t) && !_twinStale.remove(t)) return;
    _twinStale.remove(t);
    _copyBytes(cb, targets[t]!, _twin(t));
    _passLog?.add('blit srgb in $t');
  }

  /// Before render pass [r]: the bytes its draws sample and the attachments
  /// it keeps, in the view each is used through. The copies are lazy: a
  /// target drawn through an sRGB view and then read through one (PostColor
  /// into SMAA's final pass, SMAA's into FinalResolve) needs none.
  /// Each texture object is looked at once a pass: a sync only ever clears
  /// a stale mark, so a second look at the same target and view does
  /// nothing (the G-buffer and main passes' thousands of draws share a
  /// few targets).
  void _srgbBefore(gpu.CommandBuffer cb, S2RenderPassPlan r) {
    final pass = ++_srgbPass;
    for (final d in r.draws) {
      // A draw's sRGB-capable inputs, found again only when a target was
      // made since (_texGen): most draws read none.
      final cache = _cacheOf(d);
      var ts = cache.targets;
      if (ts == null || cache.targetsGen != _texGen) {
        ts = cache.targets = [
          for (final t in _targetTexturesOf(d))
            if (_srgbCapable(t.target)) t,
        ];
        cache.targetsGen = _texGen;
      }
      for (final t in ts) {
        // Each target and view once a pass (a sync only ever clears a
        // stale mark): by name, as many draws read the same target through
        // texture objects of their own.
        final seen = t.srgb ? _srgbSeenTwin : _srgbSeenBase;
        if (seen[t.target] == pass) continue;
        seen[t.target] = pass;
        if (t.srgb) {
          _srgbSyncTwin(cb, t.target);
        } else {
          _srgbSyncBase(cb, t.target);
        }
      }
    }
    for (final c in r.colors) {
      if (!_srgbCapable(c.target)) continue;
      if (c.srgb) {
        if (c.clear == null) _srgbSyncTwin(cb, c.target);
      } else if (c.clear == null) {
        _srgbSyncBase(cb, c.target);
      } else {
        _baseStale.remove(c.target);
      }
    }
  }

  /// The texture colour attachment [c] draws into.
  gpu.Texture _colorTexture(S2Attachment c) =>
      c.srgb && _srgbCapable(c.target) ? _twin(c.target) : targets[c.target]!;

  /// After render pass [r]: which copy of each attachment is now the newer.
  void _srgbAfter(gpu.CommandBuffer cb, S2RenderPassPlan r) {
    for (final c in r.colors) {
      if (!_srgbCapable(c.target)) continue;
      if (c.srgb) {
        _baseStale.add(c.target);
        _twinStale.remove(c.target);
      } else {
        _twinStale.add(c.target);
      }
    }
  }

  /// Before dispatch [c]: the targets it samples or writes, as stored; a
  /// storage write leaves their twins behind.
  void _srgbCompute(gpu.CommandBuffer cb, S2DispatchPlan c) {
    for (final t in c.resources.textures.values) {
      if (t is S2TargetTexture && _srgbCapable(t.target)) {
        _srgbSyncBase(cb, t.target);
      }
    }
    for (final st in c.resources.storage.values) {
      if (st is S2ImageRef && _srgbCapable(st.target)) {
        _srgbSyncBase(cb, st.target);
        _twinStale.add(st.target);
      }
    }
  }
}
