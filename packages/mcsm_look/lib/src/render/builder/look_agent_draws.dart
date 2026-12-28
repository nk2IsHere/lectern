part of 'look_passes.dart';

/// The alpha list's order: the lower sort key first.
bool _alphaLess((double, DrawPlan) a, (double, DrawPlan) b) => a.$1 < b.$1;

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
  /// under its object's lighting in [solved].
  bool _specularHolds(
    List<_SetParams> params,
    KeptMap<LookObject, ObjectLighting> solved,
  ) {
    for (var i = 0; i < params.length; i++) {
      final x = params[i];
      if (specularOn(x.spec, solved[x.object]!) != x.specOn) return false;
    }
    return true;
  }

  /// [w]'s draws in the view, once every agent of the view is placed and
  /// lit ([_TtAgentWalk]).
  void _agentDraws(
    _AgentWalk w,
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
    final a = w.agent, look = w.look, memo = w.memo, kept = w.kept;
    final excluded = w.excluded;
    // An art render draws an agent without Render Color Write as depth
    // only. Play keeps drawing its colour.
    final colorWrite = look.renderColorWrite || !SliceIndex.artRender;
    final world = MirroredCamera.mirroredInto(a.world, _agentWorld);
    final scale = look.renderScaleValue;
    final objectMatrix = scale.x == 1 && scale.y == 1 && scale.z == 1
        ? world
        : world * Matrix4.diagonal3(scale);
    final still = w.still, posed = w.posed, moved = w.moved;
    final placed = w.placed, poseHeld = w.poseHeld, pose = w.pose;
    final sets = kept.sets;
    // The outline hulls (mesh, hull material, primitive, its set's key) and
    // the sets by `<mesh>|<material>`; the agent's mesh bounds by D3DMesh
    // name and its rig's inverse binds (the shadow casters' boxes).
    final hulls = kept.hulls, setIndex = kept.setIndex;
    final meshBounds = kept.meshBounds;
    final binds = kept.binds;
    // Each set's object of a skinned agent takes the skinned factors.
    final skinned = kept.rig != null;
    final bounds = w.bounds, boundRows = _rows.store.t.setBounds;
    final solved = w.solved, litHeld = w.litHeld;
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
    // "Exclude Agents"). The last answer holds while the camera, the
    // agent's bounds, look and pose hold.
    var inView = false;
    if (memo != null &&
        (still || placed) &&
        identical(memo.look, look) &&
        memo.viewStamp == _viewStamp &&
        memo.excluded == excluded &&
        (binds == null || poseHeld)) {
      inView = memo.lastInView;
    } else if (!excluded) {
      final sphere = _cullSphere;
      for (var b = 0; b < bounds.objects.length; b++) {
        final e = bounds.ids[b];
        final r = boundRows.radius(e);
        final grow = skinned ? 1.5 : 1.0;
        sphere
          ..center.setValues(
            boundRows.center(e, 0),
            boundRows.center(e, 1),
            -boundRows.center(e, 2),
          )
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
        inView = _scaledSetsInView(a, sets, scale, skinned, sphere);
      }
      // A skinned agent out of its bind-pose spheres is in the view when its
      // posed box is. A pose can carry a mesh far from its bind pose, and the
      // exe culls by the unposed box (formats/telltale/visual/shadows.md "The
      // view test is the unposed mesh box"). The port draws it.
      if (!inView && binds != null) {
        final box = _posedBoxOf(a, _casterMeshes(kept), binds);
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
    if (!inView && _sunlit == null && !_castsAny(look, kept)) {
      if (a.bones == null && !still) {
        // alloc: an agent whose sets changed
        final m = _AgentMemo(
          look,
          a.textures,
          Float32List.fromList(a.world),
          sets,
          hulls,
          setIndex,
          bounds,
          meshBounds,
        );
        _memos.set(a, 0, m);
        m.found(
          a,
          kept,
          _viewStamp,
          pose,
          out: excluded,
          inView: inView,
          unrest: w.unrest,
        );
      } else {
        memo?.found(
          a,
          kept,
          _viewStamp,
          pose,
          out: excluded,
          inView: inView,
          unrest: w.unrest,
        );
      }
      return;
    }
    // The agent's view depth for the alpha sort: its bounds' centre (the
    // look's agent mid point), along the camera's forward, over 0–200.
    final toMid = _toMid;
    if (bounds.objects.isEmpty) {
      toMid.setValues(a.position[0], a.position[1], -a.position[2]);
    } else {
      final e = bounds.ids[0];
      toMid.setValues(
        boundRows.center(e, 0),
        boundRows.center(e, 1),
        -boundRows.center(e, 2),
      );
    }
    final depth = (toMid..sub(camera.position))
        .dot(camera.forward)
        .clamp(0.0, 200.0);
    final q = ((1 - depth * 0.005) * 4095).floor();
    // The lighting decides whether last frame's draws hold: the memo's kept
    // sets hold the lighting objects of this frame, or their [LitHeld] rows
    // hold the objects' [Lit] rows bit for bit.
    final sameLit =
        memo != null && (litHeld || _litRowsHeld(bounds, memo.stamp));
    memo?.found(
      a,
      kept,
      _viewStamp,
      pose,
      out: excluded,
      inView: inView,
      unrest: w.unrest,
    );
    // Equal lighting from other objects makes them the kept ones.
    if (sameLit && !litHeld) _holdLit(bounds, solved, memo.stamp, copy: false);
    // Each of still, posed and moved holds only with a memo.
    final d = still || posed || (moved && _TtAgentKeep._rigid(memo!.draws))
        ? memo!.draws
        : null;
    // Draws made in view serve the agent out of the view too.
    if (d != null &&
        (memo!.inView || !inView) &&
        memo.level == level &&
        identical(memo.scene, frame.scene) &&
        memo.exposure == exposure &&
        memo.plane == plane &&
        memo.size.$1 == width &&
        memo.size.$2 == height &&
        (sameLit || _specularHolds(d.params, solved))) {
      _keptDraws(
        w,
        a,
        look,
        frame,
        memo,
        d,
        kept,
        still: still,
        posed: posed,
        moved: moved,
        inView: inView,
        sameLit: sameLit,
        q: q,
        world: world,
        objectMatrix: objectMatrix,
        scale: scale,
        info: info,
        exposure: exposure,
        plane: plane,
        camera: camera,
        out: out,
        translucent: translucent,
        shadowAgents: shadowAgents,
        glowSets: glowSets,
      );
      return;
    }
    final out0 = out.length, tr0 = translucent.length, gl0 = glowSets.length;
    final paramsOf = <_SetParams>[];
    final rtts = <_RenderTexture>[];
    final caster = _ShadowAgent(look, null, {
      for (final (_, tt, _, _, _) in sets) look.groupFor(tt.diffuseTexture),
    });
    caster
      ..inView = inView
      ..take(w);
    _wantCorners(a, scale, _casterMeshes(kept), binds, caster);
    // Each translucent draw's set, -1 for a set's depth before it.
    final translucentSubs = <int>[];
    // The alpha sort key of set [sub]: Render Layer, then the agent's view
    // depth, then the set.
    double orderOf(int sub) =>
        look.renderLayer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
    for (final (sub, (mesh, tt, mode, o, prim)) in sets.indexed) {
      final shippedKind = ttDrawBlend(tt, mode, look);
      final diffuse = _diffuseOf(a, look, tt);
      // A set that shows the view of a camera keeps its shipped form. A look
      // would light that view a second time and put a pane in front of what
      // is behind it.
      final rtt = _renderTextureOf(a.name, look, tt);
      final over = rtt == null ? _overOf(diffuse, shippedKind, tt) : null;
      final kind = over != null
          ? DrawBlend.blend
          : rtt == null && _isSolid(diffuse, shippedKind, tt, look)
          ? DrawBlend.opaque
          : shippedKind;
      // Out of the view only an opaque set that casts reaches a map, and a pane
      // that colours the sunlight.
      final pane = over == _Over.glass && _isPane(diffuse, prim.palette);
      final casts =
          pane ||
          kind == DrawBlend.opaque &&
              (tt.flags & 0x100 != 0 || _sunlit != null);
      if (!inView && !casts) continue;
      final part = _skyPartOf(diffuse, kind, mesh);
      // Its depth alone would keep the dome out of its place.
      if (part == SkyPart.disc && _discGone) continue;
      final cloud =
          rtt == null && (part == SkyPart.none || part == SkyPart.clouds)
          ? _cloudLayerOf(mesh, diffuse, kind, frame.slice.fixes)
          : null;
      final skinned = prim.palette != null;
      final thin =
          frame.slice.fixes &&
              drawBlendOf(mode) == DrawBlend.blend &&
              !skinned &&
              sets.length == 1
          ? _thinSide(diffuse, prim, meshBounds)
          : -1;
      final (shippedVs, shippedPs) = LookPasses._programs(kind, skinned);
      final vs = thin >= 0 && kind == DrawBlend.blend
          ? LookPrograms.thinBox
          : shippedVs;
      final lit =
          kind == DrawBlend.opaque && rtt == null && _drawsSunlit(diffuse);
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
          had.textureEpoch == look.textureEpoch &&
          identical(had.scene, frame.scene) &&
          had.exposure == exposure &&
          had.specOn == specOn &&
          had.mode == mode &&
          had.plane == plane &&
          had.surfaces == _sunlitState.surfaces) {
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
        _putSurface(base, diffuse, mesh, over);
        if (thin >= 0) base[_thinSideAt + thin] = 1;
        _constants[(a.name, mesh)] = (
          look: look,
          textureEpoch: look.textureEpoch,
          scene: frame.scene,
          exposure: exposure,
          specOn: specOn,
          mode: mode,
          plane: plane.clone(),
          base: base,
          surfaces: _sunlitState.surfaces,
        );
      }
      final ps = cloud != null
          ? LookPrograms.softCloud(look: part == SkyPart.clouds)
          : part != SkyPart.none
          ? LookPrograms.sky
          : lit
          ? _sunlit!.programOf(base)
          : over != null
          ? LookPrograms.over(over.index)
          : shippedPs;
      // The set's kept state in this view (_SetState): its MaterialParams
      // and S1Object bytes rewritten in place and bound by role, so its
      // draw stays the same object while only they change.
      final st = _setState(a.name, mesh, base.length);
      final params = st.params;
      _putParams(st, base, bounds.idOf(o));
      if (part == SkyPart.dome) _noteDome(params);
      giveRole(_frameBlocks, st.paramsRole, st.paramsBytes);
      paramsOf.add((
        params: params,
        base: base,
        object: o,
        spec: spec,
        specOn: specOn,
        state: st,
        tt: tt,
        castsOut: casts,
      ));
      // The layers over the dome have the same sky as the dome behind them. Their
      // light counts alone.
      if (part == SkyPart.halo ||
          part == SkyPart.dome && kind != DrawBlend.opaque) {
        st.prim = prim;
        continue;
      }
      // A shown instance with a Render Camera samples its camera's picture
      // this frame (look_render_textures.dart).
      if (inView && rtt != null) {
        rtts.add(rtt);
        _wantRenderTexture(rtt);
      }
      // The vertex stage's own block: S1Object (a palette set's own
      // placement), or the skinned stage's joints.
      final palette = prim.palette;
      final Uint8List vertexKey;
      final Uint8List? object;
      if (palette == null) {
        if (tt.localTransform case final lt?) {
          LookPasses._objectBlockInto(
            st.object,
            _paletteSet(lt, world, scale, a.name, frame, camera),
          );
          giveRole(_frameBlocks, st.objectRole, st.objectBytes);
          object = st.objectRole.block;
        } else {
          object = _agentObject(a, objectMatrix, still: false);
        }
        vertexKey = info;
      } else {
        object = null;
        vertexKey = _skinnedJoints(a, scale, palette, prim.inverseBinds);
        // Its FrameInfo role, bound this frame whether its draw is kept or
        // made.
        _skinnedInfoOf(camera);
      }
      final shaft = frame.slice.fixes && _TtShafts._isShaft(diffuse, kind);
      final shippedState = _stateOf(
        prim.doubleSided,
        look.renderDepthTest,
        kind == DrawBlend.opaque ||
            // The solid clouds of a look hide those behind them.
            (kind == DrawBlend.blend &&
                (look.blendDepthWrite || part == SkyPart.clouds)),
        kind,
        colorWrite,
      );
      final drawState = shaft ? _shaftState(shippedState) : shippedState;
      final shipped = _texturesOf(tt, rtt?.texture ?? diffuse);
      final textures = lit
          ? _sunlitTextures(shipped)
          : over == _Over.glass
          ? _glassTextures(shipped)
          : over != null
          ? _overTextures(shipped)
          : cloud != null
          ? _cloudTexturesOf(shipped, cloud)
          : shipped;
      final own = prefs.smoothFar
          ? _farSamplers[tt] ??= _setSamplers(tt)
          : _samplers[tt] ??= _setSamplers(tt);
      final samplers = lit
          ? _sunlitSamplers(own)
          : over != null
          ? _overSamplers(own)
          : cloud != null
          ? _cloudSamplersOf(own)
          : own;
      final DrawPlan draw;
      final keptDraw = st.draw;
      if (keptDraw != null &&
          st.vs == vs &&
          st.ps == ps &&
          identical(st.prim, prim) &&
          identical(st.drawState, drawState) &&
          identical(st.viewport, _viewport) &&
          identical(st.vertexKey, vertexKey) &&
          identical(st.objectKey, object) &&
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
          object,
          vertexKey,
          viewInfo,
          textures,
          samplers,
          skinnedInfo: palette == null ? null : _skinnedInfoOf(camera),
          sunlit: lit || over != null ? _sunlit : null,
          over: over != null,
          sky: part != SkyPart.none ? SkyPaint.role.block : null,
          stencil: shaft ? _shaftNumber(a.name, mesh) : 0,
          cloud: cloud == null
              ? null
              : _cloudSetOf(
                  a.name,
                  mesh,
                  cloud,
                  palette == null ? null : vertexKey,
                ),
        );
        st
          ..vs = vs
          ..ps = ps
          ..prim = prim
          ..drawState = drawState
          ..viewport = _viewport
          ..vertexKey = vertexKey
          ..objectKey = object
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
        if (inView && lit && _mirrorsOver(diffuse, params)) {
          _over.mirrors[plan.$1] = shipped;
        }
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
      } else if (pane && !inView) {
        _addPane(caster, look, tt, prim, plan.$1, params);
      } else if (inView) {
        if (pane) _addPane(caster, look, tt, prim, plan.$1, params);
        _noteSolid(plan.$1, over, tt.alphaMode, base[_opacityAt]);
        translucent.add((orderOf(sub), plan.$1));
        translucentSubs.add(sub);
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
          translucentSubs.add(-1);
        }
      }
    }
    // The draws of the sets stand for the next frames, the hulls' made
    // again each frame.
    final setOut = out.sublist(out0);
    final setTranslucent = translucent.sublist(tr0);
    final setGlow = glowSets.sublist(gl0);
    final casterSets = caster.sets.length;
    if (inView) {
      _hullDraws(
        a,
        look,
        frame,
        hulls,
        setIndex,
        paramsOf,
        world: world,
        objectMatrix: objectMatrix,
        scale: scale,
        info: info,
        exposure: exposure,
        plane: plane,
        camera: camera,
        q: q,
        out: out,
        translucent: translucent,
        caster: caster,
        glowSets: glowSets,
      );
    }
    if (caster.sets.isNotEmpty || caster.panes.isNotEmpty) {
      shadowAgents.add(caster);
    }
    final made = _AgentMemo(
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
      draws: (
        out: setOut,
        translucent: setTranslucent,
        translucentSubs: translucentSubs,
        glow: setGlow,
        caster: caster,
        casterSets: casterSets,
        params: paramsOf,
        rtts: rtts,
      ),
    );
    _memos.set(a, 0, made);
    // Held lighting stays in place. Other lighting is copied.
    _holdLit(bounds, solved, made.stamp, copy: !litHeld);
    made.found(
      a,
      kept,
      _viewStamp,
      pose,
      out: excluded,
      inView: inView,
      unrest: w.unrest,
    );
  }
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

  /// [a]'s S1Object role in this view, which every set of [a] without a
  /// placement of its own binds. Its block is written from [objectMatrix]
  /// once a frame. A [still] agent's block holds last frame's bytes.
  Uint8List _agentObject(
    SceneAgent a,
    Matrix4 objectMatrix, {
    required bool still,
  }) {
    // alloc: once per view
    final byAgent = _agentObjects[_view] ??= HashMap();
    final o = byAgent[a.name] ?? _newAgentObject(byAgent, a.name);
    final frame = _slots.frame;
    if (o.frame != frame) {
      o.frame = frame;
      if (still) {
        _slots.markSteady(o.bytes);
      } else {
        LookPasses._objectBlockInto(o.object, objectMatrix);
      }
      giveRole(_frameBlocks, o.role, o.bytes);
    }
    return o.role.block;
  }

  // alloc-cold: once per agent and view
  _AgentObject _newAgentObject(
    HashMap<String, _AgentObject> byAgent,
    String agent,
  ) => byAgent[agent] = _AgentObject('$_view $agent');

  // alloc-cold: once per material.
  /// A set's samplers: its diffuse map's address modes, the lightmap's
  /// clamp and the point samplers of its other maps.
  Map<int, SamplerState> _setSamplers(TtMaterial tt) => {
    0: _diffuseSampler(tt),
    1: const SamplerState(
      mipLinear: false,
      address: ['clamp', 'clamp', 'clamp'],
    ),
    2: _pointSampler(tt.emissive),
    3: _pointSampler(tt.environment ?? tt.normalMap ?? tt.detail),
    4: const SamplerState(),
  };

  // alloc-cold: once per material.
  SamplerState _diffuseSampler(TtMaterial tt) {
    final shipped = SamplerState(
      minLinear: false,
      magLinear: false,
      mipLinear: false,
      address: [
        tt.diffuseClampU ? 'clamp' : 'wrap',
        tt.diffuseClampV ? 'clamp' : 'wrap',
        'wrap',
      ],
    );
    final file = tt.diffuseFile;
    return prefs.smoothFar && file != null
        ? farSampler(file.substring(file.lastIndexOf('/') + 1), shipped)
        : shipped;
  }

  // alloc-cold: a set whose draw changed.
  /// A set's draw over its kept state's roles. [object] is the unskinned
  /// stage's S1Object role and [vertexKey] the unskinned stage's FrameInfo or
  /// the skinned stage's JointInfo role.
  DrawPlan _setDraw(
    String agent,
    String mesh,
    String vs,
    String? ps,
    _Prim prim,
    DrawState drawState,
    _SetState st,
    Uint8List? object,
    Uint8List vertexKey,
    Uint8List viewInfo,
    Map<String, TextureRef> textures,
    Map<int, SamplerState> samplers, {
    Uint8List? skinnedInfo,
    _Sunlit? sunlit,
    bool over = false,
    Uint8List? sky,
    _CloudSet? cloud,
    int stencil = 0,
  }) {
    final draw = DrawPlan(
      label: '$agent/$mesh',
      vertex: vs,
      pixel: ps,
      geometry: DrawMeshGeometry(mesh, 0, 0, prim.indices),
      state: drawState,
      stencilRef: stencil,
      viewport: _viewport,
      vertexResources: StageResources(
        blocks: skinnedInfo == null
            ? {
                'S1Object': object!,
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
        blocks: {
          'ViewInfo': viewInfo,
          'MaterialParams': st.paramsRole.block,
          'Sunlit': ?sunlit?.role.block,
          'Lamps': ?sunlit?.lamps.role.block,
          if (!over && sunlit?.light.around != null)
            'Probes': BounceLight.role.block,
          if (over) 'SunlitView': _OverState.role.block,
          'LookSky': ?sky,
          'CloudSlab': ?cloud?.role.block,
        },
        textures: textures,
        samplers: samplers,
      ),
    );
    if (cloud != null) _clouds.sets[draw] = cloud;
    return draw;
  }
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
