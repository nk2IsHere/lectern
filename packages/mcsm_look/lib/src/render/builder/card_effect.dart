import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthAlphaPixelInterface, depthRecord;
import 'shadow_effect.dart';

/// Returns [had], the draw of a smooth card by a library form, with the pixel
/// stage mesh_card, which draws it in the steps, the colour and the
/// brightness of [values].
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect cardEffect(DepthEffect had, SurfaceValues values) {
  final colour = values.lamp?.colour ?? const [1.0, 1.0, 1.0];
  return (
    program: EffectProgram(
      had.program.vertex,
      _forms.program().pixel,
      Float32List.fromList([
        values.steps.toDouble(),
        values.emissive,
        _opacity,
        // The colours of the table are those that the eye sees.
        for (final c in colour) c * c,
      ]),
    ),
    vertex: had.vertex,
    pixel: true,
    pixelRecord: _record,
    roles: false,
    library: had.library,
  );
}

/// The opacity of the strongest texel of a card, close to that of the game's
/// cards.
const _opacity = 0.75;

/// The blocks, the texture and the sampler of `mesh/mesh_card.frag`, which a
/// test keeps equal to its declarations.
const cardPixelInterface =
    'uniform BufferCamera {} Camera;\n'
    'uniform BufferObject {} Object;\n'
    '$depthAlphaPixelInterface';

final ShaderRecord _record = depthRecord(cardPixelInterface, 'pixel');
final _forms = EffectForms(effectTable['mesh/mesh_card']!);
