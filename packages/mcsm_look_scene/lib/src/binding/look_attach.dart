part of 'look_binding.dart';

extension _LookAttach on LookBinding {
  /// [scene], when given, gets the glow pass (REPORT-glow §5.4).
  /// [postScene] (default [scene]): the scene whose FX_PostColor pass
  /// (research/2026-10-14/postfx) follows this look's scene keys.
  /// [glbs]: the slice-relative GLBs the root instances (one scene of an
  /// episode slice); null: every GLB in `meshes/` and `rigs/`.
  static Future<LookBinding> attach(
    Node root,
    LookFrame frame, {
    required void Function(String) warn,
    Scene? scene,
    Scene? postScene,
    Iterable<String>? glbs,
  }) async {
    final slice = frame.slice.root;
    final mats = <String, TtMaterial>{};
    final bounds = <String, MeshBounds>{};
    // Skinned meshes' per-joint vertex boxes (the view culling's).
    final skinned = <String, SkinnedMeshBounds>{};
    final files = _glbFiles(slice, glbs);
    final (m, b, sk) = await _readGlbsOnWorker(files);
    mats.addAll(m);
    bounds.addAll(b);
    skinned.addAll(sk);
    final nodes = <String, Node>{};
    final objects = <String, _Object>{};
    final groupBounds = <String, _GroupBound>{};
    final agentGroups = <String, Set<String>>{};
    final receiving =
        <(String, PreprocessedMaterial, TtMaterial, AgentLook, String)>[];
    final agentNodes = <String, Node>{};
    final unsupported = <String, Set<String>>{};
    final outlines = <_Outline>[];
    final layered = <String, List<Node>>{};
    var kept = 0;
    final textures = <String, gpu.Texture>{};
    // One GPU copy per file across hosts (shared_targets.dart).
    Future<gpu.Texture> file(String path) async =>
        textures[path] ??= await sharedFileTexture(path);
    // A diffuse texture's shipped mip chain, when the slice carries it
    // (`mipFiles` in its sidecar): the exe uploads every stored level and
    // samples point textures with D3DTEXF_POINT mips [ORACLE 2026-10-31,
    // Wine apitrace, the treehouse's block textures: 16×16 3 levels,
    // 1024×1024 9 levels, POINT/POINT/POINT]; the GLB import's chain is
    // generated (a box filter), which the shipped levels are not.
    final shipped = <String, Future<gpu.Texture?>>{};
    Future<gpu.Texture?> shippedDiffuse(String? file) {
      if (file == null) return Future.value();
      final stem = file.replaceAll(RegExp(r'\.[^./]*$'), '');
      return shipped[stem.toLowerCase()] ??= () async {
        final n = textureMipFiles(slice, stem);
        if (n == 0) return null;
        return sharedFileTexture('$slice/textures/$stem.png', shippedMips: n);
      }();
    }

    final agentIndex = <String, int>{};
    Future<void> walk(Node n, String? agent, Node? agentNode) async {
      // A set split off below (already set up).
      if (_sortKey[n] case (_, _, true)) return;
      nodes.putIfAbsent(n.name.toLowerCase(), () => n);
      for (final c in n.getComponents<ForeignComponent>()) {
        if (c.spec.type == 'telltale.agent') {
          agent = n.name;
          agentNode = n;
          if (c.spec.properties['index'] case IntValue(:final value)) {
            agentIndex[n.name] = value;
          }
        }
      }
      final mesh = n.mesh;
      if (mesh != null && agent != null) {
        // Render Layer sorts the node's draws ahead of depth (REPORT-ui-
        // traces (c)); kept current in update. The exe's alpha key orders a
        // mesh's blended sets by set index after the object's depth (0x6a4704
        // passes index + 2 as the key's sub field, 0x6a37bb): an unskinned
        // mesh with a blended set gets one child node per set, so each set
        // has its own order (the hearts' background, outline, fill).
        final prims = [...mesh.primitives];
        // Whether a set draws on the alpha path now (drawAlphaMode: the set's
        // mode, its texture instance's Alpha Mode key, forced alpha).
        bool blended(MeshPrimitive p) {
          final tt = mats[p.material.name];
          if (tt == null) return false;
          if (tt.outlineHull) return tt.blend;
          return _LookConstants._blendOf(tt, frame.agent(agent!)) !=
              DrawBlend.opaque;
        }

        final split = prims.length > 1 && n.skin == null && prims.any(blended);
        final drawNode = <MeshPrimitive, Node>{};
        if (split) {
          n.mesh = null;
          // A blended set's outline hull draws under the mesh's blended
          // sets: the exe's slime wall (Ep108 arena walls,
          // obj_wallSlimeBlocks: a translucent outer cube, set 1, with a grey
          // 0.5 hull, over an inner cube, set 0) shows the hull's colour
          // through the slime and the inner cube over it (with Toon Outline
          // Color red the whole cube turns orange, red at the rim, the inner
          // cube still green) [ORACLE 2026-11-02, Wine, ep108a,
          // cs_slimeTNTTrap_1 at 2.13 s]. Ordered after its set (its
          // primitive comes next), the port's opaque hull (alpha 1) covered
          // the slime with a flat grey panel (run 20261101-195923 dump 21).
          for (final (i, p) in prims.indexed) {
            final c = Node(mesh: Mesh.primitives(primitives: [p]));
            final hull = p.material.name.endsWith('#hull');
            _sortKey[c] = (hull ? 2 : i + 2, blended(p), true);
            if (hull && blended(p)) {
              for (final m in c.getComponents<MeshComponent>()) {
                m.renderOrderBias = -0.2 / 4194304;
              }
            }
            _sortKeyVersion++;
            n.add(c);
            drawNode[p] = c;
            (layered[agent] ??= []).add(c);
            c.renderOrder = frame.agent(agent).renderLayer.toDouble();
          }
        } else {
          _sortKey[n] = (2, prims.any(blended), false);
          _sortKeyVersion++;
          (layered[agent] ??= []).add(n);
          n.renderOrder = frame.agent(agent).renderLayer.toDouble();
        }
        // This mesh's set draws by material name: a hull follows its set.
        final setDraws = <String, _Draw>{};
        for (final prim in prims) {
          final dn = drawNode[prim] ?? n;
          final old = prim.material;
          final tt = mats[old.name];
          if (tt == null) {
            kept++;
            continue;
          }
          for (final u in tt.unsupported) {
            (unsupported[u] ??= {}).add(tt.name);
          }
          if (tt.outlineHull) {
            // SceneToonOutline2 on the set's hull (REPORT-outline §4.3); its
            // receivers get VAR_SHADOW like the mesh.
            final m = await loadTtOutline(
              blend: tt.blend,
              doubleSided: tt.flags & 0x10 != 0,
            );
            // A hull whose program reads the diffuse alpha (the set's
            // feature mask, REPORT-outline §2.2: ALPHA_TEST kills by it,
            // VAR_ALPHA writes it) samples what its set shows, through the
            // set's texture matrix: the exe binds the set's diffuse to s0
            // with its sampler and c12/c13 = the mesh draw's c25/c26 [ORACLE
            // 2026-11-02, Wine apitrace of Ep108 arena walls'
            // cs_slimeTNTTrap_1 at 2.133 s, ep108c]. Taken as alpha 1, the
            // slime wall's grey hull hid Mevia behind it (run
            // 20261101-195923 dump 21).
            final readsAlpha =
                modeAlphaTests(tt.alphaMode) || modeHasVarAlpha(tt.alphaMode);
            final set = readsAlpha
                ? setDraws[old.name.substring(0, old.name.length - 5)]
                : null;
            if (set != null && set.diffuseMap != null) {
              m.parameters.setTexture(
                'diffuse_map',
                set.diffuseMap!,
                sampler: set.diffuseSampler,
              );
              set.hull = m;
            } else if (readsAlpha && old is PhysicallyBasedMaterial) {
              final src = old.baseColorTexture;
              final t = src?.sampledTexture;
              if (src != null && t != null) {
                m.parameters.setTexture(
                  'diffuse_map',
                  t,
                  sampler: gpu.SamplerOptions(
                    minFilter: gpu.MinMagFilter.nearest,
                    magFilter: gpu.MinMagFilter.nearest,
                    mipFilter: gpu.MipFilter.nearest,
                    widthAddressMode: src.sampledSampler.widthAddressMode,
                    heightAddressMode: src.sampledSampler.heightAddressMode,
                  ),
                );
              }
            }
            prim.material = m;
            // The hull is our converter's primitive for effect 11; the exe's
            // caster pass draws the triangle set itself (SceneShadowMap), so
            // the hull casts nothing. In the caster pass its vertex hook
            // (built for the render camera) pushed it off the mesh: a
            // targeted (outlined) zombie took a dark band along its arm and
            // body from its own hull, popping as the target changed.
            prim.castsShadow = false;
            outlines.add(_Outline(agent, m, tt, prim, set: set));
            final look = frame.agent(agent);
            if (!tt.blend) {
              receiving.add((
                agent,
                m,
                tt,
                look,
                look.groupFor(tt.diffuseTexture),
              ));
            }
            continue;
          }
          final look = frame.agent(agent);
          final group = look.groupFor(tt.diffuseTexture);
          (agentGroups[agent] ??= {}).add(group);
          agentNodes[agent] = agentNode!;
          // One object per agent × group × lightmapped: a group that mixes
          // lightmapped and vertex-lit batches is solved per family (the
          // exe's lightmapped test is per batch, INFERRED; 3e review I2).
          final lightmapped = tt.family == Family.lightmapped;
          // Per agent node: a runtime agent re-created under the same name
          // (a menu's clones on reopening) gets its own object.
          final o = objects.putIfAbsent(
            '$agent|$group|$lightmapped|${identityHashCode(agentNode)}',
            () => _Object(LookObject(agent!, group, lightmapped: lightmapped))
              ..agentNode = agentNode
              ..bound = groupBounds.putIfAbsent(
                '$agent|$group|${identityHashCode(agentNode)}',
                _GroupBound.new,
              ),
          );
          // The alpha path writes depth when the agent's effDWA says so
          // (ui_mask; REPORT-ui-traces (c)), fixed at attach. Alpha modes 5
          // and 8 add (SRCALPHA/ONE): the skydomes' star sets.
          final kind = _LookConstants._blendOf(tt, look);
          final asset = _LookConstants._assetFor(kind, look);
          final m = await loadTtMaterial(
            blend: kind != DrawBlend.opaque,
            additive: kind == DrawBlend.add,
            depthWrite: kind == DrawBlend.blend && look.blendDepthWrite,
            blendEquation: ttBlendEquation(kind),
            depthTest: look.renderDepthTest,
          );
          _blendMaterial[m] = kind != DrawBlend.opaque;
          gpu.Texture? emissiveMap, diffuseMap;
          gpu.SamplerOptions? diffuseSampler;
          final spec = _LookConstants._spec(tt, look);
          final p = _LookConstants._constants(
            tt,
            look,
            frame.scene,
            1,
            spec,
            false,
          );
          gpu.Texture? lightMap;
          for (final MapEntry(:key, :value) in p.entries) {
            m.parameters.setVec4(key, value);
          }
          if (old is PhysicallyBasedMaterial) {
            final src = old.baseColorTexture;
            final t = src?.sampledTexture == null
                ? null
                : await shippedDiffuse(tt.diffuseFile) ?? src!.sampledTexture;
            if (src != null && t != null) {
              diffuseMap = t;
              diffuseSampler = gpu.SamplerOptions(
                minFilter: gpu.MinMagFilter.nearest,
                magFilter: gpu.MinMagFilter.nearest,
                mipFilter: gpu.MipFilter.nearest,
                // The T3Texture's own wrap (0x67def0): the fscene document
                // path drops the GLB's sampler, so its address modes come
                // back as repeat.
                widthAddressMode: tt.diffuseClampU
                    ? gpu.SamplerAddressMode.clampToEdge
                    : gpu.SamplerAddressMode.repeat,
                heightAddressMode: tt.diffuseClampV
                    ? gpu.SamplerAddressMode.clampToEdge
                    : gpu.SamplerAddressMode.repeat,
              );
              m.parameters.setTexture(
                'diffuse_map',
                t,
                sampler: diffuseSampler,
              );
            }
          }
          if (tt.lightmap case final lm?) {
            lightMap = await file(lm);
            m.parameters.setTexture(
              'light_map',
              lightMap,
              sampler: _LookConstants._lightMapSampler,
            );
          }
          if (tt.emissive case final em?) {
            emissiveMap = await file(em);
            m.parameters.setTexture(
              'emissive_map',
              emissiveMap,
              sampler: _LookConstants._emissiveSampler,
            );
          }
          gpu.Texture? auxMap;
          if (tt.environment ?? tt.normalMap ?? tt.detail case final path?) {
            auxMap = await file(path);
            m.parameters.setTexture(
              'aux_map',
              auxMap,
              sampler: _LookConstants._auxSampler,
            );
          }
          m.doubleSided = old.doubleSided;
          prim.material = m;
          final draw =
              _Draw(
                  dn,
                  m,
                  tt,
                  p,
                  spec,
                  agent: agent,
                  group: group,
                  asset: asset,
                )
                ..emissiveMap = emissiveMap
                ..diffuseMap = diffuseMap
                ..lightMap = lightMap
                ..auxMap = auxMap
                ..diffuseSampler = diffuseSampler
                ..prim = prim;
          o.draws.add(draw);
          o.bound.draws.add(draw);
          setDraws[old.name] = draw;
          if (kind == DrawBlend.opaque) {
            receiving.add((agent, m, tt, look, group));
          }
        }
      }
      // Paced: a scene built ahead of time lets frames through.
      if (loadPace() case final p?) await p;
      for (final c in n.children) {
        await walk(c, agent, agentNode);
      }
    }

    await walk(root, null, null);
    // Render object +0x334: the agent has a skinned mesh (see _GroupBound).
    final skinnedAgents = <Object?>{
      for (final o in objects.values)
        for (final d in o.draws)
          if (d.tt.family == Family.skinned) o.agentNode,
    };
    for (final o in objects.values) {
      if (skinnedAgents.contains(o.agentNode)) o.bound.deformable = true;
    }
    for (final o in objects.values) {
      final name = frame.agent(o.look.agent).lightEnvNode;
      o.lightEnvNode = LookBinding._findLightEnvNode(o.agentNode, name);
    }
    _LookLayers._assignCoplanarLayers(objects.values, agentIndex);
    // Agents the game creates later (S1's menus clone their buttons): the same
    // material pass over their subtree; their objects join the update. No
    // shadow casters, receivers, glow or outlines are added (UI scenes have
    // none of them).
    Future<List<_Object>> attachMore(
      Node sub,
      Iterable<String> glbFiles,
    ) async {
      for (final f in glbFiles) {
        if (!File(f).existsSync()) continue;
        final (m, b, sk) = readLookGlb(f);
        mats.addAll(m);
        bounds.addAll(b);
        skinned.addAll(sk);
      }
      final before = {...objects.keys};
      await walk(sub, null, null);
      final added = [
        for (final MapEntry(:key, :value) in objects.entries)
          if (!before.contains(key)) value,
      ];
      for (final o in added) {
        final name = frame.agent(o.look.agent).lightEnvNode;
        o.lightEnvNode = LookBinding._findLightEnvNode(o.agentNode, name);
      }
      return added;
    }

    // A mesh the game puts on an existing agent at run time ("D3D Mesh" to a
    // mesh the agent didn't load: Crafting.lua's item meshes): the same
    // pass with that agent; the agent's objects re-pack their lighting so
    // the new materials get it.
    Future<List<_Object>> attachUnder(
      Node sub,
      String agent,
      Node agentNode,
      Iterable<String> glbFiles,
    ) async {
      for (final f in glbFiles) {
        if (!File(f).existsSync()) continue;
        final (m, b, sk) = readLookGlb(f);
        mats.addAll(m);
        bounds.addAll(b);
        skinned.addAll(sk);
      }
      final before = {...objects.keys};
      await walk(sub, agent, agentNode);
      for (final o in objects.values) {
        if (identical(o.agentNode, agentNode)) {
          o
            ..packed = null
            ..inputs = null;
        }
      }
      final added = [
        for (final MapEntry(:key, :value) in objects.entries)
          if (!before.contains(key)) value,
      ];
      for (final o in added) {
        final name = frame.agent(o.look.agent).lightEnvNode;
        o.lightEnvNode = LookBinding._findLightEnvNode(o.agentNode, name);
      }
      return added;
    }

    for (final MapEntry(:key, :value) in unsupported.entries) {
      final why = switch (key) {
        _ => 'not drawn',
      };
      warn('look: $key on ${value.length} materials: $why');
    }
    if (kept > 0) warn('look: $kept primitives keep their PBR material');

    // The camera light rig (`lightrig_rig`) is placed by the game: S1's
    // LightComposerCamera.lua runs in mcsm_game (moves it to the camera on
    // a cut, turns it by the clamp angles, restores it) and the scene
    // binding writes the agent's transform to the node like any other
    // agent's, so the rig also keeps what chores did to it (TownFair's
    // use_boothSlime_2 places it by an absoluteNode). The look only reads
    // the light nodes below.
    // The type-3 light's casters (S2 §1a: Cast Shadow + the cast-group test
    // against the agent's lighting groups).
    // Each agent's meshes (the manifest's list: hidden ones count).
    List<MeshBounds> meshesOf(String agent) => [
      for (final m in (frame.entry(agent)?.json['meshes'] as List?) ?? const [])
        if (m case {'mesh': final String name}) ?bounds[name],
    ];
    final agentBounds = AgentBounds(
      [
        for (final MapEntry(key: agent, value: node) in agentNodes.entries)
          (agent, node, meshesOf(agent)),
      ],
      agentNodes: agentNodes.values.toSet(),
      scaleOf: (agent) => frame.agent(agent).renderScaleValue,
      skinnedOf: (mesh) => skinned[mesh],
      // The outline hulls are pushed out in clip space: never culled.
      cullable: (item) =>
          !outlines.any((o) => identical(o.material, item.material)),
    );
    TtShadows? shadows;
    gpu.Texture? randomLookup;
    // Every type-3 and type-9 light draws its maps into the one occlusion
    // buffer (the dispatch 0x682e90 walks the scene's lights); the first
    // type-3 light that is on leads (the projectors' order is taken against
    // it).
    final mapLights = mapShadowLights(frame.lights);
    final lights = [
      ...shadowLights(frame.lights),
      for (final l in mapLights)
        if (!(l.type == 3 && l.on)) l,
    ];
    if (lights.isEmpty &&
        frame.lights.any((g) => g.type == 5 && g.spotTexture != null)) {
      warn(
        'look: type-5 projectors without a type-3 shadow light are not '
        'drawn (the port keeps them in its shadow buffer)',
      );
    }
    final noise = File('$slice/textures/random_lookup.png');
    if (lights.isNotEmpty && !noise.existsSync()) {
      warn(
        'look: the slice has no textures/random_lookup.png (converter < '
        '3e2): shadows are not drawn',
      );
    } else if (lights.isNotEmpty) {
      final l = lights.first;
      // Every agent that may cast into [l]: `Cast Shadow` is keyed at run
      // time (Ep108's lava race `amb_leapOverMoat_1` turns Em's and Nell's
      // off from 6.0 to 9.5 s, so in the exe only Jesse casts there [ORACLE
      // 2026-11-02, Wine apitrace, ep108a: one shadow map, Jesse's sets];
      // the port drew Em's shadow onto the final chamber's floor from the
      // light switch at 6.18 s on, run 20261101-195923 dump 12), and an
      // agent off at load may be turned on later: the lists take the
      // cast-group test only and [TtShadows.castNow] reads the agent's
      // current look each frame.
      List<(String, Node, List<MeshBounds>)> castersFor(TtLight l) => [
        for (final MapEntry(key: agent, value: groups) in agentGroups.entries)
          if (castsFor(frame.agent(agent), l, groups, ignoreCastShadow: true))
            (agent, agentNodes[agent]!, meshesOf(agent)),
      ];
      final s = shadows =
          TtShadows(
              l,
              castersFor(l),
              more: [for (final o in lights.skip(1)) (o, castersFor(o))],
              agentNodes: agentNodes.values.toSet(),
              scaleOf: (agent) => frame.agent(agent).renderScaleValue,
              warn: warn,
              bounds: agentBounds,
            )
            ..castNow = (agent, l) =>
                castsFor(frame.agent(agent), l, agentGroups[agent] ?? const {});
      final lookup = randomLookup = await file(noise.path);
      await s.loadOcclusion();
      // The colour pass's instanced TtMesh draws (perf3), once per run.
      if (TtShadows.instancingDefault && TtMeshInstancer.enabled) {
        await TtMeshInstancer.install();
      }
      // Type-5 projectors (Gobo Shadows, 0x682100) draw into the same
      // occlusion buffer, after the shadow light's passes when they follow
      // it in the scene's light list (append, 0x4953f0). A light whose spot
      // texture doesn't load builds no pass (0x682194).
      final gobos = <TtLight, int>{};
      final shadowAt = frame.lights.indexOf(l);
      for (final (i, g) in frame.lights.indexed) {
        if (g.type != 5) continue;
        final tex = g.spotTexture;
        if (tex == null) continue;
        final stem = tex.replaceAll(
          RegExp(r'\.d3dtx$', caseSensitive: false),
          '',
        );
        final png = File('$slice/textures/$stem.png');
        if (!png.existsSync()) {
          warn('look: projector ${g.name}: no textures/$stem.png in the slice');
          continue;
        }
        final bit = s.addGobo(
          g,
          await file(png.path),
          tex,
          afterShadow: i > shadowAt,
        );
        if (bit != null) gobos[g] = bit;
      }
      // Sets without CastShadows (mFlags 0x100) stay out of every caster
      // map (0x6a3d18). No Ep101/102 set of a casting agent lacks it.
      for (final o in objects.values) {
        for (final d in o.draws) {
          if (d.tt.flags & 0x100 == 0 && d.prim != null) {
            s.nonCasting.add(d.prim!.geometry);
          }
        }
      }
      // Receivers (S2 §1d): Receive Shadows (or Decal) and the light in the
      // material's group (or the receive group); opaque materials only.
      // Every opaque TtMesh surface draws into the occlusion buffer. A
      // material in a projector's group receives that projector the same
      // way (the per-light stencil bit, 0x6830b0).
      for (final (agent, m, tt, look, group) in receiving) {
        s.addOpaque(m);
        final lightMask = s.lightMaskFor(look, group);
        var mask = 0;
        for (final MapEntry(key: g, value: bit) in gobos.entries) {
          if (receivesFor(look, g, group)) mask |= 1 << bit;
        }
        if (lightMask == 0 && mask == 0) continue;
        s.addReceiver(
          agent,
          m,
          doublesided: look.receiveShadowsDoublesided,
          // mReceiveShadowIntensity < 0: the agent's Receive Shadow
          // Intensity (LRE §2.3).
          intensity: tt.receiveShadowIntensity >= 0
              ? tt.receiveShadowIntensity
              : look.receiveShadowIntensity,
          randomLookup: lookup,
          lightMask: lightMask,
          goboMask: mask,
        );
      }
      final c = frame.scene.shadowColor;
      for (final (_, m, _, _, _) in receiving) {
        m.parameters.setVec4('shadow_color', Vector4(c.x, c.y, c.z, 0));
      }
    }
    // SceneGlow draws glow materials and, through its emissive variants,
    // emissive-mapped ones (the torch heads; ps 3949). A set's glow can
    // come from its texture instance's Glow Intensity key, which chores set
    // later (the potion's glow idle): sets join as they start to glow
    // (update).
    final glowDraws = <(String, _Draw)>[
      for (final o in objects.values)
        for (final d in o.draws)
          if (_LookLayers._glows(d, frame.agent(o.look.agent)))
            (o.look.agent, d..inGlow = true),
    ];
    // Type-6 projectors (Gobo Color, 0x682760): a colour pass per light
    // whose spot texture loads, after the scene and before the glow (the
    // exe draws them after Main_Alpha, before Glow). Ep101/102 have none
    // (their texture is not in the install).
    if (scene != null) {
      final primOf = Map<Object, MeshPrimitive>.identity();
      for (final o in objects.values) {
        for (final d in o.draws) {
          if (d.prim case final p?) primOf[d.material] = p;
        }
      }
      for (final g in frame.lights) {
        if (g.type != 6) continue;
        final tex = g.spotTexture;
        if (tex == null) continue;
        final stem = tex.replaceAll(
          RegExp(r'\.d3dtx$', caseSensitive: false),
          '',
        );
        final png = File('$slice/textures/$stem.png');
        if (!png.existsSync()) {
          warn('look: projector ${g.name}: no textures/$stem.png in the slice');
          continue;
        }
        final takes = Set<MeshPrimitive>.identity(),
            inBuffer = Set<MeshPrimitive>.identity();
        for (final (_, m, _, look, group) in receiving) {
          final p = primOf[m];
          if (p == null) continue;
          inBuffer.add(p);
          if (receivesFor(look, g, group)) takes.add(p);
        }
        bool any(Object n, Set<MeshPrimitive> s) =>
            n is Node && (n.mesh?.primitives.any(s.contains) ?? false);
        final pass = await TtGoboColor.load(g, await file(png.path))
          ..receives = ((n) => any(n, takes))
          ..opaque = ((n) => any(n, inBuffer));
        scene.addRenderPass(pass);
      }
    }
    TtGlow? glow;
    TtDepthOfField? dofPass;
    if (scene != null) {
      glow = await TtGlow.load(scene);
      // A Gobo Color pass composites onto the display image before the
      // glow; the glow then reads that image (clamped) to keep its light.
      glow.hdrInput = !scene.renderPasses.any((p) => p is TtGoboColor);
      glow.blended.addAll([
        for (final o in objects.values)
          for (final d in o.draws)
            if (!_LookLayers._isOpaqueAsset(d.asset)) d.material,
      ]);
      scene.addRenderPass(glow);
      // The mask over the frame's depth prepass, as the exe draws it over
      // its G-buffer's, where the occlusion pass draws that prepass.
      if (TtGlow.maskOverPrepassDefault &&
          shadows != null &&
          shadows.exeLayoutOcclusion) {
        glow.maskOverPrepass = true;
        shadows.afterPrepass = glow.onPrepass;
      }
      // The glow sets stay single in the G-buffer pass (perf3 instancing):
      // the Glow pass finds their depth from the vertex stage it uses.
      final g = glow;
      shadows?.keepSingle = (item) =>
          (g.glow[item.material] ?? 0) > 0 ||
          g.emissive.containsKey(item.material);
      // S1's DOF runs after the glow combine (0x66e040 after 0x66dfc0).
      dofPass = await TtDepthOfField.load();
      scene.addRenderPass(dofPass);
      // The exe's DOF and projected lights read the linear depth made right
      // after the opaque prepass: alpha draws that write depth (Render 3D
      // Alpha's pre-draw, Depth Write Alpha) never reach it (flutter_scene
      // P42; docs/formats/visual.md "Depth of field").
      scene.patchTranslucentDepth = false;
      // Within a frame LookBinding.beforeRender opened (its boxes are this
      // frame's).
      glow.viewCulled = (item, frustum) {
        if (!agentBounds.live) return false;
        // Left out of the view (LookBinding.beforeRender: its camera's
        // Exclude Agents).
        if (item.layers == 0) return true;
        final o = agentBounds.ownerOf(item);
        return o != null && agentBounds.outside(o, frustum);
      };
    }
    return LookBinding._(
        frame,
        objects.values.toList(),
        nodes,
        shadows,
        glow,
        glowDraws,
        outlines,
        postScene ?? scene,
        layered,
        agentBounds,
      )
      ..warn = warn
      .._randomLookup = randomLookup
      .._attachMore = attachMore
      .._attachUnder = attachUnder
      ..dof = dofPass;
  }
}
