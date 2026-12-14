part of 'look_passes.dart';

/// An agent's mesh draws: its sets (the meshes shown, their materials as
/// the look draws them), their objects' bounds and lighting, the main
/// pass's draws, its shadow caster and its glow sets.
extension _TtAgentDraws on LookPasses {
  /// Whether worlds [a] and [b] hold the same values.
  static bool _sameWorld(Float32List a, Float32List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether each set of [params] turns its specular on or off as before
  /// under this agent's lighting.
  bool _specularHolds(List<_SetParams> params) {
    for (var i = 0; i < params.length; i++) {
      final x = params[i];
      if (specularOn(x.spec, _agentSolved[x.object]!) != x.specOn) return false;
    }
    return true;
  }

  void _agentDraws(
    SceneAgent a,
    bool excluded,
    LookFrame frame,
    double exposure,
    Vector4 plane,
    Uint8List frameInfo,
    Uint8List viewInfo,
    MirroredCamera camera,
    List<DrawPlan> out,
    List<(double, DrawPlan)> translucent,
    List<_ShadowAgent> shadowAgents,
    List<_GlowSet> glowSets,
  ) {
    final look = frame.agent(a.name);
    // An art render draws an agent without Render Color Write as depth
    // only. Play keeps drawing its colour.
    final colorWrite = look.renderColorWrite || !SliceIndex.artRender;
    final world = MirroredCamera.mirroredInto(a.world, _agentWorld);
    final scale = look.renderScaleValue;
    final objectMatrix = scale.x == 1 && scale.y == 1 && scale.z == 1
        ? world
        : world * Matrix4.diagonal3(scale);
    // An unskinned agent whose look, textures and place are last frame's
    // has last frame's sets and bounds (_AgentMemo), by view, frame and
    // agent.
    final memos = _agentMemosOf(frame);
    final memo = memos[a.name];
    // Its sets (look_agent_sets.dart): last frame's while what they read
    // holds, whatever moved.
    final kept = _agentSets(a, look, frame);
    final still =
        memo != null &&
        a.bones == null &&
        identical(memo.look, look) &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets) &&
        _sameWorld(memo.world, a.world);
    // A skinned agent whose look, textures and sets are last frame's keeps
    // its draws, whatever its pose: they bind its joints by role. Its
    // bounds, lighting, joints and caster box are this frame's.
    final posed =
        memo != null &&
        a.bones != null &&
        identical(memo.look, look) &&
        identical(memo.textures, a.textures) &&
        identical(memo.sets, kept.sets);
    // The draws, then their objects' bounds (one per light group and
    // family, as LookBinding groups them) and lighting.
    final sets = kept.sets;
    // The outline hulls (mesh, hull material, primitive, its set's key) and
    // the sets by `<mesh>|<material>`; the agent's mesh bounds by D3DMesh
    // name and its rig's inverse binds (the shadow casters' boxes).
    final hulls = kept.hulls, setIndex = kept.setIndex;
    final meshBounds = kept.meshBounds;
    final binds = kept.binds;
    final bounds = still ? memo.bounds : <LookObject, (Vector3, double)>{};
    final skinnedObjects = _skinnedObjects..clear();
    if (!still) {
      for (var i = 0; i < sets.length; i++) {
        final (_, tt, _, o, _) = sets[i];
        // Its bound (LookBinding._bound): the material's sphere through
        // the agent's world, merged per group.
        final s = tt.sphereCenter;
        final v = LookPasses._transformInto(a.world, s, _setCenter);
        final (c, r) = bounds[o] ?? (Vector3.zero(), 0.0);
        bounds[o] = (c, mergeSphere(c, r, v, tt.sphereRadius));
        if (kept.rig != null) skinnedObjects.add(o);
      }
    }
    final lighting = _agentLighting..clear();
    Vector3? lightEnvPoint;
    final solved = _agentSolved..clear();
    for (final MapEntry(key: o, value: (c, r)) in bounds.entries) {
      // 1.1f for a render object with a skinned mesh (LookBinding._bound,
      // formats/telltale/visual/shading.md "The 1.1 radius factor").
      o
        ..center.setFrom(c)
        ..radius = skinnedObjects.contains(o)
            ? LookPasses._f32(LookPasses._f32(r) * LookPasses._f32(1.1))
            : r;
      // The LightEnv point, only where the solve samples the probes: the
      // agent's `Render LightEnv Node` joint (default the head), else its
      // root, as the look reads it (LookBinding's lightEnvNode).
      final p =
          frame.probes == null || !frame.scene.lightEnvEnabled || !look.lightEnv
          ? null
          : lightEnvPoint ??= LookPasses._lightEnvPoint(a, look, scale);
      // A render texture's view takes the lighting the scene's own view
      // solved this frame: the solve steps the slot-0 hysteresis, once a
      // frame (look_render_textures.dart).
      final l = solved[o] = _rtt != null
          ? o.lighting ?? frame.solve(o, lightEnvPoint: p)
          : frame.solve(o, lightEnvPoint: p);
      // Rewritten in place: an object's packed lighting is read within its
      // agent's draws only.
      // alloc: once per object
      final packed = _packedLighting[o] ??= [
        for (final _ in lightingKeys) Vector4.zero(),
      ];
      packLightingValues(packed, l);
      lighting[o] = packed;
    }
    // A later stage duplicate's draws a few depth steps back
    // (look_duplicates.dart).
    final level = _duplicateLevel(a, sets, bounds);
    final info = level == 0 ? frameInfo : _duplicateInfo(level, camera);
    // Out of the view (no object's sphere, a skinned one's half again,
    // meets the frustum), the agent draws nothing, as the look culls it;
    // it still casts where a light takes it. An agent the camera's
    // `Exclude Agents` names is out of its view the same way: the exe
    // appends no view to its render-list entry, and its shadow maps hang
    // from the entry alone (formats/telltale/visual/materials.md
    // "Exclude Agents").
    var inView = false;
    if (!excluded) {
      final sphere = _cullSphere;
      for (final o in bounds.keys) {
        final (c, r) = bounds[o]!;
        final grow = skinnedObjects.contains(o) ? 1.5 : 1.0;
        sphere
          ..center.setValues(c.x, c.y, -c.z)
          ..radius = r * grow + 0.01;
        if (_frustum.intersectsWithSphere(sphere)) {
          inView = true;
          break;
        }
      }
      // A render-scaled agent is in the view when a set's sphere, scaled
      // with the agent, meets it. The exe tests the unscaled box and drops
      // Ep102's scaled title while half of it is in the frame
      // (formats/telltale/visual/shadows.md "The view test is the unposed
      // mesh box without the render scale"). The port draws it.
      if (!inView && (scale.x != 1 || scale.y != 1 || scale.z != 1)) {
        inView = _scaledSetsInView(a, sets, scale, kept.rig != null, sphere);
      }
      // A skinned agent out of its bind-pose spheres is in the view when its
      // posed box is. A pose can carry a mesh far from its bind pose, and the
      // exe culls by the unposed box (formats/telltale/visual/shadows.md "The
      // view test is the unposed mesh box"). The port draws it.
      if (!inView && binds != null) {
        final box = _posedBox(a, _casterMeshes(kept), binds);
        inView =
            box != null &&
            posedBoxInView(
              _frustum,
              box.$1,
              box.$2,
              _scaledWorld(a, scale),
              sphere,
            );
      }
    }
    if (!inView && !_castsAny(look, sets)) {
      if (a.bones == null && !still) {
        // alloc: an agent whose sets changed
        memos[a.name] = _AgentMemo(
          look,
          a.textures,
          Float32List.fromList(a.world),
          sets,
          hulls,
          setIndex,
          bounds,
          meshBounds,
        );
      }
      return;
    }
    // The agent's view depth for the alpha sort: its bounds' centre (the
    // look's agent mid point), along the camera's forward, over 0–200.
    final toMid = _toMid;
    if (bounds.isEmpty) {
      toMid.setValues(a.position[0], a.position[1], -a.position[2]);
    } else {
      final mid = bounds.values.first.$1;
      toMid.setValues(mid.x, mid.y, -mid.z);
    }
    final depth = (toMid..sub(camera.position))
        .dot(camera.forward)
        .clamp(0.0, 200.0);
    final q = ((1 - depth * 0.005) * 4095).floor();
    // The lighting as packed, to tell whether last frame's draws hold:
    // into the builder's scratch, copied only where it is kept.
    final litCount = lighting.length * lightingKeys.length * 4;
    // alloc: once the scratch is outgrown
    if (_litScratch.length < litCount) _litScratch = Float32List(litCount * 2);
    final lit = _litScratch;
    var at = 0;
    for (final l in lighting.values) {
      for (var ki = 0; ki < l.length; ki++) {
        lit.setRange(at, at + 4, l[ki].storage);
        at += 4;
      }
    }
    final sameLit =
        memo != null && _TtAgentKeep._sameLit(memo.lit, lit, litCount);
    final d = still || posed ? memo.draws : null;
    if (d != null &&
        memo!.inView == inView &&
        memo.level == level &&
        // The view depth orders only the translucent draws.
        (memo.q == q || d.translucent.isEmpty) &&
        identical(memo.scene, frame.scene) &&
        memo.exposure == exposure &&
        memo.plane == plane &&
        memo.size.$1 == width &&
        memo.size.$2 == height &&
        (sameLit || _specularHolds(d.params))) {
      // The lighting moved alone: each set's block again from its
      // constants and the new lighting, in place.
      if (!sameLit) {
        for (final x in d.params) {
          _putParams(x.state, x.base, lighting[x.object]!);
        }
        memo.lit = _TtAgentKeep._litCopy(lit, litCount);
      }
      // A posed agent's caster box first, as a new caster reads the pose
      // before its sets' joints.
      if (posed) {
        d.caster.corners = _agentCorners(
          a,
          frame,
          scale,
          kept,
          binds,
          d.caster.corners,
        );
      }
      // The kept draws bind their blocks by role: this frame's bytes, in
      // the order of the sets as a new draw binds them.
      for (final x in d.params) {
        final st = x.state;
        _frameBlocks[st.paramsRole.block] = st.paramsBytes;
        if (sameLit) _steadyCandidate(st.params, st.paramsBytes);
        final prim = st.prim!;
        if (!posed) {
          // A still agent's object block holds last frame's bytes.
          _frameBlocks[st.objectRole.block] = st.objectBytes;
          _slots.markSteady(st.objectBytes);
        } else if (prim.palette case final palette?) {
          _skinnedJoints(a, scale, palette, prim.inverseBinds);
          _skinnedInfoOf(camera);
        } else {
          // A posed agent's unskinned set follows its world (a camera-facing
          // set keeps no draws).
          LookPasses._objectBlockInto(st.object, objectMatrix);
          _frameBlocks[st.objectRole.block] = st.objectBytes;
        }
      }
      for (var i = 0; i < d.rtts.length; i++) {
        _wantRenderTexture(d.rtts[i]);
      }
      out.addAll(d.out);
      translucent.addAll(d.translucent);
      glowSets.addAll(d.glow);
      d.caster.inView = inView;
      if (d.caster.sets.isNotEmpty) shadowAgents.add(d.caster);
      return;
    }
    final out0 = out.length, tr0 = translucent.length, gl0 = glowSets.length;
    final paramsOf = <_SetParams>[];
    final rtts = <_RenderTexture>[];
    final caster = _ShadowAgent(
      look,
      _agentCorners(a, frame, scale, kept, binds),
      {for (final (_, tt, _, _, _) in sets) look.groupFor(tt.diffuseTexture)},
    );
    // An outline hull's vertex stage (its own params bytes): S1Object (a
    // palette set's own placement) or the skinned stage's joints.
    Uint8List? plain;
    StageResources vertexOf(_Prim prim, TtMaterial tt, Uint8List params) =>
        switch (prim.palette) {
          null => StageResources(
            blocks: {
              'S1Object': switch (tt.localTransform) {
                final lt? => LookPasses._objectBlock(
                  LookPasses._paletteSet(
                    lt,
                    world,
                    scale,
                    a.name,
                    frame,
                    camera,
                  ),
                ),
                null => plain ??= LookPasses._objectBlock(objectMatrix),
              },
              'MaterialParams': params,
              'FrameInfo': info,
            },
          ),
          final palette => _skinnedResources(
            a,
            scale,
            palette,
            prim.inverseBinds,
            camera,
            params,
          ),
        };
    caster.inView = inView;
    final setPlans = <DrawPlan>[];
    // The alpha sort key of set [sub]: Render Layer, then the agent's view
    // depth, then the set.
    double orderOf(int sub) =>
        look.renderLayer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
    for (final (sub, (mesh, tt, mode, o, prim)) in sets.indexed) {
      final kind = ttDrawBlend(tt, mode, look);
      // Out of the view only an opaque set that casts reaches a map.
      if (!inView && (kind != DrawBlend.opaque || tt.flags & 0x100 == 0)) {
        continue;
      }
      final skinned = prim.palette != null;
      final (vs, ps) = LookPasses._programs(kind, skinned);
      final spec = ttSpec(tt, look);
      final specOn = specularOn(spec, solved[o]!);
      final emissiveKey = look.emissiveIntensity(
        tt.emissive?.split(_slashes).last,
      );
      // One MaterialParams buffer for both stages (the shadows write theirs):
      // the defaults and the set's constants (kept while their inputs hold:
      // the look and scene look objects are re-read only when they moved),
      // then the object's lighting.
      final had = _constants[(a.name, mesh)];
      final Float32List base;
      if (had != null &&
          identical(had.look, look) &&
          identical(had.scene, frame.scene) &&
          had.exposure == exposure &&
          had.specOn == specOn &&
          had.mode == mode &&
          had.plane == plane) {
        base = had.base;
      } else {
        base = Float32List.fromList(_defaultParams);
        LookPasses._put(
          base,
          ttDrawConstants(
            tt,
            look,
            frame.scene,
            exposure,
            spec,
            specOn,
            plane,
            mode: mode,
            instance: look.textureInstance(tt.diffuseTexture),
            emissiveKey: emissiveKey,
          ),
        );
        _constants[(a.name, mesh)] = (
          look: look,
          scene: frame.scene,
          exposure: exposure,
          specOn: specOn,
          mode: mode,
          plane: plane.clone(),
          base: base,
        );
      }
      // The set's kept state in this view (_SetState): its MaterialParams
      // and S1Object bytes rewritten in place and bound by role, so its
      // draw stays the same object while only they change.
      final st = _setState(a.name, mesh, base.length);
      final params = st.params;
      _putParams(st, base, lighting[o]!);
      _frameBlocks[st.paramsRole.block] = st.paramsBytes;
      paramsOf.add((
        params: params,
        base: base,
        object: o,
        spec: spec,
        specOn: specOn,
        state: st,
      ));
      // A shown instance with a Render Camera samples its camera's picture
      // this frame (look_render_textures.dart).
      final rtt = inView ? _renderTextureOf(a.name, look, tt) : null;
      if (rtt != null) {
        rtts.add(rtt);
        _wantRenderTexture(rtt);
      }
      // The vertex stage's own block: S1Object (a palette set's own
      // placement), or the skinned stage's joints.
      final palette = prim.palette;
      final Uint8List vertexKey;
      if (palette == null) {
        LookPasses._objectBlockInto(st.object, switch (tt.localTransform) {
          final lt? => LookPasses._paletteSet(
            lt,
            world,
            scale,
            a.name,
            frame,
            camera,
          ),
          null => objectMatrix,
        });
        _frameBlocks[st.objectRole.block] = st.objectBytes;
        vertexKey = info;
      } else {
        vertexKey = _skinnedJoints(a, scale, palette, prim.inverseBinds);
        // Its FrameInfo role, bound this frame whether its draw is kept or
        // made.
        _skinnedInfoOf(camera);
      }
      final drawState = _stateOf(
        prim.doubleSided,
        look.renderDepthTest,
        kind == DrawBlend.opaque ||
            (kind == DrawBlend.blend && look.blendDepthWrite),
        kind,
        colorWrite,
      );
      final textures = _texturesOf(tt, rtt?.texture ?? _diffuseOf(a, look, tt));
      final samplers = _samplers[tt] ??= _setSamplers(tt);
      final DrawPlan draw;
      final keptDraw = st.draw;
      if (keptDraw != null &&
          st.vs == vs &&
          st.ps == ps &&
          identical(st.prim, prim) &&
          identical(st.drawState, drawState) &&
          identical(st.viewport, _viewport) &&
          identical(st.vertexKey, vertexKey) &&
          identical(st.viewInfo, viewInfo) &&
          identical(st.textures, textures) &&
          identical(st.samplers, samplers)) {
        draw = keptDraw;
      } else {
        draw = st.draw = _setDraw(
          a.name,
          mesh,
          vs,
          ps,
          prim,
          drawState,
          st,
          vertexKey,
          viewInfo,
          textures,
          samplers,
          skinnedInfo: palette == null ? null : _skinnedInfoOf(camera),
        );
        st
          ..vs = vs
          ..ps = ps
          ..prim = prim
          ..drawState = drawState
          ..viewport = _viewport
          ..vertexKey = vertexKey
          ..viewInfo = viewInfo
          ..textures = textures
          ..samplers = samplers;
      }
      final plan = (draw,);
      if (inView && colorWrite) {
        glowSets.add(
          _TtPostPlan.glowSet(
            plan.$1,
            tt,
            look,
            mode,
            kind == DrawBlend.opaque,
            prim.doubleSided,
            emissiveKey,
          ),
        );
      }
      if (kind == DrawBlend.opaque) {
        if (inView) out.add(plan.$1);
        caster.sets.add(
          _ShadowSet(
            look,
            tt,
            look.groupFor(tt.diffuseTexture),
            prim.doubleSided,
            plan.$1,
            params,
          ),
        );
      } else if (inView) {
        translucent.add((orderOf(sub), plan.$1));
        if (look.predrawsDepth(
          tt.flags,
          onAlphaPath: drawsOnAlphaPath(
            tt,
            instanceMode: look.textureInstance(tt.diffuseTexture).alphaMode,
            forced: look.alphaForced,
            agentAlphaPath: look.alphaPath,
          ),
        )) {
          // Ahead of every colour set of the agent (the exe's sort sub 0
          // against the colour sets' index + 2).
          translucent.add((orderOf(0) - 2e-9, _preDepth(plan.$1, prim)));
        }
      }
      setPlans.add(plan.$1);
    }
    for (final (mesh, tt, prim, key) in hulls) {
      if (!inView ||
          !outlineDrawn(
            tt.flags,
            colorWrite: look.renderColorWrite,
            toonOutline: look.toonOutline,
          )) {
        continue;
      }
      final si = setIndex[key];
      final readsAlpha =
          modeAlphaTests(tt.alphaMode) || modeHasVarAlpha(tt.alphaMode);
      final (d, params) = _hullDraw(
        label: '${a.name}/$mesh',
        mesh: mesh,
        tt: tt,
        look: look,
        prim: prim,
        vertex: (p) => vertexOf(prim, tt, p),
        set: readsAlpha && si != null ? setPlans[si] : null,
        frame: frame,
        exposure: exposure,
        plane: plane,
        camera: camera,
      );
      if (tt.blend) {
        // Under its set: in Main_Alpha the hulls draw before their sets.
        translucent.add((orderOf(si ?? 0) - 1e-9, d));
        continue;
      }
      out.add(d);
      // Its receivers' shadow like the mesh's; the glow mask's depth.
      caster.sets.add(
        _ShadowSet(
          look,
          tt,
          look.groupFor(tt.diffuseTexture),
          prim.doubleSided,
          d,
          params,
          shadowAt: _outlineParams.indexOf('shadow'),
          occlusionSampler: 1,
          hull: true,
        ),
      );
      glowSets.add(_GlowSet(d, true, prim.doubleSided, 0, null));
    }
    if (caster.sets.isNotEmpty) shadowAgents.add(caster);
    // Its draws stand for next frame while nothing they read moves: not
    // with a camera-facing palette set or an outline hull (both follow the
    // camera).
    final camera0 =
        hulls.isNotEmpty || sets.any((x) => x.$2.localTransform != null);
    memos[a.name] = _AgentMemo(
      look,
      a.textures,
      Float32List.fromList(a.world),
      sets,
      hulls,
      setIndex,
      bounds,
      meshBounds,
      inView: inView,
      level: level,
      q: q,
      scene: frame.scene,
      exposure: exposure,
      plane: plane.clone(),
      size: (width, height),
      lit: _TtAgentKeep._litCopy(lit, litCount),
      draws: camera0
          ? null
          : (
              out: out.sublist(out0),
              translucent: translucent.sublist(tr0),
              glow: glowSets.sublist(gl0),
              caster: caster,
              params: paramsOf,
              rtts: rtts,
            ),
    );
  }
}

