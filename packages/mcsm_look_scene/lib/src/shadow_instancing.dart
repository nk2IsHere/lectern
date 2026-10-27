// ignore_for_file: invalid_use_of_internal_member
part of 'shadows.dart';

// perf3: instanced draws in the shadow maps (spec
// docs/superpowers/specs/2026-10-27-perf3-gbuffer-instancing-design.md §2).
//
// Each caster's map holds only its own sets (0x681a00). Characters of one
// rig share their meshes, so the same mesh is drawn into many tiles, one
// draw per tile and set. Where the backend has viewport arrays (Metal; Vulkan
// with multiViewport) those draws merge: one instanced draw of a mesh for
// the casters of up to 16 tiles, each instance naming its skin's first
// matrix in the frame's joint pool (flutter_scene P36) and its tile's
// viewport, the tile's light matrix taken from a uniform array by that
// index. The vertex stage is flutter_scene's skinned body (P37); the caster
// fragment and its inputs are the same. A set without TtMesh's alpha test
// writes the same value whatever its diffuse map and TtDepthParams hold, so
// its draws merge regardless of them; an alpha-tested one merges only with
// sets of the same map, sampler and TtDepthParams.

/// One instanced draw's worth of a mesh in the maps: the items, their tiles
/// and skins' bases, in caster order.
class _MapGroup {
  _MapGroup(this.geometry, this.cull, this.flipped, this.first, this.params);
  final Geometry geometry;
  final gpu.CullMode cull;
  final bool flipped;

  /// The first item (its material binds the caster's inputs).
  final RenderItem first;

  /// The alpha-tested set's TtDepthParams bytes (null: no alpha test).
  final Uint8List? params;
  final tiles = <int>[];
  final bases = <int>[];
  final items = <RenderItem>[];
}

extension _ShadowInstancing on TtShadows {
  /// The per-instance record: x = the skin's first matrix, y = the viewport.
  static const _instanceLayoutBuffer = VertexBufferDescriptor(
    strideInBytes: 16,
    stepMode: gpu.VertexStepMode.instance,
    attributes: [
      VertexAttributeDescriptor(
        name: 'instance_skin',
        format: gpu.VertexFormat.float32x4,
      ),
    ],
  );

  static final _tiledLayout = VertexLayoutDescriptor(
    buffers: [kSkinnedVertexBuffer, _instanceLayoutBuffer],
  );

  /// Whether this frame's maps take the instanced path.
  bool get _mapsInstanced =>
      TtShadows.instancingDefault &&
      TtShadows.instanceMaps &&
      _tiledVertex != null &&
      _casterShader != null &&
      JointPool.enabled &&
      gpu.mcsmViewportArrays &&
      !PipelineWarm.active;

  /// The meshes at least [TtShadows.minMapGroup] of [visible]'s casters
  /// draw (by identity).
  Set<Geometry> _sharedGeometries(
    List<(AgentBody, List<RenderItem>)> visible,
  ) {
    final counts = Map<Geometry, int>.identity();
    final seen = Set<Geometry>.identity();
    final shared = Set<Geometry>.identity();
    for (final (_, items) in visible) {
      seen.clear();
      for (final it in items) {
        final g = it.geometry;
        if (!seen.add(g)) continue;
        final n = (counts[g] ?? 0) + 1;
        counts[g] = n;
        if (n >= TtShadows.minMapGroup) shared.add(g);
      }
    }
    return shared;
  }

  /// Whether [it] can join an instanced map draw: a skinned TtMesh caster
  /// whose skin has a place in the frame's joint pool with nothing else per item (no morph,
  /// no draw selector, no instances of its own, no custom attributes).
  bool _instanceable(RenderItem it, gpu.Texture pool) {
    final g = it.geometry;
    return g is SkinnedGeometry &&
        it.skin != null &&
        it.morphWeights == null &&
        it.instanceTransforms == null &&
        !hasMeshDrawSelector(it) &&
        g.vertexStreamCount == 1 &&
        _opaque.containsKey(it.material) &&
        !it.material.depthAlphaMasked &&
        (it.material.vertexAttributesFor(null)?.attributes.isEmpty ?? true);
  }

  /// What ShadowEncoder.submit accepts for a caster pass seen through
  /// [frustum] (the flags, opaque, not display-referred, inside the light's
  /// frustum).
  bool _casterAccepted(RenderItem it, Frustum frustum, Aabb3 scratch) {
    if (!shadowCasterAccepted(it, ShadowCasterFilter.all, 0xFF)) return false;
    if (!it.material.isOpaque() || it.material.displayReferred) return false;
    if (it.frustumCulled) {
      final b = it.cullBounds;
      if (b != null) {
        scratch
          ..copyFrom(b)
          ..transform(it.worldTransform);
        if (!frustum.intersectsWithAabb3(scratch)) return false;
      }
    }
    return true;
  }

