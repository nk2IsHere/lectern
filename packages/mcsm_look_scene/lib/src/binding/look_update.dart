part of 'look_binding.dart';

extension LookBindingUpdate on LookBinding {
  void update({
    required String? activeCamera,
    required double dt,
    Camera? camera,
  }) {
    final sw = Stopwatch()..start();
    var mark = 0;
    final laps = List<int>.filled(4, 0);
    void lap(int i) {
      final now = sw.elapsedMicroseconds;
      timing[i] += now - mark;
      laps[i] += now - mark;
      mark = now;
    }

    timedFrames++;
    _preDone = true;
    _activeCamera = activeCamera;
    frame.refresh();
    _placePaletteSets(camera);
    // The alpha sort key (0x67a990: layer, then depth quantized to 12 bits,
    // then the set's sub field; ascending, back to front): a blended node's
    // renderOrder is its layer plus that fraction, so flutter_scene's own
    // depth only breaks exact ties. The depth is the render object's (the
    // per-view entry +0x6c), one per agent: every set of the agent shares
    // it, so its blended sets keep their set order (0x6a4704 passes the set
    // index + 2 as sub). +0x6c is the view depth, −(view matrix column 2 ·
    // the point) (0x6ac44c–0x6ac48b, the view matrix from 0x5f6fe0), not
    // the distance: here of the centre of the agent's nodes' bounds
    // (INFERRED: the point), quantized over 0–200 units. With the distance,
    // the dialog's timer masks (x ±5.5, z 0.07 toward the camera) sorted
    // before the fourth choice button and cut it (run 20261022-111436 dump
    // 4). Per node, a split mesh's sets (obj_blockSlime's outer and inner
    // cubes) could swap order whenever the camera crossed a quantization
    // step between their two centres.
    final eye = camera?.position;
    final forward = camera?.forward;
    final layered = _order.layered, layerKept = _order.kept;
    for (final MapEntry(key: agent, value: nodes) in layered.entries) {
      final look = frame.agent(agent);
      final layer = look.renderLayer.toDouble();
      // While the layer, the nodes and their sort keys stay, the nodes off
      // the alpha path keep the layer they were given and only the blended
      // ones (their depth follows the camera) are ordered again (perf: an
      // Expando lookup per node per frame).
      final kept = layerKept[agent];
      if (kept != null &&
          kept.version == _sortKeyVersion &&
          kept.layer == layer &&
          kept.count == nodes.length) {
        if (kept.blended.isEmpty) continue;
        final d = eye == null
            ? 0.0
            : _agentDepthKept(agent, nodes, eye, forward!);
        final q = ((1 - d * 0.005) * 4095).floor();
        for (final (n, sub) in kept.blended) {
          final order =
              layer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
          if (n.renderOrder != order) n.renderOrder = order;
        }
        continue;
      }
      final blended = <(Node, int)>[];
      double? agentDepth;
      for (final n in nodes) {
        var order = layer;
        if (_sortKey[n] case (final sub, true, _)) {
          blended.add((n, sub));
          final d = agentDepth ??= eye == null
              ? 0.0
              : _agentDepthKept(agent, nodes, eye, forward!);
          final q = ((1 - d * 0.005) * 4095).floor();
          order = layer + 0.4 * (q * 1024 + math.min(sub, 1023)) / 4194304;
        }
        if (n.renderOrder != order) n.renderOrder = order;
      }
      layerKept[agent] = (
        version: _sortKeyVersion,
        layer: layer,
        count: nodes.length,
        blended: blended,
      );
    }
    lap(0);
    final cam = activeCamera == null
        ? null
        : _nodes[activeCamera.toLowerCase()];
    if (cam != null) {
      double readNum(String key, double d) =>
          switch (frame.valueOf(activeCamera!, key)) {
            final num n => n.toDouble(),
            _ => d,
          };
      _exposure = libm.dpow(2, readNum('Exposure', 0).toDouble());
      // The active camera pushes its FX Color into the scene's override
      // slot (0x5f3990).
      cameraFx = CameraFxColor.read(frame.valueOf, activeCamera!);
    }
    for (final l in frame.lights) {
      final n = _nodes[l.name.toLowerCase()];
      if (n == null) continue;
      final t = telltaleTransform(n.globalTransform);
      l
        ..position = t.position
        ..rotation = t.rotation
        ..direction = exeRotate(t.rotation, Vector3(0, 0, 1));
    }
    // FX Color's plane (scene keys or the camera's override) and the post
    // pass follow the frame's keys (chores fade them: duskToNight).
    final plane = colorPlaneNow = colorPlane(frame.scene, camera: cameraFx);
    final post = postColorFor(frame.scene);
    // Depth of field: the render camera's keys when it has DOF on, else the
    // scene's FX DOF keys (0x659a28, 0x66e176).
    final d = dof;
    if (d != null) {
      final sc = frame.scene;
      d.set(
        dofFor(
          afterEffects: sc.afterEffectsEnabled,
          camera: activeCamera == null
              ? null
              : DofKeys.camera(frame.valueOf, activeCamera),
          scene: sc.dof,
          vignetteMax: sc.dofVignetteMax,
          clipFar: switch (activeCamera == null
              ? null
              : frame.valueOf(activeCamera, 'Clip Plane - Far')) {
            final num n => n.toDouble(),
            _ => 600,
          },
          width: _screenWidth.round(),
          height: _screenHeight.round(),
        ),
      );
    }
    // The frame's light state is final: unchanged objects reuse their
    // lighting (perf spec R3 A2).
    frame.beginSolve();
    // The frame-wide material inputs (scene fog, exposure): when they equal
    // the last update's, an object whose agent look is the same instance has
    // the same inputs as then (an AgentLook is immutable and re-read only
    // when the agent's properties move; its draws' keys come from it), so
    // its list isn't rebuilt.
    final sc0 = frame.scene;
    final frameInputs = <Object?>[
      sc0.fogEnabled,
      sc0.fogNear,
      sc0.fogFar,
      sc0.fogColor,
      _exposure,
    ];
    final frameSame = _LookConstants._sameInputs(_frameInputs, frameInputs);
    _frameInputs = frameInputs;
    // The FX Color plane is one scene-wide constant (BufferScene's
    // sColorPlaneColor) that only `color_plane` reads: chores fade it every
    // frame (magnusCourtyard's camera pulses its opacity), so a change of it
    // alone rewrites that constant and rebuilds nothing.
    final planeSame = _lastPlane == plane;
    if (!planeSame) _lastPlane.setFrom(plane);
    _rebuilt = 0;
    lap(1);
    final boundFrame = ++_boundFrame;
    var skipped = 0;
    for (final o in _objects) {
      if (_unchanged(o, frameSame, planeSame)) {
        skipped++;
        continue;
      }
      _updateObject(o, boundFrame, frameSame, planeSame, plane, lap);
      _recordInputs(o);
    }
    _updateGlow();
    // The glow combine hands FX_PostColor its unclamped colour when both
    // run (S1's RGBM target holds up to 16; PostColor saturates last), so a
    // vignette over a bloomed highlight starts above 1: the display steps go
    // float for the frame (flutter_scene P43). Only where this binding's
    // glow and PostColor share a scene.
    final g = glow;
    final s = g?.scene;
    final shared = s != null && identical(s, _postScene);
    final carry = post != null && g != null && g.enabled && shared;
    if (g != null) g.carryHdr = carry;
    if (shared) {
      s.displayStepFormat = carry ? fgpu.PixelFormat.r16g16b16a16Float : null;
    }
    postColor
      ?..quantise = carry
      ..set(post);
    _updateOutlines(camera);
    if (onLap case final f?) {
      for (var i = 0; i < 4; i++) {
        f(LookBinding._lapNames[i], laps[i] / 1000);
      }
      // Diagnostics (perf): objects whose material inputs changed, and
      // whether the frame-wide ones did.
      f('count.look.rebuilt', _rebuilt.toDouble());
      f('count.look.skipped', skipped.toDouble());
      f('count.look.agentsReread', frame.agentsDropped.toDouble());
      if (!frameSame) f('count.look.frameChanged', 1);
    }
  }