extension _TtAgentKeep on LookPasses {
  /// [a]'s caster box corners this frame from its entry's meshes
  /// ([_casterCorners]), whose bounds its [sets] keep while the entry's
  /// mesh list is the same object.
  List<Vector3>? _agentCorners(
    SceneAgent a,
    LookFrame frame,
    Vector3 scale,
    _AgentSets sets,
    Map<String, Matrix4>? binds, [
    List<Vector3>? into,
  ]) => _casterCorners(a, scale, _casterMeshes(sets), binds, into);

  /// Whether a sphere of [sets], scaled by the agent's render [scale] about
  /// its origin and placed by its world, meets the view. A skinned set's
  /// sphere grows as the bind-pose test grows it.
  bool _scaledSetsInView(
    SceneAgent a,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
    Vector3 scale,
    bool skinned,
    Sphere sphere,
  ) {
    final w = a.world;
    final grow =
        math.max(scale.x.abs(), math.max(scale.y.abs(), scale.z.abs())) *
        (skinned ? 1.1 * 1.5 : 1.0);
    for (var i = 0; i < sets.length; i++) {
      final tt = sets[i].$2;
      final s = tt.sphereCenter;
      final x = s.x * scale.x, y = s.y * scale.y, z = s.z * scale.z;
      sphere
        ..center.setValues(
          w[0] * x + w[4] * y + w[8] * z + w[12],
          w[1] * x + w[5] * y + w[9] * z + w[13],
          -(w[2] * x + w[6] * y + w[10] * z + w[14]),
        )
        ..radius = tt.sphereRadius * grow + 0.01;
      if (_frustum.intersectsWithSphere(sphere)) return true;
    }
    return false;
  }

