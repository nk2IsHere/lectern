part of 'tt_frame_builder.dart';

/// S1's mesh draws kept from frame to frame, as S2's builder keeps a still
/// batch's draw: every block of a draw from a mesh is bound through a frame
/// role named for its pass, its draw and the block (its bytes the plan's
/// frame blocks), and a draw whose shape (programs, geometry, state,
/// viewport, textures and samplers) is last frame's in the same place is
/// last frame's object. The plan codec then names it by id and the runner
/// keeps its pipeline and vertex sources (frame_runner.dart's setup cache).
/// A skinned draw's joints are a frame role too (JointInfo), so it keeps
/// while its agent moves.
extension _TtKept on TtFrameBuilder {
  void _keepDraws(
    List<PassPlan> passes,
    Map<Uint8List, Uint8List> frameBlocks,
  ) {
    final now = <String, DrawPlan>{};
    final passCount = <String, int>{};
    for (final p in passes) {
      if (p is! RenderPassPlan) continue;
      // A layer's shadow passes take the shown scene's names: counted.
      final k = passCount[p.name] = (passCount[p.name] ?? 0) + 1;
      final seen = <String, int>{};
      final draws = p.draws;
      for (var i = 0; i < draws.length; i++) {
        final d = draws[i];
        if (d.geometry is! DrawMeshGeometry) continue;
        final n = seen[d.label] = (seen[d.label] ?? 0) + 1;
        final key = '${p.name}#$k|${d.label}#$n';
        // The same draw as last frame's here (an agent the builder kept
        // whole): last frame's kept draw, its blocks' bytes as they were.
        if (_keptFor[d] case (
          final at,
          final use,
          final bytes,
        ) when at == key && identical(_kept[key], use)) {
          for (final (role, b) in bytes) {
            frameBlocks[role] = b;
          }
          draws[i] = use;
          now[key] = use;
          continue;
        }
        final bytes = <(Uint8List, Uint8List)>[];
        final fresh = DrawPlan(
          label: d.label,
          vertex: d.vertex,
          pixel: d.pixel,
          geometry: d.geometry,
          state: d.state,
          viewport: d.viewport,
          vertexResources: _roled(key, 'v', d.vertexResources, bytes),
          pixelResources: _roled(key, 'p', d.pixelResources, bytes),
          stencilRef: d.stencilRef,
        );
        for (final (role, b) in bytes) {
          frameBlocks[role] = b;
        }
        final old = _kept[key];
        final use = old != null && _sameShape(old, fresh) ? old : fresh;
        _keptFor[d] = (key, use, bytes);
        draws[i] = use;
        now[key] = use;
      }
    }
    _kept
      ..clear()
      ..addAll(now);
  }

  /// [r] with each block bound through its role (one per [key], stage and
  /// block name, made once; a block that is a role already stays), this
  /// frame's bytes added to [bytes].
  StageResources _roled(
    String key,
    String stage,
    StageResources r,
    List<(Uint8List, Uint8List)> bytes,
  ) {
    if (r.blocks.isEmpty) return r;
    final roles = _keptRoles[key] ??= {};
    return StageResources(
      blocks: {
        for (final MapEntry(key: name, value: b) in r.blocks.entries)
          name: FrameRole.of(b) != null
              ? b
              : () {
                  final role = roles['$stage $name'] ??= FrameRole(
                    'S1 $key $stage $name',
                  );
                  bytes.add((role.block, b));
                  return role.block;
                }(),
      },
      textures: r.textures,
      samplers: r.samplers,
      storage: r.storage,
    );
  }