  /// Adds [it] (accepted, instanceable) for tile [tile] to its group; false
  /// when its skin has no place in the joint pool (it draws on its own).
  bool _addToGroup(
    Map<Geometry, List<_MapGroup>> byGeometry,
    List<_MapGroup> order,
    RenderItem it,
    int tile,
  ) {
    // This render's place in the joint pool (its matrices computed and
    // copied there before the pass is submitted).
    final base = it.skin!.claimPoolBase();
    if (base < 0) return false;
    final m = it.material as PreprocessedMaterial;
    final materialCull = m.renderCullMode;
    // As ShadowEncoder culls a depth-surface caster: its material's culling,
    // none for a double-sided caster.
    final cull = it.shadowDoubleSided || materialCull == gpu.CullMode.none
        ? gpu.CullMode.none
        : materialCull;
    final flipped = it.windingFlipped;
    final params = _gatherDepthParams(m);
    // TtDepthParams.mode.z (bytes 8..11): TtMesh's alpha test.
    final alphaTest =
        ByteData.sublistView(params).getFloat32(8, Endian.host) > 0.5;
    final (diffuse, sampler) = alphaTest
        ? m.parameters.resolvedSampler('diffuse_map')
        : (null, null);
    final list = byGeometry[it.geometry] ??= [];
    _MapGroup? group;
    for (final g in list) {
      if (g.cull != cull || g.flipped != flipped) continue;
      final p = g.params;
      if (!alphaTest) {
        if (p != null) continue;
      } else {
        if (p == null || !_sameBytes(p, params)) continue;
        final (d, s) = (g.first.material as PreprocessedMaterial).parameters
            .resolvedSampler('diffuse_map');
        if (!identical(d, diffuse) || !identical(s, sampler)) continue;
      }
      group = g;
      break;
    }
    if (group == null) {
      group = _MapGroup(
        it.geometry,
        cull,
        flipped,
        it,
        alphaTest ? Uint8List.fromList(params) : null,
      );
      list.add(group);
      order.add(group);
    }
    group.tiles.add(tile);
    group.bases.add(base);
    group.items.add(it);
    return true;
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Draws [order]'s groups into [pass]: per group, chunks of up to 16
  /// distinct tiles, each one instanced draw. [tileMatrices] holds each
  /// tile's light matrix (16 floats a tile, by tile index).
  void _drawGroups(
    gpu.RenderPass pass,
    List<_MapGroup> order,
    Float32List tileMatrices,
    gpu.Texture pool,
    int poolEdge,
  ) {
    final vs = _tiledVertex!;
    final fs = _casterShader!;
    final pipeline = resolvePipeline(vs, fs, vertexLayout: _tiledLayout);
    // The caster pass's state, as ShadowEncoder sets it.
    pass
      ..setDepthWriteEnable(true)
      ..setColorBlendEnable(false)
      ..setDepthCompareOperation(gpu.CompareFunction.lessEqual)
      ..clearBindings()
      ..bindPipeline(pipeline);
    clearCurrentDrawDepthOffset();
    final viewports = <gpu.Viewport>[];
    final scissors = <gpu.Scissor>[];
    final local = <int, int>{};
    final instances = Float32List(4 * 64 * 16);
    final tileInfo = Float32List(16 * 16);
    final tileBytes = ByteData.sublistView(tileInfo);
    for (final group in order) {
      final n = group.tiles.length;
      var start = 0;
      while (start < n) {
        // The next chunk: instances until a 17th distinct tile.
        local.clear();
        viewports.clear();
        scissors.clear();
        var end = start;
        var count = 0;
        while (end < n) {
          final t = group.tiles[end];
          var v = local[t];
          if (v == null) {
            if (local.length == 16) break;
            v = local[t] = local.length;
            final tx = t % _cols, ty = t ~/ _cols;
            final r = gpu.Scissor(
              x: tx * TtShadows.tile + 1,
              y: ty * TtShadows.tile + 1,
              width: TtShadows.tile - 2,
              height: TtShadows.tile - 2,
            );
            viewports.add(
              gpu.Viewport(
                x: r.x,
                y: r.y,
                width: r.width,
                height: r.height,
              ),
            );
            scissors.add(r);
            tileInfo.setRange(v * 16, v * 16 + 16, tileMatrices, t * 16);
          }
          if (count * 4 + 4 > instances.length) break;
          instances
            ..[count * 4] = group.bases[end].toDouble()
            ..[count * 4 + 1] = v.toDouble()
            ..[count * 4 + 2] = 0
            ..[count * 4 + 3] = 0;
          count++;
          end++;
        }
        gpu.mcsmSetViewports(pass, viewports, scissors: scissors);
        final first = group.first;
        final m = first.material as PreprocessedMaterial;
        final g = group.geometry
          ..setJointsTexture(pool, poolEdge)
          ..useVertexAttributes(VertexAttributeSchema.none);
        g.bind(
          pass,
          uniformTransients,
          Matrix4.identity(),
          Matrix4.identity(),
          Vector3.zero(),
          shaderOverride: vs,
        );
        pass
          ..bindUniform(
            vs.cachedUniformSlot('TileInfo'),
            uniformTransients.emplace(tileBytes),
          )
          ..bindVertexBuffer(
            instanceTransients.emplace(
              ByteData.sublistView(instances, 0, count * 4),
            ),
            slot: g.vertexStreamCount,
          )
          ..setCullMode(group.cull)
          ..setWindingOrder(
            group.flipped
                ? gpu.WindingOrder.counterClockwise
                : gpu.WindingOrder.clockwise,
          )
          ..setPrimitiveType(g.primitiveType);
        _bindDepthCommon(m, pass, fs, uniformTransients);
        drawOrRejectPipeline(pass, g, pipeline, instanceCount: count);
        mapsInstancedDraws++;
        mapsInstances += count;
        start = end;
      }
    }
    // Back to one viewport for the draws per tile.
    gpu.mcsmSetViewports(pass, const []);
  }
}

// perf3: instanced skinned draws in the G-buffer pass (the occlusion pass,
// merged with the depth prepass or apart; spec §3). Characters of one rig
// share their meshes; their occlusion draws differ only by skeleton when the
// sets' TtDepthParams (receiving, intensity, projector mask, alpha test),
// culling and winding agree, plus the diffuse map for an alpha-tested set.
// Such draws merge into one instanced draw (each instance its skin's first
// matrix in the joint pool) through flutter_scene's skinned body; a set the
// Glow pass also draws stays single (the Glow pass finds its depth from the
// vertex stage it uses).

/// One instanced draw's worth of a mesh in the G-buffer pass.
class _GBufferGroup {
  _GBufferGroup(
    this.geometry,
    this.cull,
    this.flipped,
    this.first,
    this.params,
    this.receives,
  );
  final Geometry geometry;
  final gpu.CullMode cull;
  final bool flipped;
  final RenderItem first;
  final Uint8List params;
  final bool receives;
  final items = <RenderItem>[];
}

extension _GBufferInstancing on TtShadows {
  static final _instancedLayout = VertexLayoutDescriptor(
    buffers: [
      kSkinnedVertexBuffer,
      _ShadowInstancing._instanceLayoutBuffer,
    ],
  );

