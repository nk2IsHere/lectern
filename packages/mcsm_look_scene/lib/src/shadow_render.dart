part of 'shadows.dart';

extension _ShadowRender on TtShadows {
  void _render(Scene scene, Matrix4? viewProjection, bool cullToView) {
    // Items come and go as agents attach props, swap meshes or are created
    // at run time (each mount and unmount bumps the render layer's revision),
    // so the casters' items and skins follow it ([AgentBounds.beginFrame]).
    count = 0;
    _visibleMemo.clear();
    drawn.clear();
    final goboOn = _goboOn;
    if (!_lights.any((s) => s.light.on) && !goboOn) {
      _push();
      return;
    }
    // Each skin a pass here draws uploads this frame's pose when the pass
    // first binds it (flutter_scene P4, RenderItem.flushJoints), before the
    // pass is submitted: the occlusion pass draws skinned non-casters too
    // (grass, characters outside the cast group). Call [render] only for
    // frames that draw ([sceneHoldsFrame]).
    // The atlas pass opens with the first map drawn: a frame with none
    // leaves the atlas as it was (perf: a 3072²-or-more clear and store), unread
    // with a caster count of 0.
    gpu.CommandBuffer? cb;
    gpu.RenderPass? atlasPass;
    gpu.RenderPass passOf() {
      if (_atlas == null) _allocate();
      return atlasPass ??= (cb = gpu.gpuContext.createCommandBuffer())
          .createRenderPass(
            gpu.RenderTarget.singleColor(
              gpu.ColorAttachment(
                texture: _atlas!,
                clearValue: Vector4(1, 1, 1, 1),
              ),
              depthStencilAttachment: gpu.DepthStencilAttachment(
                texture: _depth!,
                depthClearValue: 1.0,
              ),
            ),
          );
    }

    final camera = viewProjection == null
        ? null
        : ScreenCamera.fromViewProjection(viewProjection);
    // The exe takes casters from the frame's render list (0x680450): Cast
    // Shadow set and visible (flag 0x10000 at 0x68049b; INFERRED: the
    // agent's visibility, the camera-culled list). `Runtime: Visible` hides
    // an agent's drawables, not its node, so a caster is its visible items;
    // hidden agents (Petra, Reuben off stage) took atlas slots and
    // self-shadowed the others, flickering with their idles' boxes.
    // A texture-hidden set (MeshPrimitive.visible false: an unused
    // mouth/eye variant, a toggled prop) isn't drawn by the mesh pass
    // (0x6a1ed4) and casts nothing here either.
    final visible = <(AgentBody, List<RenderItem>)>[];
    // Each type-3 map's light (its index in [_lights]), in [visible]'s order.
    final visibleLight = <int>[];
    // The type-9 cascades: light index, cascade index, fit and every
    // caster's items.
    final cascades =
        <(int, int, ShadowFit, List<RenderItem>, double, double)>[];
    _tileJobs.clear();
    _cascadeCasters.clear();
    _opaqueBoxFrame = null;
    List<RenderItem> castingItems(AgentBody c) => [
      for (final it in c.items)
        if (!it.primitiveVisible ||
            nonCasting.contains(it.geometry) ||
            (it.sourceNode is Node && !_visible(it.sourceNode! as Node)))
          ...const <RenderItem>[]
        else
          it,
    ];
    for (final (k, s) in _lights.indexed) {
      // An off shadow light builds no pass (0x682f50); the projectors still
      // do.
      if (!s.light.on) continue;
      // The light's travel direction (its rotation·(0,0,1), S2 §1a step 2).
      final travel = s.light.direction;
      if (s.cascaded) {
        if (camera != null) _cascades(k, s, camera, castingItems, cascades);
        continue;
      }
      for (final c in s.casters) {
        if (!_visible(c.node)) continue;
        if (castNow?.call(c.agent, s.light) == false) continue;
        final items = castingItems(c);
        if (items.isEmpty) continue;
        if (cullToView &&
            viewProjection != null &&
            _outOfView(c, viewProjection, travel, scene)) {
          continue;
        }
        visible.add((c, items));
        visibleLight.add(k);
      }
    }
    _lap('select');
    if (!PipelineWarm.active) _layout(visible.length + cascades.length);
    // perf3: where the backend has viewport arrays, the casters' skinned
    // TtMesh sets are drawn as instanced draws across the tiles
    // (shadow_instancing.dart); the rest, and every set elsewhere, per TtShadows.tile.
    // Meshes drawn by at least [TtShadows.minMapGroup] casters (only those can share an
    // instanced draw); with none the maps draw per TtShadows.tile as before.
    final shared = _mapsInstanced ? _sharedGeometries(visible) : null;
    final instanced = shared != null && shared.isNotEmpty;
    final pool = instanced ? JointPool.instance.texture : null;
    final groups = <Geometry, List<_MapGroup>>{};
    final groupOrder = <_MapGroup>[];
    final tileMatrices = instanced ? _tileMatrices : null;
    // Per TtShadows.tile drawn: its place, light matrix, eye and the sets it draws on
    // its own.
    final perTile = <(int, int, Matrix4, Vector3, List<RenderItem>)>[];
    final scratch = Aabb3();
    void drawTile(
      int tx,
      int ty,
      Matrix4 toNdc,
      Vector3 eye,
      List<RenderItem> items,
    ) {
      final pass = passOf();
      // The map is drawn by a viewport of texels [1, 1023)² (sp3e3 Q4): the
      // 1-texel gutter keeps the clear depth, so a saturated tap past the box
      // reads lit even where a neighbouring caster crosses the box edge.
      pass
        ..setViewport(
          gpu.Viewport(
            x: tx * TtShadows.tile + 1,
            y: ty * TtShadows.tile + 1,
            width: TtShadows.tile - 2,
            height: TtShadows.tile - 2,
          ),
        )
        ..setScissor(
          gpu.Scissor(
            x: tx * TtShadows.tile + 1,
            y: ty * TtShadows.tile + 1,
            width: TtShadows.tile - 2,
            height: TtShadows.tile - 2,
          ),
        );
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        toNdc,
        eye,
        ShadowCasterFaces.front,
        surfaceBinder: _bindCasterSurface,
        engineVertexFor: (item, f) => identical(f, _casterShader),
      );
      _encoder = enc;
      // The map holds only this caster's own sets. 0x681a00 appends the
      // map's pass to the caster's own render-list entry alone (entry+0x10,
      // 0x681c54), and each render object submits its sets only to the
      // passes on its own entry's list (0x481810 calls vtable slot 2 with
      // &entry+0x10; 0x6aa970 → 0x6a4540 → 0x6a1ba0). Other casters inside
      // the box are not in it: drawn there, a large static caster's coarse
      // map (templeHubNight's treeHutA, ~2 cm per texel) put self-shadow
      // bands on the characters standing inside its box.
      for (final it in items) {
        enc.submit(it);
      }
      enc.flush();
      _encoder = null;
    }