  /// The bounds of the meshes of [sets]' entry, kept while the entry's mesh
  /// list is the same object.
  List<MeshBounds> _casterMeshes(_AgentSets sets) {
    final list = sets.entry?.json['meshes'] as List?;
    final meshes = sets.casterMeshes;
    if (meshes != null && identical(sets.casterMeshesOf, list)) return meshes;
    sets.casterMeshesOf = list;
    // alloc: an agent's sets or entry changed
    return sets.casterMeshes = [
      for (final m in (list ?? const []).cast<Map>())
        if (m['mesh'] case final String name) ?sets.meshBounds[name],
    ];
  }

  /// The agent memos of [frame] in the view being built, by agent name.
  Map<String, _AgentMemo> _agentMemosOf(LookFrame frame) {
    // alloc: once per view and frame
    final byFrame = _agentMemos[_view] ??= HashMap.identity();
    // alloc: once per view and frame
    return byFrame[frame] ??= {};
  }

  /// Whether any light that casts takes [look]'s agent: one of its sets'
  /// groups in the light's groups ([castsFor]).
  bool _castsAny(
    AgentLook look,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
  ) {
    if (_castLights.isEmpty) return false;
    final groups = _castGroups..clear();
    for (var i = 0; i < sets.length; i++) {
      groups.add(look.groupFor(sets[i].$2.diffuseTexture));
    }
    for (var i = 0; i < _castLights.length; i++) {
      if (castsFor(look, _castLights[i], groups)) return true;
    }
    return false;
  }