  /// Whether nothing [_updateObject] reads for [o] moved since it last ran
  /// for it: the frame-wide inputs and FX plane, the scene look, the agent
  /// look (and its sets' UV keys), the texture overrides, its lighting
  /// version (LookFrame.lightingVersion), no variant waiting, and the world transforms of every node
  /// its group's sphere and LightEnv point come from. Then it would write
  /// nothing: most objects are static between camera cuts (perf).
  bool _unchanged(_Object o, bool frameSame, bool planeSame) {
    final last = o.last;
    if (last == null || !frameSame || !planeSame) return false;
    final look = frame.agent(o.look.agent);
    if (!identical(look, last.look) ||
        !identical(o.inputsLook, look) ||
        o.inputsDraws != o.draws.length ||
        !identical(frame.scene, last.scene) ||
        last.textures != _textureVersion) {
      return false;
    }
    for (final d in o.draws) {
      if (d.variantLoaded ||
          d.uvEpoch != look.textureTransformEpochOf(d.tt.diffuseTexture) ||
          d.instanceEpoch != look.textureInstanceEpochOf(d.tt.diffuseTexture) ||
          d.emissiveEpoch != look.textureInstanceEpochOf(d.emissiveFile)) {
        return false;
      }
    }
    final v = last.versions;
    final draws = o.bound.draws;
    if (v.length != draws.length + 1) return false;
    for (var i = 0; i < draws.length; i++) {
      // ignore: invalid_use_of_internal_member
      if (draws[i].node.worldTransformVersion != v[i]) return false;
    }
    final env = o.lightEnvNode ?? o.agentNode;
    // ignore: invalid_use_of_internal_member
    if ((env?.worldTransformVersion ?? -1) != v[draws.length]) return false;
    // Last: the sphere is the one its last update placed (the transforms
    // didn't move), which the lights' reach is taken against.
    return last.group == frame.lightingVersion(o.look);
  }

