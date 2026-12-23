part of 'mesh_draws.dart';

/// A texture a pass or the frame gives its draws as left unbound on
/// purpose: the form of their programs the runner draws does not read it
/// (a cascade row's start instance, cascade_passes.dart _cascadeRows; the
/// cascades in a frame without any, mesh_resources.dart).
const textureNotRead = (BufferTextureRef(BufferRef('')), null);

/// The draw of [d] in a material pass of [passType]: its program's shaders
/// with the blocks and textures they declare, from the frame (camera,
/// scene, light environment), the draw (object, instance, material,
/// lightmap) and [blocks] and [textures], which override, with [stencil]
/// and [stencilRef] its stencil test; null with a warning when the slice
/// has no program for it.
/// With a pass slot [keep] (the pass's slot for its draws of a batch), the
/// draw binds the frame's own blocks by role (FrameRole) and is kept: a
/// later frame's draw of the batch in the same slot from the same inputs
/// is the same object (mesh_draw_kept.dart). [needs]: only what the runner
/// makes ready ahead (its shaders, geometry and textures), no blocks.
DrawPlan? meshDrawPlan(
  BuildFrame f,
  MeshDraw d, {
  required int passType,
  int passBits = 0,
  Map<String, Uint8List> blocks = const {},
  Map<String, (TextureRef, SamplerState?)> textures = const {},
  DrawState? state,
  Stencil? stencil,
  int stencilRef = 0,
  List<double>? viewport,
  int instances = 1,
  BufferRef? indirect,
  Map<int, (BufferRef, int, String)> streams = const {},
  KeepSlot? keep,
  bool needs = false,
}) {
  final kept = keep == null ? null : d._batches.keptFor(keep);
  final had = kept?[d.batchIndex];
  // A kept draw whose agent's frame is last frame's (the same object) and
  // whose pass asks as before is this frame's draw: none of its inputs is
  // read again.
  if (had != null &&
      had.skinHolds(f, d) &&
      had.sameSwaps(d.agent.textures) &&
      had.passBits == passBits &&
      _frameHolds(had.agentFrame, had.objectVersion < 0, f, d) &&
      had.inputs.sameArgs(
        passType,
        blocks,
        textures,
        state,
        stencil,
        stencilRef,
        viewport,
        instances,
        indirect,
        streams,
      )) {
    return had.again(f, d);
  }
  final staticRequest = _staticRequest(f, d);
  final dynamicRequest = _dynamicRequest(f, d, passBits);
  final blendMode = d.passBlendMode;
  // A kept draw's program again without its lookups: the same requests
  // of the same batch under the same keys.
  final choice =
      had != null &&
          had.inputs.asks(d, passType, staticRequest, dynamicRequest, blendMode)
      ? had.inputs.choice
      : _program(
          f,
          d,
          passType >= glassPassType ? 0 : passType,
          staticRequest,
          dynamicRequest,
          blendMode,
        );
  final programKey = choice?.program?.key;
  if (programKey == null) {
    // A material without the pass draws nothing in it (the exe walks the
    // material's own passes [INF]: two of Rival Town's building and
    // terrain batches have no shadow map pass, and a mine light reaches
    // them); a pass the slice has no program for is a gap and says so.
    if (choice != null || passEffect(passType) == null) {
      f.context.warnings.add(
        '${d.label}: no program for pass $passType (${choice?.key})',
      );
    }
    return null;
  }
  final engine = meshEngineTextures(f);
  final cin = _rigShadow(f, d, passType, programKey);
  // The material's textures are the same in every pass and frame while the
  // agent's keys hold; an agent's texture swaps change them in between, so
  // a kept draw compares them.
  final swaps = d.agent.textures;
  final material = swaps == null
      ? d._agent.materialTextures[d.material] ??= _materialTextures(f, d)
      : d._agent.swappedTextures(swaps)[d.material] ??= _materialTextures(
          f,
          d,
          swaps,
        );
  // A kept draw made from the same inputs again: checked against them
  // without making a new set.
  if (had != null &&
      identical(had.inputs.choice, choice) &&
      had.skinHolds(f, d) &&
      had.inputs.matches(
        f,
        d,
        choice!,
        passType,
        blocks,
        textures,
        state,
        stencil,
        stencilRef,
        viewport,
        instances,
        indirect,
        streams,
        engine,
        cin,
        material,
        // By role, or no material block bound (a G-buffer draw's shaders
        // read none): the material's buffers changing leave it as it is
        // (perf: an animated beam's G-buffer draws were new each frame).
        materialByRole:
            had.roles &
                    (_materialBaseRole |
                        _materialMainRole |
                        _standardRole |
                        _libraryRole) !=
                0 ||
            had.roles & _bindsMaterial == 0,
      ) &&
      (had.objectVersion < 0 || had.objectVersion == drawObjectVersion(f, d))) {
    had.checked(f, d, passBits);
    return had.again(f, d);
  }
  final inputs = kept == null
      ? null
      : _DrawInputs(
          f,
          d,
          choice!,
          (staticRequest, dynamicRequest, blendMode),
          passType,
          blocks,
          textures,
          state,
          stencil,
          stencilRef,
          viewport,
          instances,
          indirect,
          streams,
          engine,
          cin,
          material,
        );
  final made = _newMeshDrawPlan(
    f,
    d,
    programKey,
    passType,
    blocks,
    textures,
    state,
    stencil,
    stencilRef,
    viewport,
    instances,
    indirect,
    streams,
    keep,
    needs,
    engine,
    cin,
    material,
    kept,
    inputs,
  );
  final k = kept?[d.batchIndex];
  if (k != null && identical(k.plan, made)) k.checked(f, d, passBits);
  return made;
}