  /// Whether [kept] holds the first [n] floats of [now].
  static bool _sameLit(Float32List kept, Float32List now, int n) {
    if (kept.length != n) return false;
    for (var i = 0; i < n; i++) {
      if (kept[i] != now[i]) return false;
    }
    return true;
  }

  // alloc-cold: lighting that moved, kept with its draws.
  static Float32List _litCopy(Float32List lit, int n) =>
      Float32List.fromList(Float32List.sublistView(lit, 0, n));
}

extension _TtSetDraws on LookPasses {
  bool _depthOnly(DrawPlan d) =>
      d.state.blends.isNotEmpty && d.state.blends.first.writeMask == 0;

  /// The draw state of a set. A set without [colorWrite] writes depth only.
  DrawState _stateOf(
    bool doubleSided,
    bool depthTest,
    bool depthWrite,
    DrawBlend kind,
    bool colorWrite,
  ) => _states[(doubleSided, depthTest, depthWrite, kind, colorWrite)] ??=
      DrawState(
        cull: doubleSided ? 'none' : 'back',
        frontCounterClockwise: true,
        depthTest: depthTest,
        depthWrite: depthWrite,
        depthFunc: 'lessEqual',
        blends: [
          colorWrite ? LookPasses._blend(kind) : const Blend(writeMask: 0),
        ],
      );