  void _recordInputs(_Object o) {
    final draws = o.bound.draws;
    final last = o.last ??= _ObjectInputs();
    final v = last.versions.length == draws.length + 1
        ? last.versions
        : last.versions = Int64List(draws.length + 1);
    for (var i = 0; i < draws.length; i++) {
      // ignore: invalid_use_of_internal_member
      v[i] = draws[i].node.worldTransformVersion;
    }
    final env = o.lightEnvNode ?? o.agentNode;
    // ignore: invalid_use_of_internal_member
    v[draws.length] = env?.worldTransformVersion ?? -1;
    last
      ..look = frame.agent(o.look.agent)
      ..scene = frame.scene
      ..textures = _textureVersion
      ..group = frame.lightingVersion(o.look);
  }

  /// Before the look's first [update] (a preloaded scene not shown yet):
  /// spends up to [budget] of that update's per-object work (lighting and
  /// material constants, read from the frame as it is now), so the first
  /// shown frame applies only what changed since (perf: a new host's first
  /// update wrote every constant of every draw, 90 ms at the recap's
  /// switches). Returns whether it is done; a later [update] makes it so.
  /// Frame-wide inputs (fog, exposure, the FX Color plane) changing between
  /// two calls redo the objects done so far.
  bool preApply(Duration budget) {
    if (_preDone) return true;
    final sw = Stopwatch()..start();
    // The looks and lights are read once, at the first slice: a re-read in
    // every slice cost tens of ms in one frame (a hidden host's agents keep
    // moving; the recap). What later slices compute from them is a cache
    // the first update re-checks (it refreshes, and an object it skips must
    // match its record, which a slice doesn't leave).
    if (_preCursor == 0) frame.refresh();
    for (final l in frame.lights) {
      final n = _nodes[l.name.toLowerCase()];
      if (n == null) continue;
      final t = telltaleTransform(n.globalTransform);
      l
        ..position = t.position
        ..rotation = t.rotation
        ..direction = exeRotate(t.rotation, Vector3(0, 0, 1));
    }
    final plane = colorPlaneNow = colorPlane(frame.scene, camera: cameraFx);
    frame.beginSolve();
    final sc0 = frame.scene;
    final frameInputs = <Object?>[
      sc0.fogEnabled,
      sc0.fogNear,
      sc0.fogFar,
      sc0.fogColor,
      _exposure,
    ];
    final frameSame = _LookConstants._sameInputs(_frameInputs, frameInputs);
    _frameInputs = frameInputs;
    final planeSame = _lastPlane == plane;
    if (!planeSame) _lastPlane.setFrom(plane);
    if ((!frameSame || !planeSame) && _preCursor > 0) {
      // The objects done so far took the old frame-wide inputs: redone.
      for (var i = 0; i < _preCursor; i++) {
        _objects[i]
          ..inputs = null
          ..last = null;
      }
      _preCursor = 0;
    }
    final boundFrame = ++_boundFrame;
    while (_preCursor < _objects.length && sw.elapsed < budget) {
      // Done ahead with this moment's inputs: the first update redoes it
      // rather than skip it against an older record.
      final o = _objects[_preCursor++]..last = null;
      _updateObject(o, boundFrame, frameSame, planeSame, plane, null);
    }
    return _preDone = _preCursor == _objects.length;
  }

