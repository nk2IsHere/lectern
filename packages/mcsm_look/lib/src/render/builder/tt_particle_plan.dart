part of 'tt_frame_builder.dart';

/// S1's particles on the renderer, as the look draws each emitter's bucket
/// through flutter_scene: TtParticle (additive: TtParticleAdd) over
/// flutter_scene's plain unskinned stage, unlit, premultiplied "over" (the
/// additive program writes alpha 0), depth test without depth write, no
/// culling, no fog, × the frame's exposure; after the scene's blended
/// meshes, sprite buckets before streaks. Not ported yet: `Emitter - Soft
/// Depth Test` (TtParticleSoft reads flutter_scene's FragInfo and the
/// opaque depth): those buckets draw without the fade.
extension _TtParticlePlan on TtFrameBuilder {
  List<DrawPlan> _particleDraws(
    FrameSource source,
    TtCamera camera,
    Uint8List frameInfo,
    Uint8List viewInfo,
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
    final params = Float32List.fromList([
      exposure, 0, 0, 0, // misc: exposure, fog off
      0, 0, 0, 0, // fog_color
      0, 1, 0, 0, // fog_params
    ]).buffer.asUint8List();
    final object = TtFrameBuilder._objectBlock(Matrix4.identity());
    return [
      for (final streak in const [false, true])
        for (final b in buckets)
          if (b.streak == streak)
            DrawPlan(
              label: 'particles ${b.texture}',
              vertex: 'S1/UnskinnedVertex.vert',
              pixel: b.additive
                  ? 'S1/TtParticleAdd.frag'
                  : 'S1/TtParticle.frag',
              geometry: InlineGeometry(
                _vertices(b),
                72,
                _registers,
                b.count * 6,
              ),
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
              vertexResources: StageResources(
                blocks: {'S1Object': object, 'FrameInfo': frameInfo},
              ),
              pixelResources: StageResources(
                blocks: {'ViewInfo': viewInfo, 'MaterialParams': params},
                textures: {
                  'diffuse_map': b.texture == null
                      ? TtFrameBuilder._white
                      : TtFrameBuilder._file(b.texture),
                },
                samplers: {0: _atlasSampler(b.texture)},
              ),
            ),
    ];
  }

  /// The meshes' 72-byte vertex layout (position, normal, two UV sets,
  /// colour, tangent) as InlineGeometry registers.
  static const _registers = {
    0: ('R32G32B32_FLOAT', 0),
    1: ('R32G32B32_FLOAT', 12),
    2: ('R32G32_FLOAT', 24),
    3: ('R32G32_FLOAT', 32),
    4: ('R32G32B32A32_FLOAT', 40),
    5: ('R32G32B32A32_FLOAT', 56),
  };

  /// The atlas's sampling from its T3Texture sidecar (`filter`, `mipCount`,
  /// `wrapU`/`wrapV`; none: point-sampled, repeat), as the exe samples the
  /// particle texture (formats/telltale/visual/particles.md "The atlas
  /// sampler").
  SamplerState _atlasSampler(String? texture) {
    final dot = texture?.lastIndexOf('.') ?? -1;
    final info = texture == null
        ? null
        : sliceTextureInfo(
            slice,
            dot < 0 ? texture : texture.substring(0, dot),
          );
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

  /// [b]'s quads in the meshes' 72-byte layout (position, normal, two UV
  /// sets, colour, tangent), positions mirrored into flutter_scene's frame.
  static Uint8List _vertices(ParticleBucket b) {
    final n = b.count * 6;
    final out = Float32List(n * 18);
    for (var i = 0; i < n; i++) {
      final o = i * 18;
      out
        ..[o] = b.positions[i * 3]
        ..[o + 1] = b.positions[i * 3 + 1]
        ..[o + 2] = -b.positions[i * 3 + 2]
        ..[o + 5] = 1
        ..[o + 6] = b.uvs[i * 2]
        ..[o + 7] = b.uvs[i * 2 + 1]
        ..setRange(o + 10, o + 14, b.colors, i * 4);
    }
    return out.buffer.asUint8List();
  }
}
