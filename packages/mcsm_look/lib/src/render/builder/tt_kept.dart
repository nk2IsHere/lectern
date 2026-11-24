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
    final passCount = _keptPassCount..clear();
    for (var pi = 0; pi < passes.length; pi++) {
      final p = passes[pi];
      if (p is! RenderPassPlan) continue;
      // A layer's shadow passes take the shown scene's names: counted.
      final k = passCount[p.name] = (passCount[p.name] ?? 0) + 1;
      final occurrences = _keptPlaces[p.name] ??= [];
      // alloc: once per pass name and occurrence
      while (occurrences.length < k) {
        occurrences.add(HashMap());
      }
      final byLabel = occurrences[k - 1];
      final seen = _keptLabelCount..clear();
      final draws = p.draws;
      // A pass of full-screen draws only (the post chain, resolves,
      // filters, upscale, overlays): each draw kept at its place as S2's
      // are (ScreenDrawKeep), so a draw that holds is last frame's object.
      // Particles and texts in a pass of meshes change every frame and are
      // left as made.
      if (_screenOnly(draws)) {
        // alloc: once per pass name
        final key = _screenKeys[p.name] ??= [];
        while (key.length < k) {
          // alloc: once per pass name and occurrence
          key.add('${p.name}#${key.length + 1}');
        }
        for (var i = 0; i < draws.length; i++) {
          draws[i] = _screenKeep.kept(key[k - 1], i, draws[i], frameBlocks);
        }
        continue;
      }
      for (var i = 0; i < draws.length; i++) {
        final d = draws[i];
        if (d.geometry is! DrawMeshGeometry) continue;
        final n = seen[d.label] = (seen[d.label] ?? 0) + 1;
        final places = byLabel[d.label] ??= [];
        while (places.length < n) {
          // alloc: once per place
          places.add(
            _KeptPlace('${p.name}#$k|${d.label}#${places.length + 1}'),
          );
        }
        draws[i] = _keep(places[n - 1], d, frameBlocks);
      }
    }
  }

  static bool _screenOnly(List<DrawPlan> draws) {
    for (var i = 0; i < draws.length; i++) {
      if (draws[i].geometry is DrawMeshGeometry) return false;
    }
    return true;
  }

  /// [d] at [place]: last frame's kept draw while [d] has its shape (its
  /// blocks bound through the place's roles), else a new kept draw. This
  /// frame's bytes of [d]'s blocks go into [frameBlocks] under the roles.
  DrawPlan _keep(
    _KeptPlace place,
    DrawPlan d,
    Map<Uint8List, Uint8List> frameBlocks,
  ) {
    final old = place.draw;
    final DrawPlan use;
    if (old != null &&
        _sameShapeRoled(old, d) &&
        _sameRoled(
          old.vertexResources,
          d.vertexResources,
          place.vertex,
          place.vertexNames,
        ) &&
        _sameRoled(
          old.pixelResources,
          d.pixelResources,
          place.pixel,
          place.pixelNames,
        )) {
      use = old;
    } else {
      // alloc: a draw whose shape changed
      use = place.draw = DrawPlan(
        label: d.label,
        vertex: d.vertex,
        pixel: d.pixel,
        geometry: d.geometry,
        state: d.state,
        viewport: d.viewport,
        vertexResources: _roled(place, 'v', d.vertexResources),
        pixelResources: _roled(place, 'p', d.pixelResources),
        stencilRef: d.stencilRef,
      );
      // alloc: a draw whose shape changed
      place.vertexNames = d.vertexResources.blocks.keys.toList();
      // alloc: a draw whose shape changed
      place.pixelNames = d.pixelResources.blocks.keys.toList();
    }
    _bind(d.vertexResources, place.vertex, place.vertexNames, frameBlocks);
    _bind(d.pixelResources, place.pixel, place.pixelNames, frameBlocks);
    return use;
  }

  /// [r]'s blocks that are bytes into [frameBlocks] under their roles;
  /// [names] are the block names of the place's kept draw, which [r] has.
  static void _bind(
    StageResources r,
    Map<String, FrameRole> roles,
    List<String> names,
    Map<Uint8List, Uint8List> frameBlocks,
  ) {
    final blocks = r.blocks;
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      final b = blocks[name]!;
      if (FrameRole.of(b) != null) continue;
      frameBlocks[roles[name]!.block] = b;
    }
  }

  /// [r] with each block that is bytes bound through its role at [place]
  /// (made once per place, stage and block name).
  // alloc-cold: a draw whose shape changed.
  StageResources _roled(_KeptPlace place, String stage, StageResources r) {
    if (r.blocks.isEmpty) return r;
    final roles = stage == 'v' ? place.vertex : place.pixel;
    return StageResources(
      blocks: {
        for (final MapEntry(key: name, value: b) in r.blocks.entries)
          name: FrameRole.of(b) != null
              ? b
              : (roles[name] ??= FrameRole(
                  'S1 ${place.key} $stage $name',
                )).block,
      },
      textures: r.textures,
      samplers: r.samplers,
      storage: r.storage,
    );
  }

  /// Whether [kept]'s blocks are [r]'s, each that is bytes as its role at
  /// [roles], and its textures and samplers the same.
  static bool _sameRoled(
    StageResources kept,
    StageResources r,
    Map<String, FrameRole> roles,
    List<String> names,
  ) {
    final a = kept.blocks, b = r.blocks;
    if (a.length != b.length || r.storage.isNotEmpty) return false;
    // The kept draw's names, which [b] must have all of (as many).
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      final v = b[name];
      if (v == null) return false;
      final want = FrameRole.of(v) != null ? v : roles[name]?.block;
      if (want == null || !identical(a[name], want)) return false;
    }
    return _sameResources(kept, r, blocks: false);
  }

  /// [a] and [b] the same draw but for their resources.
  static bool _sameShapeRoled(DrawPlan a, DrawPlan b) =>
      _sameShape(a, b, resources: false);

  static bool _sameShape(DrawPlan a, DrawPlan b, {bool resources = true}) {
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
        (!resources ||
            (_sameResources(a.vertexResources, b.vertexResources) &&
                _sameResources(a.pixelResources, b.pixelResources)));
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

  static bool _sameResources(
    StageResources a,
    StageResources b, {
    bool blocks = true,
  }) {
    if (a.blocks.length != b.blocks.length ||
        a.textures.length != b.textures.length ||
        a.samplers.length != b.samplers.length ||
        a.storage.isNotEmpty ||
        b.storage.isNotEmpty) {
      return false;
    }
    if (blocks) {
      for (final key in a.blocks.keys) {
        if (!identical(b.blocks[key], a.blocks[key])) return false;
      }
    }
    if (!identical(a.textures, b.textures)) {
      for (final key in a.textures.keys) {
        final o = b.textures[key];
        if (o == null || !_sameTexture(a.textures[key]!, o)) return false;
      }
    }
    if (!identical(a.samplers, b.samplers)) {
      for (final key in a.samplers.keys) {
        final o = b.samplers[key];
        if (o == null || !_sameSampler(a.samplers[key]!, o)) return false;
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

/// A place of a kept draw: its key (for its roles' names), the draw kept
/// there last and its blocks' roles by stage and block name.
final class _KeptPlace {
  _KeptPlace(this.key);
  final String key;
  DrawPlan? draw;
  final vertex = <String, FrameRole>{}, pixel = <String, FrameRole>{};

  /// The kept draw's block names by stage, walked by index.
  List<String> vertexNames = const [], pixelNames = const [];
}