  /// One object's lighting and material constants for this frame (the body
  /// of [update]'s loop, also run by [preApply]).
  void _updateObject(
    _Object o,
    int boundFrame,
    bool frameSame,
    bool planeSame,
    Vector4 plane,
    void Function(int i)? lap,
  ) {
    _bound(o, boundFrame);
    // The LightEnv point (Telltale frame) only where the solve samples
    // the probes; it reads no point otherwise.
    final env = o.lightEnvNode ?? o.agentNode;
    final p =
        env == null ||
            frame.probes == null ||
            !frame.scene.lightEnvEnabled ||
            !frame.agent(o.look.agent).lightEnv
        ? null
        : mirrorTransform(env.globalTransform).getTranslation();
    final lighting = frame.solve(o.look, lightEnvPoint: p);
    final id = o.id;
    final last = o.packed;
    // Reused lighting packs to the same constants: nothing to write.
    final reuse = o.look.reused && last != null;
    // Only what changed reaches the materials (most objects are static
    // between camera cuts; each write costs CPU time per draw). The
    // object's map is packed once, then rewritten in place: no per-frame
    // maps that outlive the frame.
    final changed = _changed..clear();
    final Map<String, Vector4> packed;
    if (reuse) {
      packed = last;
    } else if (last == null) {
      packed = o.packed = packLighting(lighting);
      changed.addAll(packed.keys);
    } else {
      packed = last;
      final now = packLightingInto(_scratch, lighting);
      for (final k in lightingKeys) {
        final v = now[k]!;
        final was = last[k]!;
        if (was != v) {
          changed.add(k);
          was.setFrom(v);
        }
      }
    }
    _packed[id] = packed;
    lap?.call(2);
    // The material constants follow the agent's and the scene's keys each
    // frame (chores key fog, colours, constant alpha: 3e review I1); they
    // are rebuilt only when one of their inputs changed.
    final look = frame.agent(o.look.agent);
    final sc = frame.scene;
    final bool rebuild;
    // A texture instance's keys read again for the same look (their epoch
    // moved: the Wither cube's Glow Intensity pulse) go through the inputs
    // as a new look's would.
    var instancesRead = false;
    for (final d in o.draws) {
      d.readKeys(look);
      if (d.instanceRead) {
        d.instanceRead = false;
        instancesRead = true;
      }
    }
    if (frameSame &&
        o.inputs != null &&
        identical(o.inputsLook, look) &&
        o.inputsDraws == o.draws.length &&
        !instancesRead) {
      rebuild = false;
    } else {
      final inputs = [
        sc.fogEnabled,
        sc.fogNear,
        sc.fogFar,
        sc.fogColor,
        look.fogOverride,
        look.fogMeshEnabled,
        look.fogMeshNear,
        look.fogMeshFar,
        look.fogMeshColor,
        look.diffuseColor,
        look.emissionColor,
        look.alphaRef,
        look.vertexAlpha,
        look.specularColor,
        look.specularIntensity,
        _exposure,
        look.renderFxColorEnabled,
        look.renderColorCorrection,
        // Chores key the diffuse texture's Light Color Diffuse (the heart
        // outline's hit flash). Its Move/Scale keys (fx_blockBreak's crack,
        // the burning trees' fire flipbooks every frame) feed `uv_xform`
        // alone: written below without a rebuild.
        for (final d in o.draws) d.tintKeys,
        // The texture instance's draw keys and the alpha mode they give.
        for (final d in o.draws) d.instanceKeys,
        for (final d in o.draws) d.emissiveKey,
        // The detail map's Alpha (the enchanted items' glow chores).
        for (final d in o.draws) d.detailAlpha,
        look.alphaForced,
        look.alphaPath,
        look.blendDepthWrite,
        look.render3DAlpha,
      ];
      rebuild = !_LookConstants._sameInputs(o.inputs, inputs);
      if (rebuild) _rebuilt++;
      o
        ..inputs = inputs
        ..inputsLook = look
        ..inputsDraws = o.draws.length;
    }
    for (final d in o.draws) {
      if (rebuild) {
        // The alpha path follows the instance's Alpha Mode and forced
        // alpha; a set that starts to glow joins the glow draws.
        d.mode = _LookConstants._modeOf(d.tt, look);
        _useVariant(o, d, look, d.mode);
        _usePreDepth(d, look);
        if (!d.inGlow && glow != null && _LookLayers._glows(d, look)) {
          d.inGlow = true;
          _glowDraws.add((o.look.agent, d));
        }
      } else if (d.variantLoaded) {
        // A variant that finished loading since.
        d.variantLoaded = false;
        _useVariant(o, d, look, d.mode);
        _usePreDepth(d, look);
      }
      for (final k in changed) {
        d.material.parameters.setVec4(k, packed[k]!);
      }
      final keysRead = d.keysRead;
      d.keysRead = false;
      if (rebuild) {
        d.spec = _LookConstants._spec(d.tt, look);
      } else {
        // As materialParams writes them: the texture's UV keys (new only
        // when the keys were re-read), and the plane unless the agent
        // opts out.
        if (keysRead) {
          final uv = d.statics['uv_xform'];
          if (uv != null && uv != d.uvKeys) {
            uv.setFrom(d.uvKeys);
            d.material.parameters.setVec4('uv_xform', uv);
          }
          final rot = d.statics['uv_rot'];
          if (rot != null && rot != d.uvRot) {
            rot.setFrom(d.uvRot);
            d.material.parameters.setVec4('uv_rot', rot);
          }
          if (d.tt.detail != null) _writeDetail(d);
        }
        if (!planeSame) {
          final want = look.renderFxColorEnabled ? plane : LookBinding._zero4;
          final was = d.statics['color_plane'];
          if (was != null && was != want) {
            was.setFrom(want);
            d.material.parameters.setVec4('color_plane', was);
          }
        }
      }
      // `<diffuse stem> - Visible` (0x6a1ed4: the mesh pass skips the set).
      d.prim?.visible = !d.textureHidden && d.visibleKey;
      if (d.preDepthPrim case final p?) {
        p.visible = d.preDepthWanted && d.prim!.visible;
        if (d.preDepthWanted && keysRead) {
          final uv = d.statics['uv_xform'];
          if (uv != null) {
            (p.material as PreprocessedMaterial).parameters.setVec4(
              'uv_xform',
              uv,
            );
          }
        }
      }
      // `<stem> - Texture` (0x6a4790): chores swap the texture.
      _showTexture(d, d.lookTexture ?? d.overrideTexture);
      // VAR_SPECULAR_LIGHT follows this frame's slots (S2 §2).
      final specOn = specularOn(d.spec, lighting);
      if (!rebuild && specOn == d.specOn) continue;
      d.specOn = specOn;
      final c = _LookConstants._constantsFor(
        d.tt,
        look,
        sc,
        _exposure,
        d.spec,
        specOn,
        plane,
        mode: d.mode,
        instance: d.instanceKeys,
        emissiveKey: d.emissiveKey,
      );
      for (final MapEntry(:key, :value) in c.entries) {
        if (d.statics[key] != value) {
          d.material.parameters.setVec4(key, value);
        }
      }
      d.statics = c;
    }
    lap?.call(3);
  }