  /// The kept state of [agent]'s set [mesh] in this view (its maps and
  /// state made once per view, agent and set).
  _SetState _setState(String agent, String mesh, int floats) {
    // alloc: once per view
    final byAgent = _setStates[_view] ??= HashMap();
    // alloc: once per view and agent
    final bySet = byAgent[agent] ??= HashMap();
    final had = bySet[mesh];
    if (had != null && had.params.length == floats) return had;
    // alloc: once per set and view
    return bySet[mesh] = _SetState('$_view $agent $mesh', floats);
  }

  /// The view's skinned FrameInfo role, made once a view and frame.
  Uint8List _skinnedInfoOf(MirroredCamera camera) {
    final had = _skinnedInfo;
    if (had != null) return had;
    // alloc: once per view and frame, the camera's block
    final info = Float32List(44)
      ..setAll(0, _identityStorage)
      ..setAll(16, camera.transform.storage)
      ..[32] = camera.position.x
      ..[33] = camera.position.y
      ..[34] = camera.position.z
      ..[35] = 1;
    // alloc: once per view and frame, the role's name
    final name = 'S1 SkinnedFrameInfo $_view';
    // alloc: once per view and frame, the block's view
    return _skinnedInfo = _role(name, info.buffer.asUint8List());
  }

  static final _identityStorage = Matrix4.identity().storage;

