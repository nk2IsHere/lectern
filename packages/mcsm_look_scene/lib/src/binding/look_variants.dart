part of 'look_binding.dart';

extension _LookVariants on LookBinding {
  /// [d]'s material for this frame's alpha mode [mode]: swapped in when its
  /// variant is loaded, else loaded now (async) and swapped in on a later
  /// update.
  void _useVariant(_Object o, _Draw d, AgentLook look, int mode) {
    final kind = _LookConstants._kindOf(d.tt, mode, look);
    final asset = _LookConstants._assetFor(kind, look);
    if (asset == d.asset) return;
    final have = d.variants[asset];
    if (have != null) {
      _swapTo(d, asset, have);
      return;
    }
    d.loading[asset] ??= _loadVariant(d, look, kind).then((m) {
      d.variants[asset] = m;
      d.loading.remove(asset);
      d.variantLoaded = true;
    });
  }

  Future<PreprocessedMaterial> _loadVariant(
    _Draw d,
    AgentLook look,
    DrawBlend kind,
  ) async {
    final m = await loadTtMaterial(
      blend: kind != DrawBlend.opaque,
      additive: kind == DrawBlend.add,
      depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
      blendEquation: ttBlendEquation(kind),
      depthTest: look.renderDepthTest,
    );
    m.doubleSided = d.material.doubleSided;
    _blendMaterial[m] = kind != DrawBlend.opaque;
    if (kind != DrawBlend.opaque) {
      glow?.blended.add(m);
      return m;
    }
    // A set turning opaque after attach: an occlusion writer and, as the
    // attach pass decides, a receiver.
    final s = shadows;
    final lookup = _randomLookup;
    if (s != null && lookup != null) {
      s.addOpaque(m);
      final lightMask = s.lightMaskFor(look, d.group);
      if (lightMask != 0) {
        s.addReceiver(
          d.agent,
          m,
          doublesided: look.receiveShadowsDoublesided,
          intensity: d.tt.receiveShadowIntensity >= 0
              ? d.tt.receiveShadowIntensity
              : look.receiveShadowIntensity,
          randomLookup: lookup,
          lightMask: lightMask,
        );
        if (_screenWidth > 0) s.setScreen(_screenWidth, _screenHeight);
      }
      final c = frame.scene.shadowColor;
      m.parameters.setVec4('shadow_color', Vector4(c.x, c.y, c.z, 0));
    }
    return m;
  }

  /// `Render 3D Alpha`'s depth pre-draw for [d] under [look]
  /// (AgentLook.predrawsDepth): the set drawn once more ahead of the
  /// render object's colour sets in the alpha pass, writing depth and no
  /// colour, so its colour draw (LESSEQUAL, no depth write) shows only the
  /// nearest surface (formats/telltale/visual/materials.md "Render 3D
  /// Alpha's depth pre-draw"). The exe's pre-draw runs the set's G-buffer
  /// program, which writes no colour into the main target; here the blend
  /// fmat with depth write under a blend that keeps the target (ZERO, ONE),
  /// its alpha test and UV transform the colour draw's. Its sort key's sub
  /// is 0, the colour sets' the set index + 2: the component's order bias
  /// takes the node's sub off.
  void _usePreDepth(_Draw d, AgentLook look) {
    final kind = _LookConstants._kindOf(d.tt, d.mode, look);
    final want =
        kind != DrawBlend.opaque &&
        look.predrawsDepth(
          d.tt.flags,
          onAlphaPath: drawsOnAlphaPath(
            d.tt,
            instanceMode: look.textureInstance(d.tt.diffuseTexture).alphaMode,
            forced: look.alphaForced,
            agentAlphaPath: look.alphaPath,
          ),
        );
    d.preDepthWanted = want;
    if (want && d.preDepth == null && d.prim != null) {
      d.preDepthLoading ??=
          loadTtMaterial(
            blend: true,
            depthWrite: true,
            blendEquation: ttKeepTarget,
            depthTest: look.renderDepthTest,
          ).then((m) {
            final p = d.prim;
            if (p == null) return;
            m.doubleSided = d.material.doubleSided;
            _copyState(d, d.material, m);
            final prim = MeshPrimitive(p.geometry, m)..castsShadow = false;
            final sub = switch (_sortKey[d.node]) {
              (final sub, _, _) => math.min(sub, 1023),
              _ => 2,
            };
            final c = MeshComponent(Mesh.primitives(primitives: [prim]))
              ..renderOrderBias = -0.4 * sub / 4194304;
            d
              ..preDepthPrim = prim
              ..preDepth = c
              ..variantLoaded = true;
            d.node.addComponent(c);
          });
    }
    if (d.preDepthPrim case final p?) {
      if (want) _copyState(d, d.material, p.material as PreprocessedMaterial);
      p.visible = want && (d.prim?.visible ?? false);
    }
  }

  /// Copies [from]'s constants and [d]'s textures into [to].
  void _copyState(_Draw d, PreprocessedMaterial from, PreprocessedMaterial to) {
    final f = from.parameters, t = to.parameters;
    for (final name in f.parameterNames) {
      if (t.hasParameter(name)) t[name] = f.getParameter(name);
    }
    if (f.getTexture('diffuse_map') case final tex?) {
      t.setTexture('diffuse_map', tex, sampler: d.diffuseSampler);
    }
    if (d.lightMap case final tex?) {
      t.setTexture('light_map', tex, sampler: _LookConstants._lightMapSampler);
    }
    if (d.emissiveMap case final tex?) {
      t.setTexture(
        'emissive_map',
        tex,
        sampler: _LookConstants._emissiveSampler,
      );
    }
    if (d.auxMap case final tex?) {
      t.setTexture('aux_map', tex, sampler: _LookConstants._auxSampler);
    }
  }