  /// [d]'s detail matrix as `detail_xform` and the xy of `detail_move`
  /// (DETAIL_TEXTURE), when they moved.
  void _writeDetail(_Draw d) {
    final x = d.statics['detail_xform'], mv = d.statics['detail_move'];
    if (x == null || mv == null) return;
    final m = d.detailMatrix.m, t = d.detailMatrix.t;
    if (x != m) {
      x.setFrom(m);
      d.material.parameters.setVec4('detail_xform', x);
    }
    if (mv.x != t.x || mv.y != t.y) {
      mv
        ..x = t.x
        ..y = t.y;
      d.material.parameters.setVec4('detail_move', mv);
    }
  }

  /// Each hull's draw condition, BufferOutline, fog/exposure/alpha-test
  /// constants and the render camera for this frame (REPORT-outline §2.2–2.4).
  void _updateOutlines(Camera? camera) {
    var drawn = 0;
    for (final o in _outlines) {
      final look = frame.agent(o.agent);
      final on = outlineDrawn(
        o.tt.flags,
        colorWrite: look.renderColorWrite,
        toonOutline: look.toonOutline,
      );
      if (on) drawn++;
      final shown = on && camera is PerspectiveCamera;
      o.prim.visible = shown;
      if (!identical(o.bufferLook, look) || o.bufferShown != shown) {
        o
          ..bufferLook = look
          ..bufferShown = shown;
        setOutlineBuffer(
          o.material,
          outlineBuffer(
            o.tt.outline,
            override: look.overrideToonOutlineColor,
            color: look.toonOutlineColor,
          ),
          drawn: shown,
          alphaTest: o.tt.alphaTest,
        );
      }
      if (!shown) continue;
      setOutlineCamera(o.material, camera, _aspect);
      // The set's texture matrix (its Move/Scale/Rotate keys move it
      // without a constants rebuild).
      if (o.set case final d?) {
        if (d.statics['uv_xform'] case final uv? when uv != o.uvXform) {
          o.uvXform.setFrom(uv);
          o.material.parameters.setVec4('uv_xform', o.uvXform);
        }
        if (d.statics['uv_rot'] case final rot? when rot != o.uvRot) {
          o.uvRot.setFrom(rot);
          o.material.parameters.setVec4('uv_rot', o.uvRot);
        }
      }
      final plane = colorPlaneNow;
      // The alpha mode comes from the texture instance's keys, which can
      // move under the same look (LookFrame.refresh).
      final instance = look.textureInstanceEpochOf(o.tt.diffuseTexture);
      if (identical(o.constantsLook, look) &&
          o.constantsInstance == instance &&
          identical(o.constantsScene, frame.scene) &&
          o.constantsExposure == _exposure &&
          o.constantsPlane == plane) {
        continue;
      }
      o
        ..constantsLook = look
        ..constantsInstance = instance
        ..constantsScene = frame.scene
        ..constantsExposure = _exposure
        ..constantsPlane.setFrom(plane);
      final c = _LookConstants._materialConstants(
        o.tt,
        look,
        frame.scene,
        _exposure,
        plane,
      );
      // The hull takes the mesh draw's variant mask (REPORT-outline §2.2),
      // VAR_COLOR_CORRECTION included.
      for (final k in const [
        'lm',
        'misc',
        'fog_color',
        'fog_params',
        'color_plane',
      ]) {
        o.material.parameters.setVec4(k, c[k]!);
      }
    }
    outlineDraws = drawn;
  }

