part of 'look_passes.dart';

/// S1's particles on the renderer, each emitter's bucket through our sprite
/// program: unlit, premultiplied "over" (an additive bucket writes alpha
/// 0), depth test without depth write, no culling, no fog, × the frame's
/// exposure; after the scene's blended meshes, sprite buckets before
/// streaks. Not ported yet: `Emitter - Soft Depth Test` (the fade where a
/// particle nears the opaque depth): those buckets draw without it.
extension _TtParticlePlan on LookPasses {
  List<DrawPlan> _particleDraws(
    FrameSource source,
    MirroredCamera camera,
    Uint8List frameInfo,
    double exposure,
  ) {
    if (source is! ParticleSource) return const [];
    Vector3 m(Vector3 v) => Vector3(v.x, v.y, -v.z);
    final f = camera.forward.normalized();
    final right = f.cross(camera.up)..normalize();
    final up = right.cross(f)..normalize();
    final buckets = (source as ParticleSource).particles(
      ParticleCamera(
        position: m(camera.position),
        forward: m(f),
        right: m(right),
        up: m(up),
      ),
    );
    // Through our sprite program (sprite_draws.dart) as S1's texts: its
    // FrameInfo begins with the camera transform, our camera rows; the
    // quads are in the world (an identity object) in the meshes' 72-byte
    // layout; the colour scaled by the exposure, premultiplied, an
    // additive bucket's alpha written as 0.
    if (exposure != _particleExposure[0] || _particleSprites.isEmpty) {
      _particleExposure[0] = exposure;
      _particleSprites
        ..clear()
        ..add(
          frameSpriteBlock(
            const [1, 1, 1, 1],
            premultiplied: true,
            scale: exposure,
          ),
        )
        ..add(
          frameSpriteBlock(
            const [1, 1, 1, 1],
            premultiplied: true,
            alphaZero: true,
            scale: exposure,
          ),
        );
    }
    final sprite = _particleSprites[0], additive = _particleSprites[1];
    return [
      for (final streak in const [false, true])
        for (final b in buckets)
          if (b.streak == streak)
            spriteDraw(
              label: 'particles ${b.texture}',
              geometry: InlineGeometry(
                _newVertices(b),
                72,
                meshVertexSprites,
                b.count * 6,
              ),
              camera: frameInfo,
              object: spriteIdentityObject,
              sprite: b.additive ? additive : sprite,
              texture: b.texture == null
                  ? LookPasses._white
                  : LookPasses._file(b.texture),
              sampler: _atlasSamplers[b.texture] ??= _atlasSampler(b.texture),
              state: const DrawState(
                cull: 'none',
                depthWrite: false,
                blends: [
                  Blend(
                    enabled: true,
                    color: ['one', 'invSrcAlpha', 'add'],
                    alpha: ['one', 'invSrcAlpha', 'add'],
                  ),
                ],
              ),
              viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
            ),
    ];
  }

  // alloc-cold: once per particle texture
  /// The atlas's sampling from its T3Texture description (`filter`, `mipCount`,
  /// `wrapU`/`wrapV`; none: point-sampled, repeat), as the exe samples the
  /// particle texture (formats/telltale/visual/particles.md "The atlas
  /// sampler").
  SamplerState _atlasSampler(String? texture) {
    final dot = texture?.lastIndexOf('.') ?? -1;
    final info = texture == null
        ? null
        : _textureInfo(dot < 0 ? texture : texture.substring(0, dot));
    final linear = info?['filter'] == 'linear';
    final mips = ((info?['mipCount'] as num?) ?? 1) > 1;
    String wrap(String key) =>
        (info?[key] ?? 'repeat') == 'repeat' ? 'wrap' : 'clamp';
    return SamplerState(
      minLinear: linear,
      magLinear: linear,
      mipLinear: linear && mips,
      address: [wrap('wrapU'), wrap('wrapV'), 'wrap'],
    );
  }

  /// A copy of [b]'s vertices, marked rewritten: they are new bytes each
  /// frame, which the plan writer then copies without hashing them.
  Uint8List _newVertices(ParticleBucket b) {
    // alloc: the vertices of one frame
    final v = Uint8List.fromList(b.vertices);
    _slots.markRewritten(v);
    return v;
  }
}
