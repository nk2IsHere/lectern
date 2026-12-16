part of 'look_passes.dart';

/// An agent's draws as last made, given again while its look, textures,
/// sets and the frame's inputs hold. Its palette sets are placed again each
/// frame and its outline hulls' draws made again.
extension _TtAgentKeep on LookPasses {
  /// Whether [draws] are kept draws whose sets all draw unskinned.
  static bool _rigid(_KeptDraws? draws) {
    if (draws == null) return false;
    for (var i = 0; i < draws.params.length; i++) {
      if (draws.params[i].state.prim!.palette != null) return false;
    }
    return true;
  }

  /// Adds [d], the kept draws of [a], to the frame. Draws made in view give
  /// an agent out of the view the sets that an out-of-view make reaches, the
  /// opaque sets that cast. [sameLit] is true when the lighting packed in
  /// [lit] is the one that the sets' blocks hold. Each frame the palette
  /// sets are placed again and the hulls' draws made again ([_hullDraws]).
  void _keptDraws(
    SceneAgent a,
    AgentLook look,
    LookFrame frame,
    _AgentMemo memo,
    _KeptDraws d,
    _AgentSets kept, {
    required bool still,
    required bool posed,
    required bool moved,
    required bool inView,
    required bool sameLit,
    required Float32List lit,
    required int litCount,
    required int q,
    required Matrix4 world,
    required Matrix4 objectMatrix,
    required Vector3 scale,
    required Uint8List info,
    required double exposure,
    required Vector4 plane,
    required MirroredCamera camera,
    required List<DrawPlan> out,
    required List<(double, DrawPlan)> translucent,
    required List<_ShadowAgent> shadowAgents,
    required List<_GlowSet> glowSets,
  }) {
    final lighting = _agentLighting;
    // The lighting moved alone. Each set's block takes its constants and
    // the new lighting again in place, out of the view the blocks of the sets
    // that it draws. The next frame in view writes them all.
    if (!sameLit) {
      for (final x in d.params) {
        if (inView || x.castsOut) {
          _putParams(x.state, x.base, lighting[x.object]!);
        }
      }
      if (inView) {
        memo
          ..lit = _litInto(memo.lit, lit, litCount)
          ..litFrom.clear()
          ..litFrom.addAll(_agentLits);
      } else {
        memo
          ..lit = _noLit
          ..litFrom.clear();
      }
    }
    // A posed agent's caster box first, as a new caster reads the pose
    // before its sets' joints. A light's maps take only an agent that a
    // light casts.
    if ((posed || moved) && _castsAny(look, kept)) {
      d.caster.corners = _agentCorners(
        a,
        frame,
        scale,
        kept,
        kept.binds,
        d.caster.corners,
      );
    }
    // The kept draws bind their blocks by role: this frame's bytes, in the
    // order of the sets as a new draw binds them.
    for (final x in d.params) {
      if (!inView && !x.castsOut) continue;
      final st = x.state;
      _frameBlocks[st.paramsRole.block] = st.paramsBytes;
      if (sameLit) {
        // The shadow members as a new block has them, before the shadow pass
        // writes this frame's. A set that stopped receiving, or is out of the
        // view, holds none of an earlier frame's.
        if (_shadowMembersMade(st.params, x.base)) {
          _steadyCandidate(st.params, st.paramsBytes);
        } else {
          // The constants and the lighting hold last frame's bits. The
          // shadow members alone go back to the constants' values.
          _putShadowBase(st, x.base);
        }
      }
      final prim = st.prim!;
      if (x.tt.localTransform case final lt?) {
        // A palette set's placement, its camera's for a camera-facing one.
        LookPasses._objectBlockInto(
          st.object,
          LookPasses._paletteSet(lt, world, scale, a.name, frame, camera),
        );
        _frameBlocks[st.objectRole.block] = st.objectBytes;
      } else if (prim.palette case final palette?) {
        _skinnedJoints(a, scale, palette, prim.inverseBinds);
        _skinnedInfoOf(camera);
      } else {
        // A still agent's object block holds last frame's bytes. A posed
        // agent's unskinned set and a moved agent's sets follow its world.
        _agentObject(a, objectMatrix, still: still);
      }
    }
    final caster = d.caster..sets.length = d.casterSets;
    if (inView) {
      for (var i = 0; i < d.rtts.length; i++) {
        _wantRenderTexture(d.rtts[i]);
      }
      if (memo.q != q) {
        // The view depth moved: the translucent draws' sort keys again, as
        // orderOf makes them.
        for (var i = 0; i < d.translucent.length; i++) {
          final sub = d.translucentSubs[i];
          final key =
              look.renderLayer +
              0.4 * (q * 1024 + math.min(sub < 0 ? 0 : sub, 1023)) / 4194304;
          d.translucent[i] = (sub < 0 ? key - 2e-9 : key, d.translucent[i].$2);
        }
        memo.q = q;
      }
      out.addAll(d.out);
      translucent.addAll(d.translucent);
      glowSets.addAll(d.glow);
      _hullDraws(
        a,
        look,
        frame,
        memo.hulls,
        memo.setIndex,
        d.params,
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
    caster.inView = inView;
    if (caster.sets.isNotEmpty) shadowAgents.add(caster);
    // Its sets and bounds now hold for this place.
    if (moved) memo.world.setAll(0, a.world);
  }

  /// Adds the outline hulls of [a]'s sets in view, as the look draws them
  /// after the sets. An opaque hull goes into [out], [caster] and
  /// [glowSets], a blended one under its set into [translucent]. [sets] are
  /// the agent's sets in the order of [setIndex], each with its draw.
  void _hullDraws(
    SceneAgent a,
    AgentLook look,
    LookFrame frame,
    List<(String, TtMaterial, _Prim, String)> hulls,
    Map<String, int> setIndex,
    List<_SetParams> sets, {
    required Matrix4 world,
    required Matrix4 objectMatrix,
    required Vector3 scale,
    required Uint8List info,
    required double exposure,
    required Vector4 plane,
    required MirroredCamera camera,
    required int q,
    required List<DrawPlan> out,
    required List<(double, DrawPlan)> translucent,
    required _ShadowAgent caster,
    required List<_GlowSet> glowSets,
  }) {
    if (hulls.isEmpty) return;
    // An outline hull's vertex stage (its own params bytes): S1Object (a
    // palette set's own placement) or the skinned stage's joints.
    // alloc: a frame's hulls of an agent with toon outlines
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
                null => _agentObject(a, objectMatrix, still: false),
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
    for (final (mesh, tt, prim, key) in hulls) {
      if (!outlineDrawn(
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
        set: readsAlpha && si != null ? sets[si].state.draw : null,
        frame: frame,
        exposure: exposure,
        plane: plane,
        camera: camera,
      );
      if (tt.blend) {
        // Under its set: in Main_Alpha the hulls draw before their sets.
        final sub = math.min(si ?? 0, 1023);
        translucent.add((
          look.renderLayer + 0.4 * (q * 1024 + sub) / 4194304 - 1e-9,
          d,
        ));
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
  }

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

  /// The agent memos of [frame] in the view being built.
  AgentMemo _agentMemosOf(LookFrame frame) {
    // alloc: once per view and frame
    final byFrame = _agentMemos[_view] ??= HashMap.identity();
    // alloc: once per view and frame
    return byFrame[frame] ??= AgentMemo();
  }

  /// Returns true when a light that casts takes [look]'s agent. One of the
  /// groups of its sets [kept] is then among the light's groups
  /// ([castsFor]).
  bool _castsAny(AgentLook look, _AgentSets kept) {
    if (_castLights.isEmpty) return false;
    var groups = kept.castGroups;
    if (groups == null || !identical(kept.castGroupsLook, look)) {
      groups = kept.castGroups = _castGroupsOf(look, kept.sets);
      kept.castGroupsLook = look;
    }
    for (var i = 0; i < _castLights.length; i++) {
      if (castsFor(look, _castLights[i], groups)) return true;
    }
    return false;
  }

  // alloc-cold: an agent's sets or look made again
  /// The light groups of the diffuse textures of [sets] under [look].
  static Set<String> _castGroupsOf(
    AgentLook look,
    List<(String, TtMaterial, int, LookObject, _Prim)> sets,
  ) => {for (final s in sets) look.groupFor(s.$2.diffuseTexture)};

  /// Whether [kept] holds the first [n] floats of [now], bit for bit.
  static bool _sameLit(Float32List kept, Float32List now, int n) {
    if (kept.length != n) return false;
    for (var i = 0; i < n; i++) {
      final x = kept[i], y = now[i];
      if (x != y || x.isNegative != y.isNegative) return false;
    }
    return true;
  }

  /// Whether the shadow members of the set block [params] hold the values
  /// of its constants [base], bit for bit.
  static bool _shadowMembersMade(Float32List params, Float32List base) {
    const from = _TtShadowPlan._shadow * 4, to = from + 16;
    for (var i = from; i < to; i++) {
      final x = params[i], y = base[i];
      if (x != y || x.isNegative != y.isNegative) return false;
    }
    return true;
  }

  /// An empty lighting, which no agent's lighting is the same as.
  static final _noLit = Float32List(0);

  // alloc-cold: lighting that moved, kept with its draws.
  static Float32List _litCopy(Float32List lit, int n) =>
      Float32List.fromList(Float32List.sublistView(lit, 0, n));

  /// The first [n] floats of [lit] in [kept] when it has their length, else
  /// in a copy of their own.
  static Float32List _litInto(Float32List kept, Float32List lit, int n) {
    if (kept.length != n || identical(kept, _noLit)) return _litCopy(lit, n);
    return kept..setRange(0, n, lit);
  }
}