/// The rig shadow that [d]'s draw in pass type [passType] with the program
/// key [key] binds (Sampler_sEVSMShadow1). It is its rig's map this frame.
/// A main pass key with CIN_LIGHTING without its rig drawn binds the
/// frame's first rig's map, as the shipped programs of those keys read
/// one. Null leaves the engine textures' zeros.
TextureRef? _rigShadow(BuildFrame f, MeshDraw d, int passType, ProgramKey key) {
  if (f.cinShadows[d.agent.name] case final own?) return own;
  if (passType != 0 || key.dynamicBits & cinLighting == 0) return null;
  return f.cinShadow;
}

/// [meshDrawPlan]'s draw made anew (no kept draw holds): apart, so the
/// kept draws' path makes none of its closures. Null with a warning for a
/// draw that no effect of the app draws.
DrawPlan? _newMeshDrawPlan(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key,
  int passType,
  Map<String, Uint8List> blocks,
  Map<String, (TextureRef, SamplerState?)> textures,
  DrawState? state,
  Stencil? stencil,
  int stencilRef,
  List<double>? viewport,
  int instances,
  BufferRef? indirect,
  Map<int, (BufferRef, int, String)> streams,
  KeepSlot? keep,
  bool needs,
  Map<String, (TextureRef, SamplerState?)> engine,
  TextureRef? cin,
  Map<String, (TextureRef, SamplerState?)> material,
  List<_Kept?>? kept,
  _DrawInputs? inputs,
) {
  final label = d.label;
  final warnings = f.context.warnings.length;
  final effect = passEffect(passType) ?? 0;
  final surfaces = passType == 0 ? surfaceValues(f, d) : null;
  final standsFor = surfaces == null ? null : _litForm(f, d)?.material;
  final formDraw = standsFor == null ? null : _formDraw(f, d, key, standsFor);
  // The material by which the draw binds its textures.
  final form = formDraw == null ? null : standsFor;
  // A pulled pass draws the effect's pulled form.
  final effectDraw = switch (passType) {
    0 when formDraw != null => formDraw,
    0 => _litDraw(
      f,
      d,
      key,
      _clusteredDraw(f, d, key) ?? _libraryEffectDraw(f, d, key),
    ),
    1 =>
      _depthDraw(f, d, key, preZ: true) ??
          _depthLibraryEffectDraw(f, d, key, 1),
    2 => shadowEffect(key, d.look) ?? _depthLibraryEffectDraw(f, d, key, 2),
    5 =>
      _depthDraw(f, d, key, preZ: false) ??
          _depthLibraryEffectDraw(f, d, key, 5),
    7 => _linearDepthDraw(f, d, key),
    glassPassType => glassEffect,
    panePassType => paneEffect,
    _ => null,
  };
  if (effectDraw == null) {
    final why = _refusal(f, d, key, passType);
    sliceProgramCensus?.call(passType, label, key, why);
    // alloc: a draw that no effect draws, which a kept frame does not make
    f.context.warnings.add('$label: no effect draws pass $passType ($why)');
    return null;
  }
  // A draw with the look's light writes the glow target for its glow and its
  // highlights.
  final glows = surfaces == null
      ? d.glows
      : effectDraw.program.pixel.startsWith(litPrograms) &&
                litDraws(key, form ?? d.look!, surfaces, d.passBlendMode) ||
            drawsWater(effectDraw.program.pixel) ||
            d.glows && surfaces.glows;
  // The alpha form and mesh_clustered read the standard block in place of
  // the exe's. mesh_clustered binds the material's textures by role, and a
  // library form with a custom surface by the surface's samplers with its
  // entry's rows as BufferMaterialMain.
  final library = effectDraw.library;
  final standard = effectDraw.roles || library != null;
  final roleInputs = !effectDraw.roles
      ? null
      : form == null
      ? _roleInputs(f, d)
      : _formInputs(d, form);
  final libraryInputs = library != null && !effectDraw.roles
      ? _libraryInputs(
          f,
          d,
          f.builder.assets.library!.entries[libraryEntryKey(d.look!)]!,
        )
      : null;
  final open =
      surfaces != null &&
      libraryInputs != null &&
      d.cinRig != null &&
      (f.builder.surfaceLight?.cells ?? 0) > 0;
  final lightVariant = (d.lightmap != null ? 1 : 2) | (open ? _openLamps : 0);
  // The frame's own blocks the draw binds by role, as _Kept.again binds
  // them again. The alpha form's vertex stage always binds the standard
  // block. The linear depth's effect binds a material input alone.
  var roles = !standard || !_bindsStandard(effectDraw)
      ? 0
      : keep != null && d._agent.animatedMaterials.contains(d.material)
      ? _standardRole
      : _bindsMaterial;
  var objectVersion = -1;
  Uint8List? block(String name) =>
      blocks[name] ??
      switch (name) {
        'BufferCamera' when keep != null => () {
          roles |= _cameraRole;
          return f.cameraRole();
        }(),
        'BufferCamera' => f.camera,
        'BufferScene' when keep != null => () {
          roles |= _sceneRole;
          return f.sceneRole();
        }(),
        'BufferScene' => f.scene,
        // An agent that moves binds it by role, so its kept draws stay kept
        // (a role, once taken, stays: its bytes are the block either way).
        // An agent not drawn before takes the role too, as its next frame
        // gives the block its last world.
        'BufferObject'
            when keep != null &&
                (f.memory.lastWorld(d.agent) == null || _objectMoved(f, d)) =>
          () {
            roles |= _objectRole;
            return _objectRoleOf(f, d);
          }(),
        'BufferObject' => () {
          final b = drawObjectBlock(f, d);
          objectVersion = drawObjectVersion(f, d);
          return b;
        }(),
        'BufferInstance' => drawInstanceBlock(f, d),
        // Per batch and place, kept: one object for every pass and frame.
        'BufferMeshBatch' =>
          (_meshBatchBlocks[d.batch] ??= {})[d.kindIndex] ??= bufferMeshBatch(
            _members(f.index, name),
            d.kindIndex,
            d.batch,
          ),
        'Probes' => BounceLight.role.block,
        'LookSky' => SkyPaint.role.block,
        'BufferCloud' => cloudBlock(
          f.builder.assets.library!.entries[libraryEntryKey(d.look!)]!,
        ),
        'BufferWater' => waterBlock(
          f.builder.assets.library!.entries[libraryEntryKey(d.look!)]!,
          surfaces!.water!,
        ),
        'BufferMaterialBase' when standard =>
          roles & _standardRole != 0
              ? _standardRoleOf(f, d)
              : drawStandard(f, d),
        'BufferMaterialMain' when library != null =>
          roles & _standardRole != 0
              // alloc: as the other roles' cases, on a draw's making
              ? () {
                  roles |= _libraryRole;
                  return _libraryRoleOf(f, d);
                }()
              : drawLibraryBlock(f, d),
        // A material whose values animate binds them by role, so its kept
        // draws stay kept while the blocks change.
        'BufferMaterialBase'
            when keep != null &&
                d._agent.animatedMaterials.contains(d.material) =>
          () {
            roles |= _materialBaseRole;
            return _materialRoleOf(f, d, main: false);
          }(),
        'BufferMaterialMain'
            when keep != null &&
                d._agent.animatedMaterials.contains(d.material) =>
          () {
            roles |= _materialMainRole;
            return _materialRoleOf(f, d, main: true);
          }(),
        'BufferMaterialBase' => () {
          roles |= _bindsMaterial;
          return drawMaterial(f, d).baseBytes;
        }(),
        'BufferMaterialMain' => () {
          roles |= _bindsMaterial;
          return drawMaterial(f, d).mainBytes;
        }(),
        'BufferLightCin' when d.cinRig != null && keep != null => () {
          roles |= _cinRole;
          return _cinRoleOf(f, d);
        }(),
        'BufferLightCin' when d.cinRig != null => _cinBlock(f, d),
        // A probe-lit agent's own ambient (mesh_draw_enlighten.dart).
        // alloc: as the other roles' cases, on a draw's making
        'BufferLightAmbient' when keep != null && _probeSH(f, d) != null => () {
          roles |= _probeRole;
          return _probeRoleOf(f, d, _probeSH(f, d)!);
        }(),
        'BufferLightAmbient' when _probeSH(f, d) != null => _probeAmbient(
          f,
          d,
          _probeSH(f, d)!,
        ),
        'BufferLightEnv' ||
        'BufferLightAmbient' ||
        'BufferLightEnvData_High' => switch (d.group) {
          final g? when keep != null => () {
            roles |= _lightRole | (open ? _openRole : 0);
            return drawLightRoles(f, g, lightVariant)[name];
          }(),
          final g? => drawLightBlocks(f, g, lightVariant)[name],
          // A draw without a light group gets no light environment from
          // the exe, which leaves the slot unbound; an unbound D3D11
          // constant buffer reads zeros. [formats/s2/lighting.md "Light
          // groups"] [INF]
          null => _unbound,
        },
        _ => null,
      };
  // The draw's textures by name, the first that has it: [textures], the
  // material's, the lightmap, the rig's shadow, the engine's, the default
  // of an empty material input.
  (TextureRef, SamplerState?)? available(String name) {
    if (textures[name] case final t?) return t;
    if (libraryInputs != null && name.startsWith(_materialInput)) {
      // alloc: a library input once per draw made anew
      final k = int.parse(name.substring(_materialInput.length));
      final input = k < libraryInputs.length ? libraryInputs[k] : null;
      if (input == null) return materialInputDefault(name);
      return material[input] ?? materialInputDefault(input);
    }
    if (roleInputs != null && name.startsWith(_materialInput)) {
      // The role is the name's last digit, 0 to 4.
      final role = name.codeUnitAt(name.length - 1) - 0x30;
      final input = role < roleInputs.length ? roleInputs[role] : null;
      if (input == null) return materialInputDefault(name);
      return material[input] ?? materialInputDefault(input);
    }
    if (material[name] case final t?) return t;
    if (name == 'Sampler_sLightMap0') {
      if (d.lightmapTexture case final lm?) return _file(f, lm, 1);
    }
    if (name == 'Sampler_sEnlightenMap') {
      // alloc: a record on a draw's making
      if (_enlighten(f, d) case final m?) return (m, enlightenSampler);
    }
    if (cin != null && name == 'Sampler_sEVSMShadow1') {
      return (cin, engine['Sampler_sEVSMShadow1']?.$2);
    }
    return engine[name] ?? bounceTexture(f, name) ?? materialInputDefault(name);
  }

  StageResources resources(String id, ShaderRecord shader) {
    final r = StageResources();
    for (final b in needs ? const <ShaderBlock>[] : shader.blocks) {
      var bytes = block(b.name);
      if (identical(bytes, _unbound)) {
        bytes = _zeros[b.rows] ??= Uint8List(16 * b.rows);
      }
      if (bytes == null) {
        f.context.warnings.add('$label $id: no ${b.name}');
      } else {
        r.blocks[b.name] = bytes;
      }
    }
    for (final (name, sampler) in textureBindings(shader)) {
      final t = available(name);
      // Left unbound on purpose, by the pass or the frame.
      if (t != null && identical(t.$1, textureNotRead.$1)) continue;
      if (t == null) {
        // A draw listed ahead has no pass yet to give it the pass's
        // textures (the cascades' start instances).
        if (!needs) f.context.warnings.add('$label $id: no texture $name');
        continue;
      }
      r.textures[name] = t.$1;
      if (sampler != null) {
        if (t.$2 case final smp?) r.samplers[sampler] = smp;
      }
    }
    return r;
  }

  // A skinned mesh draws from its CS_ApplySkinning output.
  var skinned = false;
  if (d.skinned && streams.isEmpty) {
    streams = skinnedStreams(f, d, effectDraw.vertex);
    skinned = true;
  }
  final mesh = DrawMeshGeometry(
    d.stem,
    d.batch.shadow ? 1 : 0,
    d.batch.startIndex,
    d.batch.numIndices,
    instances: instances,
    indirect: indirect,
    streams: streams,
  );
  final vertex = effectDraw.program.vertex;
  final pixel = effectDraw.pixel ? effectDraw.program.pixel : null;
  final plan = DrawPlan(
    label: label,
    vertex: vertex,
    pixel: pixel,
    constants: effectDraw.program.constants,
    geometry: mesh,
    state:
        state ??
        meshDrawState(
          effect,
          blendMode: d.blendMode,
          translucent: d.translucent,
          // The solid clouds of a look hide those behind them.
          blendDepthWrite:
              d.blendDepthWrite ||
              passType == 0 &&
                  surfaces?.sky == SkyPart.clouds &&
                  (f.builder.sky?.clouds ?? false),
          doubleSided: d.doubleSided,
          mirrored: d.mirrored,
          glows: glows,
          depthTest: d._agent.depthTest,
          stencil: stencil,
        ),
    viewport:
        viewport ??
        [0, 0, f.targetWidth.toDouble(), f.targetHeight.toDouble(), 0, 1],
    vertexResources: resources(vertex, effectDraw.vertex),
    pixelResources: pixel == null || effectDraw.pixelRecord == null
        ? StageResources()
        : resources(pixel, effectDraw.pixelRecord!),
    stencilRef: stencilRef,
  );
  // A draw that warned is kept with its warnings, which each frame that
  // takes it again reports again.
  if (kept != null) {
    final w = f.context.warnings;
    kept[d.batchIndex] = _Kept(
      plan,
      inputs!,
      objectVersion,
      roles,
      skinned,
      skinned ? skinnedBase(f, d) : -1,
      w.length == warnings ? const [] : w.sublist(warnings),
    );
  }
  return plan;
}

/// Whether a stage of [e] declares the standard block.
bool _bindsStandard(DepthEffect e) =>
    _declaresStandard(e.vertex) || _declaresStandard(e.pixelRecord);

bool _declaresStandard(ShaderRecord? r) {
  for (final b in r?.blocks ?? const <ShaderBlock>[]) {
    if (b.name == 'BufferMaterialBase') return true;
  }
  return false;
}