    // A warm-up frame (flutter_scene P6) skips the per-caster maps: it draws
    // one item per pipeline below.
    for (final (v, (c, items))
        in PipelineWarm.active ? const <Never>[] : visible.indexed) {
      final shadowLight = _lights[visibleLight[v]].light;
      if (count == TtShadows.maxCasters) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than ${TtShadows.maxCasters} shadow casters; the '
            'rest are not drawn',
          );
        }
        break;
      }
      final corners = _corners(c);
      if (corners == null) continue;
      final fit = debugFits[c.agent] = fitCaster(
        corners,
        shadowLight.direction,
        shadowLight.shadowBias,
      );
      final toNdc = lightNdc(fit);
      const s = TtShadows.gutterScale;
      // Sampled without the intended 1-texel offset (an integer division in
      // 0x680250): u, v ∈ [0, s], a 1-texel shift toward −u/−v.
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % _cols, ty = count ~/ _cols;
      final c3 = (corners[0] + corners[7]) * 0.5;
      final eye = Vector3(c3.x, c3.y, -c3.z);
      if (instanced) {
        final frustum = Frustum.matrix(toNdc);
        final rest = <RenderItem>[];
        for (final it in items) {
          if (!shared!.contains(it.geometry)) {
            rest.add(it);
            continue;
          }
          if (!_casterAccepted(it, frustum, scratch)) continue;
          if (!_instanceable(it, pool!) ||
              !_addToGroup(groups, groupOrder, it, count)) {
            rest.add(it);
          }
        }
        tileMatrices!.setRange(count * 16, count * 16 + 16, toNdc.storage);
        perTile.add((tx, ty, toNdc, eye, rest));
      } else {
        drawTile(tx, ty, toNdc, eye, items);
      }
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [
        tx.toDouble(),
        ty.toDouble(),
        _cols.toDouble(),
        _tileTag(visibleLight[v], -1),
      ]);
      if (camera != null) {
        _tileJobs.add((count, visibleLight[v], c, camera.near, camera.far));
      }
      drawn.add(c.agent);
      count++;
    }
    // The type-9 cascades: every caster's sets in one map each (0x6818c7
    // appends the cascade's pass to every caster's render-list entry).
    for (final (k, j, fit, items, a, b)
        in PipelineWarm.active ? const <Never>[] : cascades) {
      if (count == TtShadows.maxCasters) {
        if (!_warnedOverflow) {
          _warnedOverflow = true;
          warn?.call(
            'look: more than ${TtShadows.maxCasters} shadow maps; the rest are not drawn',
          );
        }
        break;
      }
      final l = _lights[k].light;
      debugFits['${l.name}#$j'] = fit;
      final toNdc = lightNdc(fit);
      const s = TtShadows.gutterScale;
      final sample = Matrix4.identity()
        ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
        ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
        ..setRow(2, Vector4(0, 0, 1, -fit.biasDepth));
      final tx = count % _cols, ty = count ~/ _cols;
      final eye = Vector3.zero();
      if (instanced) {
        perTile.add((tx, ty, toNdc, eye, [...items]));
      } else {
        drawTile(tx, ty, toNdc, eye, items);
      }
      final m = sample * toNdc;
      for (var r = 0; r < 3; r++) {
        final row = m.getRow(r);
        _rows.setAll((count * 4 + r) * 4, [row.x, row.y, row.z, row.w]);
      }
      _rows.setAll((count * 4 + 3) * 4, [
        tx.toDouble(),
        ty.toDouble(),
        _cols.toDouble(),
        _tileTag(k, j),
      ]);
      _tileJobs.add((count, k, null, a, b));
      drawn.add('${l.name}[cascade $j]');
      count++;
    }
    // A mesh drawn into fewer tiles than [TtShadows.minMapGroup] costs more through
    // the instanced path than drawn per TtShadows.tile.
    final kept = <_MapGroup>[];
    for (final g in groupOrder) {
      if (g.items.length >= TtShadows.minMapGroup) {
        kept.add(g);
        continue;
      }
      for (var i = 0; i < g.items.length; i++) {
        perTile[g.tiles[i]].$5.add(g.items[i]);
      }
    }
    if (kept.isNotEmpty) {
      _drawGroups(
        passOf(),
        kept,
        tileMatrices!,
        pool!,
        JointPool.instance.edge,
      );
    }
    for (final (tx, ty, toNdc, eye, rest) in perTile) {
      if (rest.isNotEmpty) drawTile(tx, ty, toNdc, eye, rest);
    }
    // A warm-up frame (flutter_scene P6) draws one opaque item per vertex
    // stage and culling into the maps instead, cast-shadow or not (an agent
    // may start casting later), so each caster pipeline builds now.
    if (PipelineWarm.active) {
      final enc = ShadowEncoder(
        passOf(),
        uniformTransients,
        Matrix4.identity(),
        Vector3.zero(),
        ShadowCasterFaces.front,
        surfaceBinder: _bindCasterSurface,
        engineVertexFor: (item, f) => identical(f, _casterShader),
      );
      _encoder = enc;
      final seen = <(Object, bool)>{};
      for (final it in scene.renderScene.items) {
        if (_opaque.containsKey(it.material) &&
            seen.add((it.geometry.vertexShader, it.material.doubleSided))) {
          enc.submit(it);
        }
      }
      enc.flush();
      _encoder = null;
      // And the instanced caster pipeline (perf3), once, with one item.
      if (TtShadows.instancingDefault &&
          _tiledVertex != null &&
          JointPool.enabled &&
          gpu.mcsmViewportArrays) {
        final pool = JointPool.instance.texture;
        for (final it in scene.renderScene.items) {
          final order = <_MapGroup>[];
          if (!_instanceable(it, pool) || !_addToGroup({}, order, it, 0)) {
            continue;
          }
          _tileMatrices.setRange(0, 16, Matrix4.identity().storage);
          _drawGroups(
            passOf(),
            order,
            _tileMatrices,
            pool,
            JointPool.instance.edge,
          );
          break;
        }
      }
    }
    // A tracked submit: the transient arenas upload their staged blocks first.
    if (cb case final c?) rendererSubmissions.submit(c);
    _lap('maps');
    // The shadow lights' rows: toward the light and its intensity (the apply
    // pass's sShadowDirection and sShadowLightIntensity, 0x6834e0), and a
    // type-9 light's Max Distance: its apply passes reach only pixels nearer
    // than that (0x6830b0 marks the receivers' stencil with a quad at that
    // depth, ZFUNC GREATEREQUAL).
    for (final (k, sl) in _lights.indexed) {
      final r = (TtShadows.lightRow + k) * 4;
      final l = sl.light;
      final toward = -l.direction;
      _rows
        ..setAll(r * 4, [toward.x, toward.y, toward.z, l.intensity])
        ..setAll((r + 1) * 4, [sl.cascaded ? 1 : 0, l.shadowMaxDistance, 0, 0]);
    }
    if (camera != null) {
      const r = TtShadows.cameraRow * 4;
      final d = camera.depthRow;
      final up = viewProjection!.getRow(1);
      final u = Vector3(up.x, up.y, up.z)..normalize();
      final tiles = TtShadows.tilesEnabled && _tileJobs.isNotEmpty;
      _rows
        ..setAll(r * 4, [
          camera.right.x,
          camera.right.y,
          camera.right.z,
          -camera.right.dot(camera.eye),
        ])
        ..setAll((r + 1) * 4, [d.x, d.y, d.z, d.w])
        // z, w: the view's tan(fov/2)·aspect and tan(fov/2), 0 when the
        // maps aren't limited to their tiles.
        ..setAll((r + 2) * 4, [
          1 / camera.far,
          count.toDouble(),
          tiles ? 1 / camera.p00 : 0,
          tiles ? 1 / camera.p11 : 0,
        ])
        ..setAll((r + 3) * 4, [u.x, u.y, u.z, -u.dot(camera.eye)]);
      if (tiles) _writeTiles(camera, u, count);
    }
    // The projectors' rows (0x682100 → 0x6800e0, 0x6834e0 → 0x67c620).
    for (var i = 0; i < _gobos.length; i++) {
      final g = _gobos[i];
      final r = (TtShadows.goboRow + 2 * i) * 4;
      final on = goboDrawn(g.light);
      if (on) {
        final rows = goboClipRows(g.light);
        for (var k = 0; k < 3; k++) {
          final v = rows[k];
          _rows.setAll((r + k) * 4, [v.x, v.y, v.z, v.w]);
        }
        final m = goboTextureMatrix(g.light.spotTextureKeys);
        _rows
          ..setAll((r + 4) * 4, [m[0], m[1], m[2], m[3]])
          ..setAll((r + 5) * 4, [m[4], m[5], 0, 0]);
      }
      _rows.setAll((r + 3) * 4, [
        g.light.intensity,
        on ? 1 : 0,
        g.afterShadow ? 1 : 0,
        0,
      ]);
    }
    while (_ringReadThrough.length < _ring.length) {
      _ringReadThrough.add(0);
    }
    _ringReadThrough[_cursor] = rendererSubmissions.latestSubmission;
    _cursor = (_cursor + 1) % _ring.length;
    if (GpuWriteHazards.unsafe(_ringReadThrough[_cursor])) {
      GpuWriteHazards.note('shadow info ring');
    }
    if (_infoBlock) {
      _infoView.buffer.overwrite(
        ByteData.sublistView(_rows, 0, 4 * TtShadows._infoBlockRows * 4),
      );
    } else {
      _ring[_cursor].overwrite(ByteData.sublistView(_rows));
    }
    if (_tilesStaged) {
      _tilesStaged = false;
      _tileRing[_cursor].overwrite(ByteData.sublistView(_tiles));
    }
    _push();
    _lap('push');
    occlusionDrawn = false;
    if (camera != null && (count > 0 || goboOn || PipelineWarm.active)) {
      // With the depth prepass running this frame, the occlusion pass is
      // drawn in its place, writing the prepass's linear depth too
      // ([prepassOverride]).
      if (mergeWithPrepass &&
          !_mergeBroken &&
          _occlusionDepthShader != null &&
          !PipelineWarm.active) {
        _pending = (scene, camera);
        return;
      }
      _occlusion(scene, camera);
    }
    // Without this frame's buffer (no render camera, no render size or no
    // shaders), receivers take no shadow rather than a stale one.
    if (!occlusionDrawn && (count > 0 || goboOn)) _push(drawn: false);
  }
}