  /// The glow pass's g per material (mGlowIntensity or the texture
  /// instance's Glow Intensity, × sVertexAlpha, REPORT-glow §2.1) and its
  /// gate (§3.1, §3.6) for this frame. Sets on the alpha path draw the mask
  /// too (the Glow pass takes every glow draw, 0x6a3f2c: no translucency
  /// test), through SceneGlow's VAR_ALPHA variant (× tex.a) for modes with
  /// VAR_ALPHA.
  void _updateGlow() {
    final g = glow;
    if (g == null) return;
    final sc = frame.scene;
    final visible = <double>[];
    for (final (agent, d) in _glowDraws) {
      // A set hidden by its texture's Visible key doesn't glow either
      // (INFERRED: the glow pass's handling of +0x24 is untraced).
      var shown = d.prim?.visible ?? true;
      for (Node? n = d.node; n != null; n = n.parent) {
        if (!n.visible) shown = false;
      }
      final look = frame.agent(agent);
      d.readKeys(look);
      final v = shown ? d.glow(look) : 0.0;
      g.glow[d.material] = v;
      visible.add(v);
      final opaque = _LookLayers._isOpaqueAsset(d.asset);
      // ps 3949–3951: + emissive.r · I/2 (vertex alpha scales only the
      // constant term), × the alpha-test factor or tex.a.
      final em = d.emissiveMap;
      // An alpha-tested opaque set glows only where its texture passes the
      // test (SceneGlow's ALPHA_TEST variant); the plain mask covered the
      // whole set, a box of glow round Ep104's beacon fire
      // (fx_fireBlockFlames, run 20261025-082517 dump 11).
      if (em != null || !opaque || modeAlphaTests(d.mode)) {
        final scale = em != null && shown
            ? LookBinding.emissiveIntensity * d.emissiveKey / 2
            : 0.0;
        g.emissive[d.material] = GlowMaskEmissive(
          emissive: em,
          diffuse: d.diffuseMap,
          constant: v,
          emissiveScale: scale,
          alphaTest: opaque
              ? modeAlphaTests(d.mode)
              : modeAlphaTests(d.mode) && !modeHasVarAlpha(d.mode),
          variableAlpha: modeHasVarAlpha(d.mode) && !opaque,
          uvXform: d.uvKeys,
          diffuseSampler: d.diffuseSampler,
        );
        if (scale > 0) visible.add(1);
      }
    }
    g
      ..bloomThreshold = sc.bloomThreshold
      ..bloomIntensity = sc.bloomIntensity
      ..enabled = glowEnabled(
        sc.afterEffectsEnabled,
        visible,
        bloomIntensity: sc.bloomIntensity,
      );
  }

