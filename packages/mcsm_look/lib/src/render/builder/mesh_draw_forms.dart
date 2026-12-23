part of 'mesh_draws.dart';

/// The standard form by which the frame's look lights [d]'s custom surface, or
/// null for another material, for one that keeps the shipped light and without
/// a look.
StandardForm? _litForm(BuildFrame f, MeshDraw d) {
  final look = d.look;
  if (f.surfaces == null || look == null || !libraryCustom(look)) return null;
  final forms = standardFormsOf(look);
  if (forms == null || surfaceValues(f, d)!.shipped) return null;
  return forms.formAt(forms.rests ? d._agent.restOf(forms) : 0);
}

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The draw of [d]'s main pass by [form] with the light of the frame's look
/// for the program [key], or null where the shipped light draws it. Its vertex
/// stage is that of the standard materials.
DepthEffect? _formDraw(
  BuildFrame f,
  MeshDraw d,
  ProgramKey key,
  LookMaterial form,
) {
  final values = surfaceValues(f, d)!;
  if (!litDraws(key, form, values, d.passBlendMode)) return null;
  final had = _clusteredDraw(f, d, key, form);
  return had == null
      ? null
      : litEffect(
          had,
          key,
          form,
          bounce: f.builder.surfaceLight?.bounce != null,
          reflect: reflectOf(f.surfaces),
          values: values,
          ranged: _hasRange(f, d, values, form),
        );
}

// alloc-cold: once per material's values made.
/// The standard block of [d]'s standard form [form] with the draw word [draw],
/// over the agent's values that [read] gives. The library forms of the depth
/// passes read their bits of the same block.
Uint8List _formBlock(
  BuildFrame f,
  MeshDraw d,
  StandardForm form,
  int draw,
  Object? Function(String key) read,
) {
  final look = form.material, fn = form.values;
  final values = standardValues(
    look,
    fn.run,
    agent: (member) => switch (look.runtimeOf(member)) {
      final rt? => keyFloats(read(rt), fn.members[member] ?? 4),
      null => null,
    },
  );
  final block = standardBlock(
    look,
    values: values,
    moved: _moved(look, read),
    draw: draw | form.moving,
  );
  StandardForm.putMoving(values!, block);
  return _withSurface(f, d, block, look);
}

/// The material input of each role of mesh_clustered for the standard form
/// [form] of [d]'s material ([_roleInputs]).
List<String?> _formInputs(MeshDraw d, LookMaterial form) =>
    _formInputsOf[form] ??= _findRoleInputs(form, d.material);

final _formInputsOf = Expando<List<String?>>('standard form inputs');
