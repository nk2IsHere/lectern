part of 'frame_runner.dart';

/// What a closed scene alone held on the GPU, let go once the scenes open
/// after it have had their frames and warm-ups (RenderHost's release).
extension RunnerRelease on FrameRunner {
  /// A scene closed: what is asked for from now on is the open scenes';
  /// the epoch to give [release].
  int closed() {
    pulled?.closed();
    _targetEpoch++;
    return assets.closed();
  }

  /// Lets go of the textures, meshes and cooked scenes nothing asked for
  /// since the close [closed] returned [since] (but what a scene in
  /// [keepOwners] asked for, and the predicted [held] scene's loads), and
  /// the targets no plan named since then; a live draw keeps what it
  /// holds. A line for the log.
  // alloc-cold: once per scene close.
  String release(int since, {String? held, int keepOwners = 0}) {
    final loads = assets.release(since, held: held, keepOwners: keepOwners);
    final cooked = pulled?.release(since, keepOwners) ?? 0;
    final named = _ensured;
    var dropped = 0, bytes = 0;
    for (final name in [...targets.keys]) {
      if (named != null && named.containsKey(name)) continue;
      if ((_namedAt[name] ?? 0) >= since) continue;
      final s = _specs.remove(name);
      targets.remove(name);
      _namedAt.remove(name);
      _views.removeWhere((k, _) => k.startsWith('$name|'));
      _srgbViews.remove(name);
      _stencilCopies.remove(name);
      if (s != null) bytes += targetBytes(s);
      dropped++;
    }
    if (dropped > 0) _texGen++;
    return '$loads textures and meshes, $cooked cooked scenes, $dropped '
        'targets (${bytes >> 20} MB)';
  }

  /// The scenes asking now, a bit each (Assets.owners).
  set owners(int m) {
    assets.owners = m;
    pulled?._scenes.owners = m;
  }

  /// What the runner keeps, counted (the memory census).
  // alloc-cold: a diagnostics line now and then.
  String get census {
    final (n, bytes) = targetsHeld;
    final gpuBytes = <String>[
      for (final MapEntry(:key, :value) in gpu.GpuMemory.bytes.entries)
        '$key ${value >> 20}',
    ];
    final counts = gpu.GpuMemory.counts;
    return 'targets $n (${bytes >> 20} MB), pipelines ${_pipelines.length}, '
        'compute ${_computePipelines.length}/${_computeSetups.length}, plan '
        'buffers ${_buffers.length}, '
        'constants ${_constants.length}, views ${_views.length}, roleViews '
        '${_roleViews.length}, uniformViews ${_uniformViews.length}, inline '
        '${_inlineSlots.length}, stencilDraws ${_stencilDraws.length}, pulled '
        '${pulled?._scenes.length}(+${pulled?._scenes.looseAlive}) scenes; '
        'assets: ${assets.census}; gpu MB '
        '${gpuBytes.join(', ')}; gpu objects $counts';
  }

  /// The render targets held and their bytes (diagnostics).
  (int, int) get targetsHeld {
    var bytes = 0;
    for (final s in _specs.values) {
      bytes += targetBytes(s);
    }
    return (_specs.length, bytes);
  }
}

extension on Pulled {
  /// A scene closed (RunnerRelease.closed).
  void closed() => _scenes.epoch++;

  /// Lets go of the cooked scenes nothing asked for since [since] and no
  /// scene in [keepOwners] asked for.
  int release(int since, int keepOwners) =>
      _scenes.loosen(since, keepOwners: keepOwners);
}

/// [s]'s bytes as allocated, near enough (the driver's padding not
/// counted): texel size by format, layers, samples and a mip chain's third.
int targetBytes(TargetSpec s) {
  final f = s.format;
  final texel = f.startsWith('R32G32B32A32')
      ? 16
      : f.startsWith('R16G16B16A16') || f.startsWith('R32G32_') || f == 'D32S8'
      ? 8
      : f.startsWith('R16_') || f.startsWith('R8G8_') || f.startsWith('D16')
      ? 2
      : f.startsWith('R8_') || f.startsWith('A8')
      ? 1
      : 4;
  final base = s.width * s.height * s.layers * s.samples * texel;
  return s.mips > 1 ? base * 4 ~/ 3 : base;
}
