part of 'mesh_draws.dart';

/// The draw of [d] in a material pass of [passType]: its program's shaders
/// with the blocks and textures they declare, from the frame (camera,
/// scene, light environment), the draw (object, instance, material,
/// lightmap) and [blocks] and [textures], which override, with [stencil]
/// and [stencilRef] its stencil test; null with a warning when the slice
/// has no program for it.
/// With a pass slot [keep] (the pass's name for its draws of a batch), the
/// draw binds the frame's own blocks by role (S2FrameRole) and is kept: a
/// later frame's draw of the batch in the same slot from the same inputs
/// is the same object (mesh_draw_kept.dart). [needs]: only what the runner
/// makes ready ahead (its shaders, geometry and textures), no blocks.
S2DrawPlan? s2MeshDrawPlan(
  S2Frame f,
  S2MeshDraw d, {
  required int passType,
  int passBits = 0,
  Map<String, Uint8List> blocks = const {},
  Map<String, (S2TextureRef, S2SamplerState?)> textures = const {},
  S2DrawState? state,
  S2Stencil? stencil,
  int stencilRef = 0,
  List<double>? viewport,
  int instances = 1,
  S2BufferRef? indirect,
  Map<int, (S2BufferRef, int, String)> streams = const {},
  String? keep,
  bool needs = false,
}) {
  final (staticRequest, dynamicRequest, blendMode) = _requests(f, d, passBits);
  final kept = keep == null
      ? null
      : d._batches.kept[keep] ??= List.filled(d.mesh.batches.length, null);
  final had = kept?[d.batchIndex];
  // A kept draw whose agent's frame is last frame's (the same object) and
  // whose pass asks as before is this frame's draw: none of its inputs is
  // read again.
  if (had != null &&
      d.agent.textures == null &&
      had.passBits == passBits &&
      had.agentFrame != null &&
      identical(had.agentFrame, _agentFrame(f, d)) &&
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
  // A kept draw's program again without its lookups: the same requests
  // of the same batch under the same keys.
  final choice =
      had != null &&
          had.inputs.asks(d, passType, staticRequest, dynamicRequest, blendMode)
      ? had.inputs.choice
      : _program(f, d, passType, staticRequest, dynamicRequest, blendMode);
  final pass = choice?.program?.passes.first;
  if (pass == null || pass.vertex == null) {
    f.context.warnings.add(
      '${d.label}: no program for pass $passType (${choice?.key})',
    );
    return null;
  }
  final engine = s2MeshEngineTextures(f);
  final cin = f.cinShadows[d.agent.name];
  // The material's textures are the same in every pass and frame while the
  // agent's keys hold; an agent's texture swaps change them in between, so
  // a kept draw compares them.
  final swaps = d.agent.textures;
  final material = swaps == null
      ? d._agent.materialTextures[d.material] ??= _materialTextures(f, d)
      : _materialTextures(f, d, swaps);
  // A kept draw made from the same inputs again: checked against them
  // without making a new set.
  if (had != null &&
      identical(had.inputs.choice, choice) &&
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
      ) &&
      (had.object == null || identical(had.object, s2DrawObjectBlock(f, d)))) {
    had
      ..agentFrame = swaps == null ? _agentFrame(f, d) : null
      ..passBits = passBits;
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
    pass,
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
  if (k != null && identical(k.plan, made)) {
    k
      ..agentFrame = swaps == null ? _agentFrame(f, d) : null
      ..passBits = passBits;
  }
  return made;
}

/// [s2MeshDrawPlan]'s draw made anew (no kept draw holds): apart, so the
/// kept draws' path makes none of its closures.
S2DrawPlan _newMeshDrawPlan(
  S2Frame f,
  S2MeshDraw d,
  S2ProgramPass pass,
  int passType,
  Map<String, Uint8List> blocks,
  Map<String, (S2TextureRef, S2SamplerState?)> textures,
  S2DrawState? state,
  S2Stencil? stencil,
  int stencilRef,
  List<double>? viewport,
  int instances,
  S2BufferRef? indirect,
  Map<int, (S2BufferRef, int, String)> streams,
  String? keep,
  bool needs,
  Map<String, (S2TextureRef, S2SamplerState?)> engine,
  S2TextureRef? cin,
  Map<String, (S2TextureRef, S2SamplerState?)> material,
  List<_Kept?>? kept,
  _DrawInputs? inputs,
) {
  final label = d.label;
  final warnings = f.context.warnings.length;
  final effect = s2PassEffect(passType)!;
  final glows = d.slot.glows;
  final lightVariant = d.lightmap != null ? 1 : 2;
  // The frame's own blocks the draw binds by role, as _Kept.again binds
  // them again.
  var roles = 0;
  Uint8List? object;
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
        'BufferObject' when keep != null && _objectMoved(f, d) => () {
          roles |= _objectRole;
          return _objectRoleOf(f, d);
        }(),
        'BufferObject' => object = s2DrawObjectBlock(f, d),
        'BufferInstance' => s2DrawInstanceBlock(f, d),
        // Per batch and place, kept: one object for every pass and frame.
        'BufferMeshBatch' =>
          (_meshBatchBlocks[d.batch] ??= {})[d.kindIndex] ??= s2BufferMeshBatch(
            _members(f.index, name),
            d.kindIndex,
            d.batch,
          ),
        'BufferMaterialBase' => s2DrawMaterial(f, d).baseBytes,
        'BufferMaterialMain' => s2DrawMaterial(f, d).mainBytes,
        'BufferLightCin' when d.cinRig != null && keep != null => () {
          roles |= _cinRole;
          return _cinRoleOf(f, d);
        }(),
        'BufferLightCin' when d.cinRig != null => _cinBlock(f, d),
        'BufferLightEnv' ||
        'BufferLightAmbient' ||
        'BufferLightEnvData_High' => switch (d.group) {
          final g? when keep != null => () {
            roles |= _lightRole;
            return s2DrawLightRoles(f, g, lightVariant)[name];
          }(),
          final g? => s2DrawLightBlocks(f, g, lightVariant)[name],
          // A draw without a light group gets no light environment from
          // the exe, which leaves the slot unbound; an unbound D3D11
          // constant buffer reads zeros. [formats/s2/lighting.md "Light
          // groups"] [INF]
          null => _unbound,
        },
        _ => null,
      };
  // The draw's textures by name, the first that has it: [textures], the
  // material's, the lightmap, the rig's shadow, the engine's.
  (S2TextureRef, S2SamplerState?)? available(String name) {
    if (textures[name] case final t?) return t;
    if (material[name] case final t?) return t;
    if (name == 'Sampler_sLightMap0') {
      if (d.lightmapTexture case final lm?) return _file(f, lm, 1);
    }
    if (cin != null && name == 'Sampler_sEVSMShadow1') {
      return (cin, engine['Sampler_sEVSMShadow1']?.$2);
    }
    return engine[name];
  }

  S2Resources resources(String id) {
    final shader = f.index.shaders[id];
    final r = S2Resources();
    if (shader == null) return r;
    for (final b in needs ? const <S2Block>[] : shader.blocks) {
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
    for (final (name, sampler) in s2TextureBindings(shader)) {
      final t = available(name);
      if (t == null) {
        f.context.warnings.add('$label $id: no texture $name');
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
    if (f.index.shaders[pass.vertex!] case final vs?) {
      streams = s2SkinnedStreams(f, d, vs);
      skinned = true;
    }
  }
  final mesh = S2MeshGeometry(
    d.stem,
    d.batch.shadow ? 1 : 0,
    d.batch.startIndex,
    d.batch.numIndices,
    instances: instances,
    indirect: indirect,
    streams: streams,
  );
  final plan = S2DrawPlan(
    label: label,
    vertex: pass.vertex!,
    pixel: pass.pixel,
    geometry: mesh,
    state:
        state ??
        s2MeshDrawState(
          effect,
          blendMode: d.blendMode,
          translucent: d.translucent,
          doubleSided: d.doubleSided,
          mirrored: d.mirrored,
          glows: glows,
          depthTest: d._agent.depthTest,
          stencil: stencil,
        ),
    viewport:
        viewport ??
        [0, 0, f.context.width.toDouble(), f.context.height.toDouble(), 0, 1],
    vertexResources: resources(pass.vertex!),
    pixelResources: pass.pixel == null ? S2Resources() : resources(pass.pixel!),
    stencilRef: stencilRef,
  );
  // A draw that warned is made again each frame, so its warnings are.
  if (kept != null && f.context.warnings.length == warnings) {
    kept[d.batchIndex] = _Kept(plan, inputs!, object, roles, skinned);
  }
  return plan;
}
