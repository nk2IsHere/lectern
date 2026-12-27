part of 'mesh_draws.dart';

/// The draw of [d] by a depth effect for the program key [key], a G-buffer
/// or with [preZ] a pre-Z key: the plain form where the program reads no
/// value of the material, the alpha form for a standard material that
/// tests its base texture's alpha, else null. The alpha form binds the
/// base texture by role, whose transform an agent moves only where the
/// description gives its runtime names.
DepthEffect? _depthDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key, {
  required bool preZ,
}) {
  final look = d.look;
  if (look == null) return null;
  final discards = _discards(f, look);
  final e = preZ
      ? preZEffect(key, look, discards: discards)
      : gBufferEffect(key, look, discards: discards);
  if (e == null || !e.roles) return e;
  return _baseByRole(f, d, look) ? e : null;
}

/// The draw of [d]'s alpha meshes' linear depth by `depth/linear_depth`
/// for the program key [key], which binds the base texture by role, or
/// null.
DepthEffect? _linearDepthDraw(BuildFrame f, MeshDraw d, ProgramKey key) {
  final look = d.look;
  if (look == null) return null;
  final e = linearDepthEffect(key, look);
  return e != null && _baseByRole(f, d, look) ? e : null;
}

/// Whether [look]'s custom surface discards, from the episode's library.
bool _discards(BuildFrame f, LookMaterial look) =>
    libraryCustom(look) &&
    (f.builder.assets.library?.entries[libraryEntryKey(look)]?.discards ??
        false);

/// Whether a draw of [d] can bind [look]'s base texture by role: its
/// transform that agents move is in the description, and its texture is
/// among the material's inputs.
bool _baseByRole(BuildFrame f, MeshDraw d, LookMaterial look) {
  if (d.material.runtimeTransforms &&
      look.base?.moved == null &&
      !look.emptyBase) {
    return false;
  }
  return look.base == null || _roleInputs(f, d)[0] != null;
}

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The draw of [d]'s main pass by mesh_clustered for the slice's program
/// [key], or null for the slice's program: a material that the effect
/// draws, whose UV transforms that agents move are in the description,
/// and whose texture fields' textures are among its inputs. [form] stands
/// for a custom surface.
DepthEffect? _clusteredDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key, [
  LookMaterial? form,
]) {
  final look = form ?? d.look;
  if (look == null || !clusteredMaterial(look)) return null;
  if (d.material.runtimeTransforms && !_movesDescribed(look)) return null;
  final effect = clusteredEffect(key, look, d.mesh);
  if (effect == null) return null;
  final inputs = form == null ? _roleInputs(f, d) : _formInputs(d, form);
  for (var role = 0; role < clusteredRoles; role++) {
    if (_roleField(look, role) != null && inputs[role] == null) return null;
  }
  return effect;
}

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The main pass's draw [had] of [d] for the program [key] with the light of
/// the frame's look, or [had] where the shipped light draws it.
DepthEffect? _litDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key,
  DepthEffect? had,
) {
  final values = surfaceValues(f, d);
  if (values == null || had == null) return had;
  final look = d.look!, mode = d.passBlendMode;
  if (f.builder.sky?.paints(values.sky) ?? false) {
    return skyEffect(
      had,
      key,
      look,
      values.sky,
      layout: had.library == null
          ? null
          : f.builder.assets.library?.entries[libraryEntryKey(look)],
    );
  }
  final light = f.builder.surfaceLight;
  final hasAir = (light?.airEnd ?? 0) > 0, bounce = light?.bounce != null;
  if (!had.roles) {
    final layout = had.library == null
        ? null
        : f.builder.assets.library?.entries[libraryEntryKey(look)];
    final water =
        values.water != null &&
        layout != null &&
        waterSurface(layout) &&
        mode == 1 &&
        !d.afterPost &&
        key.dynamicBits & envLighting != 0;
    if (water) {
      return waterEffect(
        had,
        key,
        layout,
        air: hasAir,
        bounce: bounce,
        reflect: reflectOf(f.surfaces),
      );
    }
    return values.steps > 0 && (layout?.needs.data ?? false)
        ? cardEffect(had, values)
        : had;
  }
  final lit = litDraws(key, look, values, mode);
  final air =
      d.translucent &&
      !d.afterPost &&
      !values.shipped &&
      hasAir &&
      airDraws(key, look, d.blendMode);
  return lit || air
      ? litEffect(
          had,
          key,
          look,
          air: air,
          adds: airBlend(d.blendMode) == 2,
          shipped: !lit,
          bounce: bounce && lit,
          reflect: lit ? reflectOf(f.surfaces) : 0,
          values: values,
          ranged: _hasRange(f, d, values, look),
          glass:
              lit &&
              mode == 1 &&
              d.translucent &&
              !d.afterPost &&
              (values.glass?.refraction ?? 0) > 0,
        )
      : had;
}

