// The colour that glass gives the light of the key light in a build-time
// mod's look.
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../materials/t3_material.dart' show blendClass;
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_targets.dart';
import 'gbuffer_effect.dart';
import 'mesh_draws.dart';
import 'shadow_effect.dart';

/// The pass type by which [meshDrawPlan] draws a batch with [glassEffect].
/// The exe has no such pass.
const glassPassType = 64;

/// The draw by `depth/glass` of a blended standard material that is not
/// skinned.
// alloc: once
final DepthEffect glassEffect = (
  program: EffectForms(effectTable['depth/glass']!).program(),
  vertex: depthRecord(glassVertexInterface, 'vertex'),
  pixel: true,
  pixelRecord: depthAlphaPixel,
  roles: true,
  library: null,
);

/// The blocks, the texture and the inputs of `depth/glass.vert`, which a test
/// keeps equal to its declarations.
const glassVertexInterface =
    'uniform BufferObject {} Object;\n'
    'uniform BufferInstance {} Instance;\n'
    '$depthAlphaBlock'
    'uniform textureBuffer sBufferShadowCascades;\n'
    'layout(location = 0) in vec4 vsi0_POSITION0;\n'
    'layout(location = 1) in vec2 vsi1_TEXCOORD0;\n';

/// Adds the pass that draws the glass in the key light into
/// [TargetNames.glassShadow] for [count] cascades with the rows
/// [cascadesTex]. A scene without such glass has neither the pass nor the
/// target. It comes before the pass that takes the frame's engine textures.
void addGlassShadow(BuildFrame f, int count, TextureRef cascadesTex) {
  f.glassShadow = null;
  final draws = _glassDraws(f);
  if (draws.isEmpty) return;
  f.glassShadow = _glassShadow;
  final c = f.context;
  c
    ..target(TargetNames.glassShadow, _colour)
    ..target(_depthName, _depth);
  final pass = c.renderPass(_passName, _colours, depth: _depthClear);
  // alloc: once per texture of the cascades
  final textures = _textures[cascadesTex] ??= {
    // alloc: with the map
    'sBufferShadowCascades': (cascadesTex, null),
  };
  for (var i = 0; i < draws.length; i++) {
    final draw = meshDrawPlan(
      f,
      draws[i],
      passType: glassPassType,
      textures: textures,
      state: _state,
      viewport: _viewport,
      instances: count,
      keep: _keep,
    );
    if (draw != null) pass.draws.add(draw);
  }
}

/// The blended draws of the frame whose material gives the light a colour
/// (GlassValues.shadow). The shipped shadow maps have no blended draw, and
/// the keys of an agent for its shadow and its light groups say nothing about
/// its glass. A window in a wall without a shadow colours the light too.
List<MeshDraw> _glassDraws(BuildFrame f) {
  final all = meshDraws(f), surfaces = f.builder.surfaces;
  if (identical(all, _from) && identical(surfaces, _of)) {
    return _draws;
  }
  _from = all;
  _of = surfaces;
  final out = _draws..clear();
  for (var i = 0; i < all.length; i++) {
    if (_isGlass(all[i], surfaces)) out.add(all[i]);
  }
  return out;
}

bool _isGlass(MeshDraw d, SurfaceLook? surfaces) {
  final look = d.look;
  return surfaces != null &&
      look != null &&
      d.translucent &&
      !d.skinned &&
      look.vertex == null &&
      look.surface == 'standard' &&
      blendClass(d.passBlendMode) == 2 &&
      (surfaces.valuesOf(look).glass?.shadow ?? 0) > 0;
}

// alloc-cold: once per draw of a scene's listing.
/// Adds the draw that [d] makes in the pass of [addGlassShadow] to [out], for
/// the runner to make ready.
void addPotentialGlass(BuildFrame f, MeshDraw d, List<DrawPlan> out) {
  if (!_isGlass(d, f.builder.surfaces)) return;
  final draw = meshDrawPlan(
    f,
    d,
    passType: glassPassType,
    state: _state,
    needs: true,
  );
  if (draw != null) out.add(draw);
}

final _draws = KeptList<MeshDraw>();
Object? _from, _of;

const _side = 1024;
const _passName = 'look.glassShadow', _depthName = 'glassShadowDepth';
const _glassShadow = TargetTexture(TargetNames.glassShadow);

// The map always has four squares, as the vertex stage places them.
const _colour = TargetSpec(_side * 4, _side, 'R16G16B16A16_UNORM');
const _depth = TargetSpec(_side * 4, _side, 'D16');
const _colours = [
  Attachment(TargetNames.glassShadow, clear: [1, 1, 1, 1]),
];
const _depthClear = Attachment(_depthName, clearDepth: 1, clearStencil: 0);
const _viewport = <double>[0, 0, _side * 4.0, _side * 1.0, 0, 1];
const _state = DrawState(cull: 'none', blends: [Blend()]);

// alloc: once per isolate
final _keep = KeepSlot('glassShadow');
final _textures = <TextureRef, Map<String, (TextureRef, SamplerState?)>>{};