  // alloc-cold: once per material.
  /// A set's samplers: its diffuse map's address modes, the lightmap's
  /// clamp and the point samplers of its other maps.
  Map<int, SamplerState> _setSamplers(TtMaterial tt) => {
    0: SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: [
        tt.diffuseClampU ? 'clamp' : 'wrap',
        tt.diffuseClampV ? 'clamp' : 'wrap',
        'wrap',
      ],
    ),
    1: const SamplerState(
      mipLinear: false,
      address: ['clamp', 'clamp', 'clamp'],
    ),
    2: _pointSampler(tt.emissive),
    3: _pointSampler(tt.environment ?? tt.normalMap ?? tt.detail),
    4: const SamplerState(),
  };

  // alloc-cold: a set whose draw changed.
  /// A set's draw over its kept state's roles: [vertexKey] is the unskinned
  /// stage's FrameInfo or the skinned stage's JointInfo role.
  DrawPlan _setDraw(
    String agent,
    String mesh,
    String vs,
    String? ps,
    _Prim prim,
    DrawState drawState,
    _SetState st,
    Uint8List vertexKey,
    Uint8List viewInfo,
    Map<String, TextureRef> textures,
    Map<int, SamplerState> samplers, {
    Uint8List? skinnedInfo,
  }) => DrawPlan(
    label: '$agent/$mesh',
    vertex: vs,
    pixel: ps,
    geometry: DrawMeshGeometry(mesh, 0, 0, prim.indices),
    state: drawState,
    viewport: _viewport,
    vertexResources: StageResources(
      blocks: skinnedInfo == null
          ? {
              'S1Object': st.objectRole.block,
              'MaterialParams': st.paramsRole.block,
              'FrameInfo': vertexKey,
            }
          : {
              'FrameInfo': skinnedInfo,
              'MaterialParams': st.paramsRole.block,
              'JointInfo': vertexKey,
            },
    ),
    pixelResources: StageResources(
      blocks: {'ViewInfo': viewInfo, 'MaterialParams': st.paramsRole.block},
      textures: textures,
      samplers: samplers,
    ),
  );
}

