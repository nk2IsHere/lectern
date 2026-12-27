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
    _takeHalos(buckets);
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
    final dust = _sunlit == null ? sprite : _dustSprite(exposure);
    // alloc: once per view
    final view = _particleViews[frameInfo] ??= _ParticleView();
    view
      ..frame += 1
      ..drawn = 0;
    final out = view.draws..clear();
    for (final streak in const [false, true]) {
      for (var i = 0; i < buckets.length; i++) {
        final b = buckets[i];
        if (b.streak != streak) continue;
        out.add(
          _particleDraw(
            view,
            b,
            frameInfo,
            b.additive
                ? additive
                : identical(dust, sprite) || !_isDust(b.texture) || _glows(b)
                ? sprite
                : dust,
            b.texture == null ? LookPasses._white : LookPasses._file(b.texture),
            camera,
          ),
        );
      }
    }
    view.sweep();
    return out;
  }

  /// The draw of the bucket [b] in [view]: last frame's draw of its emitter
  /// while its sprite block, texture and the view's size hold. Its vertices
  /// and their count go by its role as this frame's bytes, marked rewritten.
  /// The plan writer then copies them without hashing them.
  DrawPlan _particleDraw(
    _ParticleView view,
    ParticleBucket b,
    Uint8List frameInfo,
    Uint8List sprite,
    TextureRef texture,
    MirroredCamera camera,
  ) {
    final keep =
        view.keeps[b.key] ??
        // alloc: an emitter's first draw in the view
        (view.keeps[b.key] = _ParticleKeep(_particleRoles.take()));
    if (keep.frame != view.frame) view.drawn++;
    keep.frame = view.frame;
    final vertices = keep.roles[0].block;
    // The emitter's next fill writes its quads again: a copy goes to the
    // plan, unless the quads are in a block of their own.
    final bytes = _frameBlocks[vertices] = b.owned
        ? b.vertices
        : keep.vertices.copy(b.vertices);
    if (_movedParticles(b.texture) case final v?) {
      final e = camera.position;
      // alloc: a view of the vertices of a flame
      final quads = Float32List.sublistView(bytes);
      bringNearer(quads, v.nearer, e.x, e.y, e.z, lower: v.lower);
    }
    _slots.markRewritten(bytes);
    final had = keep.draw;
    if (had != null &&
        identical(keep.sprite, sprite) &&
        identical(keep.texture, texture) &&
        keep.width == width &&
        keep.height == height) {
      return had;
    }
    keep
      ..sprite = sprite
      ..texture = texture
      ..width = width
      ..height = height;
    return keep.draw = _newParticleDraw(b.texture, vertices, frameInfo, keep);
  }

  // alloc-cold: an emitter's first draw, or one with another sprite block,
  // texture or view size.
  DrawPlan _newParticleDraw(
    String? atlas,
    Uint8List vertices,
    Uint8List frameInfo,
    _ParticleKeep keep,
  ) => spriteDraw(
    label: 'particles $atlas',
    geometry: InlineGeometry(vertices, 72, meshVertexSprites, 0),
    camera: frameInfo,
    object: spriteIdentityObject,
    sprite: keep.sprite!,
    texture: keep.texture!,
    sampler: _atlasSamplers[atlas] ??= _atlasSampler(atlas),
    state: _particleState,
    viewport: [0, 0, width.toDouble(), height.toDouble(), 0, 1],
  );

  static const _particleState = DrawState(
    cull: 'none',
    depthWrite: false,
    blends: [
      Blend(
        enabled: true,
        color: ['one', 'invSrcAlpha', 'add'],
        alpha: ['one', 'invSrcAlpha', 'add'],
      ),
    ],
  );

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
}

/// The roles of a kept particle draw: its vertices.
final _particleRoles = RolePool('S1 particles', const ['vertices']);

/// One view's kept particle draws by emitter, and the count of its frames.
final class _ParticleView {
  // alloc: once per view
  final keeps = HashMap<Object, _ParticleKeep>.identity();

  /// The draws of the view's last frame, in drawing order.
  // alloc: once per view
  final draws = KeptList<DrawPlan>();

  /// The count of the view's frames and the emitters drawn in the last.
  int frame = 0, drawn = 0;

  /// Lets go of the draws of the emitters that did not draw in this frame
  /// and gives their roles back.
  void sweep() {
    if (keeps.length != drawn) _drop();
  }

  // alloc-cold: an emitter that stopped drawing.
  void _drop() {
    keeps.removeWhere((_, k) {
      if (k.frame == frame) return false;
      _particleRoles.give(k.roles);
      return true;
    });
  }
}

/// An emitter's draw with the sprite block, texture and view size that it
/// was made for, and the frame that drew it last.
final class _ParticleKeep {
  _ParticleKeep(this.roles);
  final List<FrameRole> roles;
  // alloc: with the keep, an emitter's first draw in a view
  final vertices = RoleBytes();
  DrawPlan? draw;
  Uint8List? sprite;
  TextureRef? texture;
  int width = 0, height = 0, frame = -1;
}