/// The values that the frame's look gives [d]'s material, or null without a
/// look's surfaces or the material's description.
SurfaceValues? surfaceValues(BuildFrame f, MeshDraw d) => switch (d.look) {
  final look? => f.surfaces?.valuesOf(look),
  null => null,
};

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The draw of [d]'s main pass by a library form of mesh_clustered for the
/// slice's program [key], or null for the slice's program: a material with
/// a custom surface or a vertex function, drawn in its own blend class,
/// whose UV transforms that agents move are in the description and whose
/// custom surface's textures are among its inputs.
DepthEffect? _libraryEffectDraw(BuildFrame f, MeshDraw d, ProgramKey key) {
  final look = d.look;
  if (look == null || !libraryMaterial(look)) return null;
  if (blendClass(d.passBlendMode) != blendClass(look.blendMode) ||
      d.material.runtimeTransforms && !_movesDescribed(look)) {
    return null;
  }
  final index = f.builder.assets.library;
  if (index == null) return null;
  final draw = libraryDraw(
    index,
    key,
    look,
    d.mesh,
    // alloc: a draw made anew
    f.builder.assets.cookedRecord,
  );
  if (draw == null) return null;
  if (libraryCustom(look)) {
    final inputs = _libraryInputs(f, d, draw.layout);
    // alloc: once per draw made anew
    for (final (k, s) in draw.layout.samplers.indexed) {
      if (look.textures[s] != null && inputs[k] == null) return null;
    }
  } else {
    final inputs = _roleInputs(f, d);
    for (var role = 0; role < clusteredRoles; role++) {
      if (_roleField(look, role) != null && inputs[role] == null) return null;
    }
  }
  return draw.effect;
}

/// Whether the description of [look] gives the UV transforms that agents
/// move: a custom surface's moved members or a standard texture field's
/// moved transform. A standard material whose fields sample no texture of
/// their own, such as a mouth whose base input is empty, has no
/// coordinates for a transform to move.
bool _movesDescribed(LookMaterial look) => libraryCustom(look)
    ? look.transforms.isNotEmpty
    : look.base?.moved != null ||
          look.normal?.moved != null ||
          look.specular?.moved != null ||
          look.emissive?.moved != null ||
          !_samplesOwnTexture(look);

/// Whether a standard texture field of [look] samples a texture of its own,
/// not the black of an empty input.
bool _samplesOwnTexture(LookMaterial look) =>
    look.base != null && !look.emptyTextures.contains('baseColorTexture') ||
    look.normal != null && !look.emptyTextures.contains('normalTexture') ||
    look.specular != null &&
        !look.emptyTextures.contains('specularColorTexture') ||
    look.emissive != null && !look.emptyTextures.contains('emissiveTexture');

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The draw of [d] in pass type [passType] by a depth library form for
/// the slice's program [key], or null for the slice's program: a material
/// with a vertex function or a custom surface that tests the alpha, drawn
/// in its own blend class. A form that tests the standard alpha binds the
/// base texture by role and one that runs the custom surface its texture
/// inputs, which an agent's UV transform moves only where the description
/// gives its runtime names.
DepthEffect? _depthLibraryEffectDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key,
  int passType,
) {
  final look = d.look;
  final index = f.builder.assets.library;
  if (look == null ||
      !libraryMaterial(look) ||
      index == null ||
      blendClass(d.passBlendMode) != blendClass(look.blendMode)) {
    return null;
  }
  final draw = depthLibraryDraw(
    index,
    key,
    passType,
    look,
    d.mesh,
    // alloc: a draw made anew
    f.builder.assets.cookedRecord,
  );
  if (draw == null) return null;
  if (!draw.roles) {
    if (!draw.pixel || draw.pixelRecord == null) return draw;
    // A custom surface's textures are among the material's inputs.
    if (d.material.runtimeTransforms && !_movesDescribed(look)) return null;
    final layout = index.entries[libraryEntryKey(look)]!;
    final inputs = _libraryInputs(f, d, layout);
    // alloc: once per draw made anew
    for (final (k, s) in layout.samplers.indexed) {
      if (look.textures[s] != null && inputs[k] == null) return null;
    }
    return draw;
  }
  return _baseByRole(f, d, look) ? draw : null;
}