  bool get _gbufferInstanced =>
      TtShadows.instancingDefault &&
      TtShadows.instanceGBuffer &&
      _instancedVertex != null &&
      JointPool.enabled &&
      !PipelineWarm.active;

  /// Splits [items] (in the pass's order) into instanced groups of two or
  /// more, returned, and the rest, left in [items] for the encoder.
  List<_GBufferGroup> _gbufferGroups(
    List<RenderItem> items,
    Frustum frustum,
    Map<PreprocessedMaterial, Object> surfaces,
  ) {
    final pool = JointPool.instance.texture;
    final scratch = Aabb3();
    // Only meshes drawn at least [minGBufferGroup] times can share a draw.
    final counts = Map<Geometry, int>.identity();
    for (final it in items) {
      if (it.geometry is SkinnedGeometry) {
        counts[it.geometry] = (counts[it.geometry] ?? 0) + 1;
      }
    }
    final byGeometry = <Geometry, List<_GBufferGroup>>{};
    final order = <_GBufferGroup>[];
    final rest = <RenderItem>[];
    for (final it in items) {
      final m = it.material;
      if ((counts[it.geometry] ?? 0) < TtShadows.minGBufferGroup ||
          m is! PreprocessedMaterial ||
          !surfaces.containsKey(m) ||
          !_instanceableSkin(it, pool) ||
          (keepSingle?.call(it) ?? false) ||
          !_casterAccepted(it, frustum, scratch) ||
          it.skin!.claimPoolBase() < 0) {
        rest.add(it);
        continue;
      }
      final materialCull = m.renderCullMode;
      final cull = it.shadowDoubleSided || materialCull == gpu.CullMode.none
          ? gpu.CullMode.none
          : materialCull;
      final flipped = it.windingFlipped;
      final params = _gatherDepthParams(m);
      final alphaTest =
          ByteData.sublistView(params).getFloat32(8, Endian.host) > 0.5;
      final receives = _receiving.contains(m);
      final (diffuse, sampler) = m.parameters.resolvedSampler('diffuse_map');
      final list = byGeometry[it.geometry] ??= [];
      _GBufferGroup? group;
      for (final g in list) {
        if (g.cull != cull ||
            g.flipped != flipped ||
            g.receives != receives ||
            !_ShadowInstancing._sameBytes(g.params, params)) {
          continue;
        }
        if (alphaTest) {
          final (d, s) = (g.first.material as PreprocessedMaterial).parameters
              .resolvedSampler('diffuse_map');
          if (!identical(d, diffuse) || !identical(s, sampler)) continue;
        }
        group = g;
        break;
      }
      if (group == null) {
        group = _GBufferGroup(
          it.geometry,
          cull,
          flipped,
          it,
          Uint8List.fromList(params),
          receives,
        );
        list.add(group);
        order.add(group);
      }
      group.items.add(it);
    }
    final kept = <_GBufferGroup>[];
    for (final g in order) {
      if (g.items.length < TtShadows.minGBufferGroup) {
        rest.addAll(g.items);
      } else {
        kept.add(g);
      }
    }
    // The encoder sorts what it is given; the order of [rest] doesn't matter.
    items
      ..clear()
      ..addAll(rest);
    return kept;
  }

