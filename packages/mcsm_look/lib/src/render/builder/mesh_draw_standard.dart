part of 'mesh_draws.dart';

/// The draw of [d] by a depth effect for the slice's program [key] with its
/// pass [pass], a G-buffer or with [preZ] a pre-Z program: the plain form
/// where the program reads no value of the material, the alpha form for a
/// standard material whose base texture is the input that the program
/// tests, else null for the slice's program.
DepthEffect? _depthDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key,
  ProgramPass pass, {
  required bool preZ,
}) {
  final plain = preZ
      ? preZEffect(f.index, key, pass)
      : gBufferEffect(f.index, key, pass);
  if (plain != null) return plain;
  final look = d.look;
  // A transform that an agent moves is in the standard block where the
  // description gives its runtime names. An empty base reads the same
  // black at any coordinates.
  if (look == null ||
      !gBufferAlphaMaterial(look) ||
      d.material.runtimeTransforms &&
          look.base?.moved == null &&
          !look.emptyBase) {
    return null;
  }
  final input = preZ
      ? preZAlphaInput(f.index, key, pass)
      : gBufferAlphaInput(f.index, key, pass);
  if (input < 0) return null;
  final file = drawMaterial(f, d).textures[input];
  final base = look.base;
  if (base == null ? file != null : file == null || _stem(file) != base.stem) {
    return null;
  }
  return preZ ? preZAlphaEffect(key, input) : gBufferAlphaEffect(key, input);
}

/// The draw of [d]'s main pass by mesh_clustered for the slice's program
/// [key], or null for the slice's program: a material that the effect
/// draws, whose UV transforms that agents move are in the description,
/// and whose texture fields' textures are among its inputs.
DepthEffect? _clusteredDraw(BuildFrame f, MeshDraw d, ProgramKey key) {
  final look = d.look;
  if (look == null || !clusteredMaterial(look)) return null;
  final fields = [look.base, look.normal, look.specular, look.emissive];
  if (d.material.runtimeTransforms && fields.every((t) => t?.moved == null)) {
    return null;
  }
  final effect = clusteredEffect(key, look, d.mesh);
  if (effect == null) return null;
  final inputs = _roleInputs(f, d);
  final textures = [...fields, look.environment?.texture];
  for (var role = 0; role < clusteredRoles; role++) {
    if (textures[role] != null && inputs[role] == null) return null;
  }
  return effect;
}

/// The material input of each role of mesh_clustered for [d], by name, or
/// null for a role that the material lacks: the first input that holds the
/// field's texture.
// alloc-cold: once per draw made.
List<String?> _roleInputs(BuildFrame f, MeshDraw d) {
  final look = d.look!;
  final files = drawMaterial(f, d).textures;
  final fields = [
    look.base,
    look.normal,
    look.specular,
    look.emissive,
    look.environment?.texture,
  ];
  final inputs = files.keys.toList()..sort();
  String? inputOf(TextureField t) {
    for (final i in inputs) {
      final file = files[i];
      if (file != null && _stem(file) == t.stem) return '$_materialInput$i';
    }
    return null;
  }

  return [for (final t in fields) t == null ? null : inputOf(t)];
}

const _materialInput = 'Sampler_sMaterialInput';

/// The standard block of [d]'s material (standard_block.dart), kept with
/// the agent's keys as its buffers are. Its values function runs over the
/// agent's values of the members that have a runtime name and the
/// material's own values of the others.
Uint8List drawStandard(BuildFrame f, MeshDraw d) {
  // The buffers first: a new material's reads start with them.
  drawMaterial(f, d);
  return d._agent.standards[d.material] ??= _newStandard(f, d._agent, d);
}

// alloc-cold: once per material's values made.
Uint8List _newStandard(BuildFrame f, _AgentKeys k, MeshDraw d) {
  final look = d.look!;
  final reads = k.materialReads[d.material] ??= <String, Object?>{};
  Object? read(String key) {
    final v = k._read(key);
    if (!reads.containsKey(key)) reads[key] = snapRead(v);
    return v;
  }

  k._values++;
  try {
    final moved = _moved(look, read);
    final uri = look.values;
    final fn = uri == null ? null : f.builder.assets.valuesProgram(uri);
    final draw = clusteredDrawBits(look, d.passBlendMode);
    if (fn == null) return standardBlock(look, moved: moved, draw: draw);
    final values = standardValues(
      look,
      fn.run,
      agent: (member) => switch (look.runtimeOf(member)) {
        final rt? => keyFloats(read(rt), fn.members[member] ?? 4),
        null => null,
      },
      time: keyFloat(read, 'Render Material Time', 0),
    );
    return standardBlock(look, values: values, moved: moved, draw: draw);
  } finally {
    k._values--;
  }
}

/// The transforms of [look]'s texture fields that agents move, in the
/// standard block's order of fields, over the agent's values that [read]
/// gives. Null for a material without one.
// alloc-cold: once per material's values made.
List<Float32List?>? _moved(LookMaterial look, Object? Function(String) read) {
  final fields = [look.base, look.normal, look.specular, look.emissive];
  if (fields.every((t) => t?.moved == null)) return null;
  return [
    for (final t in fields)
      switch (t?.moved) {
        final m? => movedTransform(
          m,
          (rt) => switch (read(rt)) {
            final num v => v.toDouble(),
            _ => null,
          },
        ),
        null => null,
      },
  ];
}

/// [drawStandard] by role (`BufferMaterialStandard <agent> <material>`), for
/// the kept draws of a material whose values animate.
Uint8List _standardRoleOf(BuildFrame f, MeshDraw d) {
  // alloc: a role once per material and agent
  final role = (_standardRoles[d.material] ??= {})[d.agent.name] ??= FrameRole(
    // alloc: the role's name once per material and agent
    'BufferMaterialStandard ${d.agent.name} ${d.label}',
  );
  return f.context.role(role, drawStandard(f, d));
}

final _standardRoles = Expando<Map<String, FrameRole>>('standard roles');