/// The material input of each texture input of [d]'s library entry
/// [layout] by name, or null for a sampler without a texture
/// ([_fieldInput]).
List<String?> _libraryInputs(BuildFrame f, MeshDraw d, LibraryLayout layout) =>
    _libraryInputsOf[d.material] ??= _findLibraryInputs(
      d.look!,
      d.material,
      layout,
    );

final _libraryInputsOf = Expando<List<String?>>('library inputs');

// alloc-cold: once per material.
List<String?> _findLibraryInputs(
  LookMaterial look,
  T3Material m,
  LibraryLayout layout,
) => [
  for (final s in layout.samplers)
    switch (look.textures[s]) {
      final t? => _fieldInput(look, m, s, t.stem),
      null => null,
    },
];

/// The name of the material input of [m] that the texture field [field] of
/// [look] with the texture [stem] reads: the input whose texture an agent's
/// property overrides under the field's runtime name, else the input of the
/// lowest index whose own texture is [stem], or null. An agent's texture in
/// place of the material's own, such as a character's outfit, binds by the
/// input.
String? _fieldInput(
  LookMaterial look,
  T3Material m,
  String field,
  String stem,
) {
  final textures = m.slots[0]?.textures ?? const <MaterialTexture>[];
  if (look.runtimeOf(field) case final rt?) {
    for (final t in textures) {
      if (m.runtime[t.name] == rt) return '$_materialInput${t.index}';
    }
  }
  var best = -1;
  for (final t in textures) {
    final own = t.file;
    if (own != null && (best < 0 || t.index < best) && _stem(own) == stem) {
      best = t.index;
    }
  }
  return best < 0 ? null : '$_materialInput$best';
}

/// The rows of [d]'s library entry ([libraryBlock]), kept with the agent's
/// keys as its standard block is. A member with a runtime name takes the
/// agent's value.
Uint8List drawLibraryBlock(BuildFrame f, MeshDraw d) {
  drawMaterial(f, d);
  return d._agent.libraries[d.material] ??= _newLibraryBlock(f, d._agent, d);
}

// alloc-cold: once per material's values made.
Uint8List _newLibraryBlock(BuildFrame f, _AgentKeys k, MeshDraw d) {
  final look = d.look!;
  final index = f.builder.assets.library!;
  final entry = libraryEntryKey(look);
  final rows = index.rowsOf(entry);
  final water = surfaceValues(f, d)?.water != null && rows < waterRows;
  final reads = k.materialReads[d.material] ??= <String, Object?>{};
  Object? read(String key) {
    final v = k._read(key);
    if (!reads.containsKey(key)) reads[key] = snapRead(v);
    return v;
  }

  k._values++;
  try {
    final block = libraryBlock(
      look,
      index.entries[entry]!,
      water ? waterRows : rows,
      agent: (member, size) => switch (look.runtimeOf(member)) {
        final rt? => keyFloats(read(rt), size),
        null => null,
      },
      property: (rt) => switch (read(rt)) {
        final num v => v.toDouble(),
        _ => null,
      },
    );
    if (f.fixes) calmLeaves(look, index.entries[entry]!, block);
    return block;
  } finally {
    k._values--;
  }
}

/// [drawLibraryBlock] by role (`BufferMaterialLibrary <agent> <material>`),
/// for the kept draws of a material whose values animate.
Uint8List _libraryRoleOf(BuildFrame f, MeshDraw d) {
  final gen = _cachesOf(f).gen;
  if (d._libraryRoleGen == gen) return d._libraryRole!;
  d._libraryRoleGen = gen;
  return d._libraryRole = _newLibraryRole(f, d);
}

Uint8List _newLibraryRole(BuildFrame f, MeshDraw d) {
  final role = d._libraryFrameRole ??=
      // alloc: a role once per material and agent
      (_libraryRoles[d.material] ??= {})[d.agent.name] ??= FrameRole(
        // alloc: the role's name once per material and agent
        'BufferMaterialLibrary ${d.agent.name} ${d.label}',
      );
  return f.context.role(role, drawLibraryBlock(f, d));
}

final _libraryRoles = Expando<Map<String, FrameRole>>('library roles');

/// The texture field of mesh_clustered's role [role] in [look].
TextureField? _roleField(LookMaterial look, int role) => switch (role) {
  0 => look.base,
  1 => look.normal,
  2 => look.specular,
  3 => look.emissive,
  _ => look.environment?.texture,
};