  /// The object's bounding sphere this frame (Telltale frame): its light
  /// group state's sphere ([_GroupBound]), the sets' mBoundingSpheres merged
  /// in set order (0x69d9c0 → 0x69bf00 → 0x999ff0). Each set's centre is
  /// placed by its node (the agent's transform; the exe merges in mesh space
  /// and places the merged centre, the same under a rigid transform); radii
  /// are not scaled (0x688350 scales only by its 1.0/1.1 factor).
  void _bound(_Object o, int frame) {
    final b = o.bound;
    if (b.frame != frame) {
      b.frame = frame;
      final c = b.center..setZero();
      var r = 0.0;
      final v = b._c;
      for (final d in b.draws) {
        final s = d.tt.sphereCenter;
        v.setValues(s.x, s.y, -s.z);
        d.node.globalTransform.transform3(v);
        v.setValues(v.x, v.y, -v.z);
        r = mergeSphere(c, r, v, d.tt.sphereRadius);
      }
      // 1.1f (0xc4b194) for a render object with a skinned mesh, else 1.0.
      b.radius = b.deformable ? _f32(_f32(r) * _f32(1.1)) : r;
    }
    if (o.draws.isEmpty) return;
    // A fresh center each frame: the look keeps the last one to compare.
    o.look
      ..center = b.center.clone()
      ..radius = b.radius;
  }
}