extension _TtPreDepth on LookPasses {
  /// `Render 3D Alpha`'s depth pre-draw of [colour] (AgentLook.predrawsDepth,
  /// formats/telltale/visual/materials.md "Render 3D Alpha's depth
  /// pre-draw"): the set once more ahead of the agent's colour sets, writing
  /// depth and no colour, so its colour draw (LESSEQUAL, no depth write)
  /// shows only the nearest surface. The exe draws it with the set's
  /// G-buffer program; here the colour draw's blend program with its alpha
  /// test and UV transform, the depth write on and a blend that keeps the
  /// target, as S1's look drew it.
  DrawPlan _preDepth(DrawPlan colour, _Prim prim) => DrawPlan(
    // alloc: once per pre-drawn set while its draws are kept
    label: '${colour.label} depth',
    vertex: colour.vertex,
    pixel: colour.pixel,
    geometry: colour.geometry,
    state: _preDepthStates[(prim.doubleSided, colour.state.depthTest)] ??=
        DrawState(
          cull: prim.doubleSided ? 'none' : 'back',
          frontCounterClockwise: true,
          depthTest: colour.state.depthTest,
          depthWrite: true,
          depthFunc: 'lessEqual',
          blends: const [
            Blend(
              enabled: true,
              color: ['zero', 'one', 'add'],
              alpha: ['zero', 'one', 'add'],
            ),
          ],
        ),
    viewport: colour.viewport,
    vertexResources: colour.vertexResources,
    pixelResources: colour.pixelResources,
  );
}

