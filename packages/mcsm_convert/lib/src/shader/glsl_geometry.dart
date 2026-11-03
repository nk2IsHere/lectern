import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'dxbc_container.dart';
import 'dxbc_program.dart';
import 'glsl_prelude.dart';
import 'glsl_translator.dart';

/// A vertex stage and its point-expanding geometry stage as one vertex
/// shader, since Metal has no geometry stage and Flutter GPU exposes none.
///
/// The packs' ten geometry shaders are FX_BokehRaster's (`BOKEH_GS`): each
/// takes one point and emits a four-vertex triangle strip, unconditionally
/// [LOCAL dxbc_disasm.py] (formats/s2/shaders.md "Geometry shaders"). The
/// fused shader is drawn as an instanced triangle strip, one instance per
/// point (its vertex attributes stepping per instance) and [GlslFused.vertices]
/// vertices per instance. Each vertex runs the vertex stage for its point,
/// then the geometry stage, whose emit number `gl_VertexIndex` is the one
/// it keeps: the same arithmetic in the same order as the two stages.
class GlslFused {
  GlslFused(this.shader, this.vertices);
  final GlslShader shader;

  /// Vertices per point: the geometry stage's maximum output.
  final int vertices;
}

GlslFused fuseVertexGeometry(
  Uint8List vsDxbc,
  List<FxBinding> vsBindings,
  Uint8List gsDxbc,
  List<FxBinding> gsBindings,
) {
  final prelude = GlslPrelude();
  final vs = GlslTranslator(DxProgram.decode(vsDxbc), vsBindings)
    ..prelude = prelude
    ..outputPrefix = 'gsv'
    ..mainName = 'vertexMain';
  final gp = DxProgram.decode(gsDxbc);
  if (gp.stage != DxStage.geometry) throw DxbcError('not a geometry shader');
  final gs = GlslTranslator(gp, gsBindings)
    ..prelude = prelude
    ..allowGeometry = true
    ..inputPrefix = 'gsv'
    ..mainName = 'geometryMain';
  final v = vs.translateParts();
  final g = gs.translateParts();
  if (gs.cbRows.isNotEmpty ||
      gs.usedTextures.isNotEmpty ||
      gs.textures.isNotEmpty) {
    throw DxbcError('a geometry stage with resources is not fused');
  }
  final cuts = RegExp('dxCut').allMatches(g.function).length;
  final emits = RegExp('dxEmit').allMatches(g.function).length;
  if (cuts > 1 || emits > gs.maxVertices) {
    throw DxbcError('geometry stage with more than one strip');
  }
  // The geometry stage's outputs become the fused shader's varyings; its
  // inputs are the vertex stage's outputs, so neither side keeps its own.
  final gOut = StringBuffer();
  final keep = StringBuffer();
  for (final line in g.interface.split('\n')) {
    if (line.startsWith('uvec4 gsv')) continue;
    if (line.contains(' in ') && line.startsWith('layout')) continue;
    if (line.isNotEmpty) gOut.writeln(line);
  }
  for (final line in g.store.split('\n')) {
    if (line.trim().isNotEmpty) keep.writeln('    $line');
  }
  final vDecl = StringBuffer();
  // The vertex stage's position is the geometry stage's input, not
  // gl_Position, so only the geometry stage's invariance stays.
  final vFace = v.interface.replaceAll('invariant gl_Position;\n', '');
  for (final line in vFace.split('\n')) {
    if (line.startsWith('layout') && line.contains(' out ')) continue;
    if (line.isNotEmpty) vDecl.writeln(line);
  }
  final src = StringBuffer()
    ..write(glslPrologue())
    ..write(glslFloatControls())
    ..write(v.resources)
    ..write(vDecl)
    ..write(gOut)
    ..write(prelude.text())
    ..write(v.function)
    ..writeln('uint tEmit = 0u;')
    ..writeln('void dxEmit() {')
    ..writeln('  if (tEmit == uint(gl_VertexIndex)) {')
    ..write(keep)
    ..writeln('  }')
    ..writeln('  tEmit++;')
    ..writeln('}')
    ..writeln('void dxCut() {}')
    ..write(g.function)
    ..writeln('void main() {')
    // A vertex no emit reaches is clipped (w = 0).
    ..writeln('  gl_Position = vec4(0.0);')
    ..write(v.load)
    ..writeln('  vertexMain();')
    ..writeln('  geometryMain();')
    ..writeln('}');
  final needs = {
    ...v.shader.engineNeeds,
    'instanced triangle strips with per-instance attributes (geometry stages fused into the vertex stage)',
  };
  final shader = GlslShader(
    DxStage.vertex,
    src.toString(),
    v.shader.blocks,
    v.shader.textures,
    v.shader.samplers,
    needs,
  )..vertexInputs.addAll(v.shader.vertexInputs);
  return GlslFused(shader, gs.maxVertices);
}

/// The geometry stage alone as a GLSL geometry shader, for checking its
/// arithmetic against the exe's on Vulkan (the oracle comparison, rdc_cmp.py,
/// replays the exe's draws with it); the product fuses it instead.
String geometryStageGlsl(Uint8List gsDxbc, List<FxBinding> gsBindings) {
  final gp = DxProgram.decode(gsDxbc);
  final gs = GlslTranslator(gp, gsBindings)
    ..allowGeometry = true
    ..mainName = 'geometryMain';
  final g = gs.translateParts();
  final inputs = StringBuffer(), load = StringBuffer();
  final regs = <int>{};
  for (final e in gp.container.inputs) {
    if (!regs.add(e.register)) continue;
    if (e.systemValue == 1) {
      load.writeln('  v${e.register} = floatBitsToUint(gl_in[0].gl_Position);');
      continue;
    }
    inputs.writeln(
      'layout(location = ${e.register}) in vec4 gsi${e.register}[];',
    );
    load.writeln('  v${e.register} = floatBitsToUint(gsi${e.register}[0]);');
  }
  final keep = [
    for (final l in g.store.split('\n'))
      if (l.trim().isNotEmpty) '  $l',
  ].join('\n');
  return '${glslPrologue()}${glslFloatControls()}'
      'layout(points) in;\n'
      'layout(triangle_strip, max_vertices = ${gs.maxVertices}) out;\n'
      '${g.resources}$inputs'
      '${g.interface.split('\n').where((l) => !(l.startsWith('layout') && l.contains(' in '))).join('\n')}\n'
      '${gs.prelude.text()}'
      'void dxEmit() {\n$keep\n  EmitVertex();\n}\n'
      'void dxCut() { EndPrimitive(); }\n'
      '${g.function}'
      'void main() {\n$load  geometryMain();\n}\n';
}
