import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

void main() {
  // The renderer draws the stencil copies through its usual binding: the
  // records the slice's sources give must name the copy's value block and
  // the triangle's one position input (a vertex stage without inputs
  // breaks the engine's shader bundle reader).
  test('the stencil copy shaders bind a position and one value block', () {
    final vs = ShaderRecord(
      shaderRecordFromSource(stencilCopyVertexSource, 'vertex'),
      null,
    );
    final fs = ShaderRecord(
      shaderRecordFromSource(stencilCopyPixelSource, 'pixel'),
      null,
    );
    expect(
      [for (final a in vs.attributes) (a.register, a.type)],
      [(0, 'vec2')],
    );
    expect(vs.blocks, isEmpty);
    expect([for (final b in fs.blocks) (b.name, b.rows)], [('StencilCopy', 1)]);
    expect(fs.textures, isEmpty);
  });
}