  static bool _sameShape(DrawPlan a, DrawPlan b) {
    if (a.vertex != b.vertex ||
        a.pixel != b.pixel ||
        a.stencilRef != b.stencilRef ||
        !_sameList(a.viewport, b.viewport)) {
      return false;
    }
    final ga = a.geometry, gb = b.geometry;
    if (ga is! DrawMeshGeometry ||
        gb is! DrawMeshGeometry ||
        ga.mesh != gb.mesh ||
        ga.ibuffer != gb.ibuffer ||
        ga.firstIndex != gb.firstIndex ||
        ga.indexCount != gb.indexCount ||
        ga.instances != gb.instances ||
        ga.indirect != null ||
        gb.indirect != null ||
        ga.streams.isNotEmpty ||
        gb.streams.isNotEmpty) {
      return false;
    }
    return _sameState(a.state, b.state) &&
        _sameResources(a.vertexResources, b.vertexResources) &&
        _sameResources(a.pixelResources, b.pixelResources);
  }

  static bool _sameState(DrawState a, DrawState b) {
    if (identical(a, b)) return true;
    if (a.cull != b.cull ||
        a.frontCounterClockwise != b.frontCounterClockwise ||
        a.depthTest != b.depthTest ||
        a.depthWrite != b.depthWrite ||
        a.depthFunc != b.depthFunc ||
        a.depthBias != b.depthBias ||
        a.slopeScaledDepthBias != b.slopeScaledDepthBias ||
        a.depthBiasClamp != b.depthBiasClamp ||
        a.topology != b.topology ||
        !identical(a.stencil, b.stencil) ||
        a.blends.length != b.blends.length) {
      return false;
    }
    for (var i = 0; i < a.blends.length; i++) {
      final x = a.blends[i], y = b.blends[i];
      if (identical(x, y)) continue;
      if (x.enabled != y.enabled ||
          x.writeMask != y.writeMask ||
          !_sameStrings(x.color, y.color) ||
          !_sameStrings(x.alpha, y.alpha)) {
        return false;
      }
    }
    return true;
  }

  static bool _sameResources(StageResources a, StageResources b) {
    if (a.blocks.length != b.blocks.length ||
        a.textures.length != b.textures.length ||
        a.samplers.length != b.samplers.length ||
        a.storage.isNotEmpty ||
        b.storage.isNotEmpty) {
      return false;
    }
    for (final MapEntry(:key, :value) in a.blocks.entries) {
      if (!identical(b.blocks[key], value)) return false;
    }
    if (!identical(a.textures, b.textures)) {
      for (final MapEntry(:key, :value) in a.textures.entries) {
        final o = b.textures[key];
        if (o == null || !_sameTexture(value, o)) return false;
      }
    }
    if (!identical(a.samplers, b.samplers)) {
      for (final MapEntry(:key, :value) in a.samplers.entries) {
        final o = b.samplers[key];
        if (o == null || !_sameSampler(value, o)) return false;
      }
    }
    return true;
  }

  static bool _sameTexture(TextureRef a, TextureRef b) => switch ((a, b)) {
    _ when identical(a, b) => true,
    (final FileTexture x, final FileTexture y) =>
      x.stem == y.stem && x.srgb == y.srgb,
    (final TargetTexture x, final TargetTexture y) =>
      x.target == y.target &&
          x.mip == y.mip &&
          x.mips == y.mips &&
          x.layer == y.layer &&
          x.layers == y.layers &&
          x.srgb == y.srgb,
    // One texel (the placeholders): its bytes; an image is made anew.
    (final ConstantTexture x, final ConstantTexture y) =>
      x.width == null &&
          y.width == null &&
          x.format == y.format &&
          x.type == y.type &&
          _sameBytes(x.texel, y.texel),
    _ => false,
  };

  static bool _sameSampler(SamplerState a, SamplerState b) =>
      identical(a, b) ||
      (a.minLinear == b.minLinear &&
          a.magLinear == b.magLinear &&
          a.mipLinear == b.mipLinear &&
          a.anisotropy == b.anisotropy &&
          a.compare == b.compare &&
          a.minLod == b.minLod &&
          a.maxLod == b.maxLod &&
          a.lodBias == b.lodBias &&
          a.border == b.border &&
          _sameStrings(a.address, b.address));

  static bool _sameList(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