  /// A skinned item drawn from the frame's joint pool with nothing else per
  /// item (no morph, draw selector, instances or custom attributes).
  bool _instanceableSkin(RenderItem it, gpu.Texture pool) {
    final g = it.geometry;
    return g is SkinnedGeometry &&
        it.skin != null &&
        it.morphWeights == null &&
        it.instanceTransforms == null &&
        !hasMeshDrawSelector(it) &&
        g.vertexStreamCount == 1 &&
        !it.material.depthAlphaMasked &&
        (it.material.vertexAttributesFor(null)?.attributes.isEmpty ?? true);
  }

  /// Draws [groups] into [pass] with [fragment] (the occlusion surface the
  /// pass draws TtMesh with), seen by [viewProjection] from [eye].
  void _drawGBufferGroups(
    gpu.RenderPass pass,
    List<_GBufferGroup> groups,
    gpu.Shader fragment,
    Matrix4 viewProjection,
    Vector3 eye,
  ) {
    final vs = _instancedVertex!;
    final pipeline = resolvePipeline(
      vs,
      fragment,
      vertexLayout: _instancedLayout,
    );
    pass
      ..clearBindings()
      ..bindPipeline(pipeline);
    clearCurrentDrawDepthOffset();
    final pool = JointPool.instance.texture;
    final edge = JointPool.instance.edge;
    // Bind every input per draw (no bind cache across this code and the
    // encoder's).
    final encoder = _encoder;
    _encoder = null;
    try {
      for (final group in groups) {
        final n = group.items.length;
        final instances = Float32List(4 * n);
        for (var i = 0; i < n; i++) {
          instances[4 * i] = group.items[i].skin!.poolBase.toDouble();
        }
        final g = group.geometry
          ..setJointsTexture(pool, edge)
          ..useVertexAttributes(VertexAttributeSchema.none);
        g.bind(
          pass,
          uniformTransients,
          Matrix4.identity(),
          viewProjection,
          eye,
          shaderOverride: vs,
        );
        pass
          ..bindVertexBuffer(
            instanceTransients.emplace(ByteData.sublistView(instances)),
            slot: g.vertexStreamCount,
          )
          ..setCullMode(group.cull)
          ..setWindingOrder(
            group.flipped
                ? gpu.WindingOrder.counterClockwise
                : gpu.WindingOrder.clockwise,
          )
          ..setPrimitiveType(g.primitiveType);
        _bindOcclusionSurface(group.first, pass, fragment, uniformTransients);
        drawOrRejectPipeline(pass, g, pipeline, instanceCount: n);
        gbufferInstancedDraws++;
        gbufferInstances += n;
      }
    } finally {
      _encoder = encoder;
    }
  }
}