  /// Swaps [d]'s set to [m] (variant [asset]) with the current material's
  /// state: its constants and textures.
  void _swapTo(_Draw d, String asset, PreprocessedMaterial m) {
    final from = d.material.parameters, to = m.parameters;
    for (final name in from.parameterNames) {
      if (to.hasParameter(name)) to[name] = from.getParameter(name);
    }
    if (from.getTexture('diffuse_map') case final t?) {
      to.setTexture('diffuse_map', t, sampler: d.diffuseSampler);
    }
    if (d.lightMap case final t?) {
      to.setTexture('light_map', t, sampler: _LookConstants._lightMapSampler);
    }
    if (d.emissiveMap case final t?) {
      to.setTexture(
        'emissive_map',
        t,
        sampler: _LookConstants._emissiveSampler,
      );
    }
    if (d.auxMap case final t?) {
      to.setTexture('aux_map', t, sampler: _LookConstants._auxSampler);
    }
    final old = d.material;
    glow?.glow.remove(old);
    glow?.emissive.remove(old);
    m.depthLayer = d.coplanarLayer;
    d
      ..material = m
      ..asset = asset;
    d.prim?.material = m;
    shadows?.noteMaterials();
    for (final c in d.node.getComponents<MeshComponent>()) {
      // ignore: invalid_use_of_internal_member
      c.refreshMaterials();
    }
    // The node's alpha sort key follows its sets' paths.
    if (_sortKey[d.node] case (final sub, _, final split)) {
      final blended =
          d.node.mesh?.primitives.any(
            (p) => _blendMaterial[p.material] ?? false,
          ) ??
          false;
      _sortKey[d.node] = (sub, blended, split);
      _sortKeyVersion++;
    }
  }

  /// The alpha key's view depth of [nodes] ([_LookLayers._agentMid]), each
  /// agent's bounds centre kept while its nodes' world transforms and
  /// meshes stay (eight corner transforms per primitive per blended agent
  /// each frame otherwise; the camera moves, the agents mostly don't).
  double _agentDepthKept(
    String agent,
    List<Node> nodes,
    Vector3 eye,
    Vector3 forward,
  ) {
    final depths = _order.depths;
    final k = depths[agent];
    if (k != null && k.matches(nodes)) {
      return (k.mid - eye).dot(forward).clamp(0.0, 200.0);
    }
    final mid = _LookLayers._agentMid(nodes);
    if (mid == null) return 0;
    depths[agent] = _KeptMid(nodes, mid);
    return (mid - eye).dot(forward).clamp(0.0, 200.0);
  }

  Map<Node, ({String agent, LocalTransformEntry entry, Node agentNode})>
  _paletteDraws() => {
    for (final o in _objects)
      if (o.agentNode case final an?)
        for (final d in o.draws)
          if (d.tt.localTransform case final lt?)
            d.node: (agent: o.look.agent, entry: lt, agentNode: an),
  };

  /// Each frame a palette set's matrix is built from its entry instead of
  /// the agent's rotation (formats/telltale/visual/meshes.md "How the exe
  /// draws a local-transform palette set"). Type 0 faces the view camera:
  /// the vertex goes to `p + g·(R_face·(axis ⊙ v) + R·t)` (p, R the agent
  /// node's world position and rotation, g its Render Global Scale, axis its
  /// Render Axis Scale, t the entry's translation; R_face = q_cam ·
  /// q(180° about Y), the camera's rotation times diag(−1, 1, −1) in either
  /// frame, as `Camera Facing`). Other types take the entry's transform as
  /// the set's own (types 1 and 2 are untraced and S1 has none). The draw
  /// node's local transform is set so its world matrix is that one.
  void _placePaletteSets(Camera? camera) {
    final palettes = _palettes ??= _paletteDraws();
    if (palettes.isEmpty || camera is! PerspectiveCamera) return;
    final f = (camera.target - camera.position)..normalize();
    final right = camera.up.cross(-f)..normalize();
    final up = (-f).cross(right);
    final face = Matrix3.columns(-right, up, f);
    for (final MapEntry(key: n, value: (:agent, :entry, :agentNode))
        in palettes.entries) {
      if (n.parent == null) continue;
      final world = agentNode.globalTransform;
      final p = world.getTranslation();
      final r = world.getRotation();
      for (var i = 0; i < 3; i++) {
        final c = r.getColumn(i);
        final l = c.length;
        if (l > 0) r.setColumn(i, c / l);
      }
      final g = switch (frame.valueOf(agent, 'Render Global Scale')) {
        final num v => v.toDouble(),
        _ => 1.0,
      };
      final scale = renderScale(frame.valueOf, agent);
      // The Telltale frame's z is mirrored in flutter_scene's.
      final t = entry.translation;
      final Matrix4 m;
      if (entry.cameraFacing == 0) {
        final at = p + r.transformed(Vector3(t.x, t.y, -t.z) * g);
        m = Matrix4.identity()
          ..setTranslation(at)
          ..setRotation(face)
          ..scaleByVector3(scale);
      } else {
        final q = entry.rotation;
        final local = Matrix4.compose(
          Vector3(t.x, t.y, -t.z),
          Quaternion(-q.x, -q.y, q.z, q.w),
          Vector3.all(1),
        );
        m = world.clone()
          ..scaleByVector3(scale)
          ..multiply(local);
      }
      final parent = n.parent!.globalTransform.clone()..invert();
      n.localTransform = parent..multiply(m);
    }
  }
}