/// The material input of each role of mesh_clustered for [d], by name, or
/// null for a role that the material lacks ([_fieldInput]).
List<String?> _roleInputs(BuildFrame f, MeshDraw d) =>
    _roleInputsOf[d.material] ??= _findRoleInputs(d.look!, d.material);

final _roleInputsOf = Expando<List<String?>>('mesh_clustered role inputs');

// alloc-cold: once per material.
List<String?> _findRoleInputs(LookMaterial look, T3Material m) {
  // alloc: once per material
  final out = List<String?>.filled(clusteredRoles, null);
  for (var role = 0; role < clusteredRoles; role++) {
    final t = _roleField(look, role);
    if (t == null) continue;
    out[role] = _fieldInput(look, m, _roleNames[role], t.stem);
  }
  return out;
}

/// The description's names of mesh_clustered's roles, which its runtime
/// names are keyed by.
const _roleNames = [
  'baseColorTexture',
  'normalTexture',
  'specularColorTexture',
  'emissiveTexture',
  'environment',
];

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
    var draw = clusteredDrawBits(look, d.passBlendMode);
    // A library form's entry, in the draw word from bit 16.
    if (libraryMaterial(look)) {
      final entry = f.builder.assets.library?.indexOf(libraryEntryKey(look));
      draw |= (entry ?? 0) << 16;
      if (libraryCustom(look)) {
        final form = _litForm(f, d);
        return form == null
            ? libraryStandardBlock(look, draw)
            : _formBlock(f, d, form, draw, read);
      }
    }
    if (fn == null) {
      return _withSurface(f, d, standardBlock(look, moved: moved, draw: draw));
    }
    final values = standardValues(
      look,
      fn.run,
      agent: (member) => switch (look.runtimeOf(member)) {
        final rt? => keyFloats(read(rt), fn.members[member] ?? 4),
        null => null,
      },
      time: keyFloat(read, 'Render Material Time', 0),
    );
    return _withSurface(
      f,
      d,
      standardBlock(look, values: values, moved: moved, draw: draw),
    );
  } finally {
    k._values--;
  }
}

// alloc-cold: once per material's values made.
/// Returns the standard block [block] of [d], or of its standard form [form],
/// with the values of the frame's look in the bits that the shipped programs
/// leave at zero.
Uint8List _withSurface(
  BuildFrame f,
  MeshDraw d,
  Uint8List block, [
  LookMaterial? form,
]) {
  if (surfaceValues(f, d) case final v?) {
    SurfaceBits.pack(v, block, range: _rangeOf(f, d, v, form ?? d.look));
  }
  return block;
}

// alloc-cold: once per material's values made.
/// The brightness of the texels of [m]'s base texture on [d] with the values
/// [v], or null for a texture without a range.
BrightnessRange? _rangeOf(
  BuildFrame f,
  MeshDraw d,
  SurfaceValues v,
  LookMaterial? m,
) {
  final base = m?.base?.stem;
  // An agent can draw another texture in its place, whose range the block
  // does not follow.
  final own =
      base != null &&
      !v.mixed &&
      !v.shipped &&
      (d.agent.textures?.textureFor(base) ?? base) == base;
  return own ? f.builder.assets.brightness(base) : null;
}

/// Whether [m] has a range that the program reads ([_rangeOf]).
bool _hasRange(BuildFrame f, MeshDraw d, SurfaceValues v, LookMaterial m) =>
    (_rangeOf(f, d, v, m)?.bright ?? 0) > 0;

// alloc-cold: once per material's values made.
/// The transforms of [look]'s texture fields that agents move, in the
/// standard block's order of fields, over the agent's values that [read]
/// gives. Null for a material without one.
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
  final gen = _cachesOf(f).gen;
  if (d._standardRoleGen == gen) return d._standardRole!;
  d._standardRoleGen = gen;
  return d._standardRole = _newStandardRole(f, d);
}

Uint8List _newStandardRole(BuildFrame f, MeshDraw d) {
  final role = d._standardFrameRole ??=
      // alloc: a role once per material and agent
      (_standardRoles[d.material] ??= {})[d.agent.name] ??= FrameRole(
        // alloc: the role's name once per material and agent
        'BufferMaterialStandard ${d.agent.name} ${d.label}',
      );
  return f.context.role(role, drawStandard(f, d));
}

final _standardRoles = Expando<Map<String, FrameRole>>('standard roles');