/// An agent's sets and bounds as made under [look], [textures] and [world],
/// and its draws as made under the rest (the lighting [lit] as packed).
final class _AgentMemo {
  _AgentMemo(
    this.look,
    this.textures,
    this.world,
    this.sets,
    this.hulls,
    this.setIndex,
    this.bounds,
    this.meshBounds, {
    this.inView = false,
    this.level = 0,
    this.q = 0,
    this.scene,
    this.exposure = 0,
    this.plane,
    this.size = (0, 0),
    Float32List? lit,
    this.draws,
  }) : lit = lit ?? Float32List(0);
  final AgentLook look;
  final TextureSwaps? textures;
  final Float32List world;
  final List<(String, TtMaterial, int, LookObject, _Prim)> sets;
  final List<(String, TtMaterial, _Prim, String)> hulls;
  final Map<String, int> setIndex;
  final Map<LookObject, (Vector3, double)> bounds;
  final Map<String, MeshBounds> meshBounds;
  final bool inView;

  /// Its stage duplicate level when its draws were made.
  final int level;
  final int q;
  final SceneLook? scene;
  final double exposure;
  final Vector4? plane;
  final (int, int) size;
  Float32List lit;
  final ({
    List<DrawPlan> out,
    List<(double, DrawPlan)> translucent,
    List<_GlowSet> glow,
    _ShadowAgent caster,
    List<_SetParams> params,
    // The render textures its draws sample.
    List<_RenderTexture> rtts,
  })?
  draws;
}

/// A set's MaterialParams as made: its constants block ([base]) and its
/// object's lighting, and the specular state they were made under.
typedef _SetParams = ({
  Float32List params,
  Float32List base,
  LookObject object,
  SpecParams spec,
  bool specOn,
  _SetState state,
});

/// A set's kept state in a view: its MaterialParams and S1Object bytes,
/// rewritten in place each frame and bound by their roles, and its draw
/// with what the draw was made from. A set's draw stays the same object
/// while those hold (the one builder's spec: S1's agent draws kept).
final class _SetState {
  // alloc-cold: once per set and view, its buffers and roles
  _SetState(String key, int floats)
    : params = Float32List(floats),
      paramsRole = FrameRole('S1 MaterialParams $key'),
      objectRole = FrameRole('S1 S1Object $key');
  final Float32List params;
  // alloc: once per set and view
  late final Uint8List paramsBytes = params.buffer.asUint8List();

  /// [params]' bits as words. The block's floats are always a whole number
  /// of vectors of four.
  // alloc: once per set and view
  late final Int64List paramsWords = params.buffer.asInt64List();

  /// [paramsWords] before this frame's first write.
  // alloc: once per set and view
  Int64List? lastWords;

  /// The frame of [lastWords].
  int writtenIn = -1;
  // alloc: once per set and view
  final object = Float32List(20);
  // alloc: once per set and view
  late final Uint8List objectBytes = object.buffer.asUint8List();
  final FrameRole paramsRole, objectRole;
  DrawPlan? draw;
  String? vs, ps;
  _Prim? prim;
  DrawState? drawState;
  List<double>? viewport;
  Uint8List? vertexKey, viewInfo;
  Map<String, TextureRef>? textures;
  Map<int, SamplerState>? samplers;
}
