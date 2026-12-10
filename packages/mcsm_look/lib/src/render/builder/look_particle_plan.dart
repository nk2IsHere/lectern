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
    final sprite = frameSpriteBlock(
      const [1, 1, 1, 1],
      premultiplied: true,
      scale: exposure,
    );
    final additive = frameSpriteBlock(
      const [1, 1, 1, 1],
      premultiplied: true,
      alphaZero: true,
      scale: exposure,
    );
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
              sampler: _atlasSampler(b.texture),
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

  /// [_vertices] of [b], marked rewritten: they are new bytes each frame,
  /// which the plan writer then copies without hashing them.
  Uint8List _newVertices(ParticleBucket b) {
    final v = _vertices(b);
    _slots.markRewritten(v);
    return v;
  }

  /// [b]'s quads in the meshes' 72-byte layout (position, normal, two UV
  /// sets, colour, tangent), positions mirrored into flutter_scene's frame.
  static Uint8List _vertices(ParticleBucket b) {
    final n = b.count * 6;
    final out = Float32List(n * 18);
    // The colours copied as bits.
    final bits = out.buffer.asInt32List();
    final colors = b.colors.buffer.asInt32List(
      b.colors.offsetInBytes,
      b.colors.length,
    );
    final positions = b.positions, uvs = b.uvs;
    for (var i = 0; i < n; i++) {
      final o = i * 18;
      out
        ..[o] = positions[i * 3]
        ..[o + 1] = positions[i * 3 + 1]
        ..[o + 2] = -positions[i * 3 + 2]
        ..[o + 5] = 1
        ..[o + 6] = uvs[i * 2]
        ..[o + 7] = uvs[i * 2 + 1];
      bits
        ..[o + 10] = colors[i * 4]
        ..[o + 11] = colors[i * 4 + 1]
        ..[o + 12] = colors[i * 4 + 2]
        ..[o + 13] = colors[i * 4 + 3];
    }
    return out.buffer.asUint8List();
  }
}
