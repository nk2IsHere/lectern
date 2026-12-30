// The reflections of the drawn scene in a look's smooth surfaces
// (bodies/look_mirror.glsl): the map of the water and the panes, the rays of
// the reflections and the copy of the scene that they show.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_kept/prismarine_kept.dart';

import '../frame_look.dart' show CameraCut, CameraStateCut;
import '../frame_source.dart' show CameraState;
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'effect_passes.dart';
import 'effect_programs.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'gbuffer_effect.dart';
import 'mesh_draws.dart';
import 'mesh_passes.dart' show cameraPlanes;
import 'post_draws.dart';
import 'shadow_effect.dart';

/// The mips of the copy, the first at half the size of the scene.
const mirrorMips = 5;

/// The pixels of the scene on a side of the grid of rays for the march [march]
/// (SurfaceLook.reflections) at the height [height]. The count of the rays
/// stays about the same at every size.
int pixelsPerRay(int march, int height) => march > 1
    ? math.max(1, (height / 1080).ceil())
    : math.max(2, (height / 540).ceil());

/// The camera and the size of the frame whose scene the copy holds.
final class LookMirror {
  // alloc: once per builder memory
  final _cut = CameraCut();
  int _frame = -2, _width = 0, _height = 0, _march = 0;
  String? _scene;
  late TargetSpec _spec, _rays, _depth, _mark;
  List<double> _viewport = const [];

  /// Whether the frame [frame] of [scene] from [camera] at [width] by
  /// [height] pixels continues the one of the last call.
  bool follows(
    CameraState camera, {
    required int frame,
    required String? scene,
    required int width,
    required int height,
  }) {
    // The test of the camera runs in every frame, since it keeps the camera.
    final cut = _cut.next(camera);
    final same =
        !cut &&
        frame == _frame + 1 &&
        width == _width &&
        height == _height &&
        scene == _scene;
    _frame = frame;
    _scene = scene;
    _width = width;
    _height = height;
    return same;
  }

  /// Declares the copy and the rays for the frame [f] with the march [march]
  /// and returns the strength of the reflections, below 0 while the copy does
  /// not hold the frame before.
  double take(BuildFrame f, String? scene, int march) {
    final c = f.context, w = c.width, h = c.height;
    if (w != _width || h != _height || march != _march) _size(w, h, march);
    c
      ..target(TargetNames.lookMirror, _spec)
      ..target(_raw, _rays)
      ..target(TargetNames.lookTrace, _rays)
      ..target(TargetNames.lookTraceOther, _rays)
      ..target(_panes, _rays)
      ..target(_panesDepth, _depth)
      ..target(_marks, _mark);
    return follows(
          f.cameraState,
          frame: f.memory.frame,
          scene: scene,
          width: w,
          height: h,
        )
        ? 1
        : -1;
  }

  // alloc-cold: a change of the work size or of the option.
  void _size(int w, int h, int march) {
    _march = march;
    _spec = TargetSpec(
      (w + 1) >> 1,
      (h + 1) >> 1,
      'R11G11B10_FLOAT',
      mips: mirrorMips,
    );
    final part = pixelsPerRay(march, h);
    final across = (w / part).ceil(), down = (h / part).ceil();
    _rays = TargetSpec(across, down, 'R16G16B16A16_FLOAT');
    _depth = TargetSpec(across, down, 'D32_FLOAT');
    _mark = TargetSpec(across, down, 'R8_UNORM');
    _viewport = [0, 0, across + 0.0, down + 0.0, 0, 1];
  }
}

/// Declares the copy for the shown scene's frame [f] and returns the value of
/// BufferScene's lookMirror, 0 for a look without reflections.
double takeMirror(BuildFrame f, String? scene) {
  final surfaces = f.surfaces;
  if (surfaces == null || surfaces.reflections <= 0) return 0;
  return _mirrorOf(f).take(f, scene, surfaces.reflections);
}

LookMirror _mirrorOf(BuildFrame f) =>
    // alloc: once per builder memory
    (f.memory.passMemo['look mirror'] ??= LookMirror()) as LookMirror;

/// The pass type by which [meshDrawPlan] draws a batch with [paneEffect]. The
/// exe has no such pass.
const panePassType = 65;

/// The draw by `depth/mirror` of water or a pane that is not skinned.
// alloc: once
final DepthEffect paneEffect = (
  program: EffectForms(effectTable['depth/mirror']!).program(),
  vertex: depthRecord(paneVertexInterface, 'vertex'),
  pixel: true,
  pixelRecord: depthRecord('uniform BufferCamera {} Camera;\n', 'pixel'),
  roles: true,
  library: null,
);

/// The blocks and the input of `depth/mirror.vert`, which a test keeps equal
/// to its declarations.
const paneVertexInterface =
    'uniform BufferCamera {} Camera;\n'
    'uniform BufferObject {} Object;\n'
    'uniform BufferInstance {} Instance;\n'
    'layout(location = 0) in vec4 vsi0_POSITION0;\n';

/// Adds the pass that draws the water and the panes and the pass that marches
/// the rays of this frame's reflections. They come before the main pass and
/// after the ones that give the frame its engine textures.
void addMirrorRays(BuildFrame f) {
  final reflections = reflectOf(f.surfaces);
  if (reflections <= 0) return;
  final c = f.context, kept = _mirrorOf(f);
  final pass = c.renderPass(_panes, _paneColors, depth: _paneDepth);
  final mirrors = _mirrorDraws(f), planes = cameraPlanes(f);
  for (var i = 0; i < mirrors.length; i++) {
    final d = mirrors[i];
    if (!meshDrawInCameraView(d, planes)) continue;
    final draw = meshDrawPlan(
      f,
      d,
      passType: panePassType,
      state: _paneState,
      viewport: kept._viewport,
      keep: _keep,
    );
    if (draw != null) pass.draws.add(draw);
  }
  final blocks = _blocks..['BufferCamera'] = f.cameraRole();
  c.screenOf(
    _raw,
    'post/screen.vert',
    'post/mirror_trace.frag',
    constants: reflections > 1 ? _long : _short,
    colors: _rawColors,
    blocks: blocks,
    textures: _rayTextures,
  );
  c.screenOf(
    TargetNames.lookTrace,
    'post/screen.vert',
    'post/mirror_smooth.frag',
    colors: _rayColors,
    textures: _smoothTextures,
  );
}

/// The water and the panes among the frame's draws, kept while the draws and
/// the look are the same.
List<MeshDraw> _mirrorDraws(BuildFrame f) {
  final all = meshDraws(f), surfaces = f.builder.surfaces;
  if (identical(all, _from) && identical(surfaces, _of)) return _mirrorList;
  _from = all;
  _of = surfaces;
  final out = _mirrorList..clear();
  for (var i = 0; i < all.length; i++) {
    if (_mirrors(f, all[i])) out.add(all[i]);
  }
  return out;
}

final _mirrorList = KeptList<MeshDraw>();
Object? _from, _of;

/// Whether [d] is water or a see-through pane whose reflection the look draws.
bool _mirrors(BuildFrame f, MeshDraw d) {
  final look = d.look;
  if (look == null || !d.translucent || d.afterPost || d.skinned) return false;
  if (look.vertex != null || d.passBlendMode != 1) return false;
  final v = f.builder.surfaces?.valuesOf(look);
  return v != null && !v.hidden && (v.water != null || v.glass != null);
}

// alloc-cold: once per draw of a scene's listing.
/// Adds the draw that [d] makes in the pass of the panes to [out], for the
/// runner to make ready.
void addPotentialPane(BuildFrame f, MeshDraw d, List<DrawPlan> out) {
  if (reflectOf(f.builder.surfaces) <= 0 || !_mirrors(f, d)) return;
  final draw = meshDrawPlan(
    f,
    d,
    passType: panePassType,
    state: _paneState,
    needs: true,
  );
  if (draw != null) out.add(draw);
}

const _panes = 'look.panes', _panesDepth = 'look.panesDepth';
const _paneColors = [
  Attachment(_panes, clear: [0, 0, 0, 0]),
];
const _paneDepth = Attachment(_panesDepth, clearDepth: 0);
const _paneState = DrawState(cull: 'none', depthFunc: 'greater');
const _raw = 'look.rays';
const _rawColors = [
  Attachment(_raw, clear: [0, 0, 0, 0]),
];
const _rayColors = [
  Attachment(TargetNames.lookTrace, clear: [0, 0, 0, 0]),
  Attachment(TargetNames.lookTraceOther, clear: [0, 0, 0, 0]),
];
const _smoothTextures = <String, TextureRef>{'rays': TargetTexture(_raw)};
const _rayTextures = <String, TextureRef>{
  'depth': TargetTexture(TargetNames.linearDepth),
  'normals': TargetTexture(TargetNames.gbuffer),
  'panes': TargetTexture(_panes),
  'marks': TargetTexture(_marks),
};
// alloc: once
final _blocks = <String, Uint8List>{};
// alloc: once
final _short = Float32List.fromList([mirrorSteps.$1]),
    _long = Float32List.fromList([mirrorSteps.$2]);
// alloc: once per isolate
final _keep = KeepSlot('look panes');

/// Copies the opaque scene with its air for the reflections of this frame's
/// blended surfaces and of the next frame's opaque ones, and keeps where the
/// opaque ones mirror.
void copyMirror(BuildFrame f) {
  final c = f.context;
  c.screenOf(
    _marks,
    'post/screen.vert',
    'post/mirror_marks.frag',
    colors: _markColors,
    // alloc: once per target of the glow mask
    textures: _markTextures[f.glowMask] ??= {
      // alloc: with the map
      'source': PostDraws.tex(f.glowMask),
    },
    samplers: _samplers,
  );
  for (var mip = 0; mip < mirrorMips; mip++) {
    c.screenOf(
      _names[mip],
      'post/screen.vert',
      'post/scene_copy.frag',
      colors: _colors[mip],
      textures: _textures[mip],
      samplers: _samplers,
    );
  }
}

// alloc: once
final _names = [
  for (var mip = 0; mip < mirrorMips; mip++) '${TargetNames.lookMirror} $mip',
];
// alloc: once
final _colors = [
  for (var mip = 0; mip < mirrorMips; mip++)
    [
      Attachment(TargetNames.lookMirror, mip: mip, clear: const [0, 0, 0, 0]),
    ],
];
// alloc: once
final _textures = <Map<String, TextureRef>>[
  {'source': PostDraws.tex(TargetNames.hdr)},
  for (var mip = 1; mip < mirrorMips; mip++)
    {'source': TargetTexture(TargetNames.lookMirror, mip: mip - 1)},
];
const _samplers = {0: linearClamp};

const _marks = 'look.marks';
const _markColors = [
  Attachment(_marks, clear: [0, 0, 0, 0]),
];
// alloc: once
final _markTextures = <String, Map<String, TextureRef>>{};

/// The reflections of [surfaces], 0 for none, and the index of REFLECT in the
/// constants of the programs that show them.
int reflectOf(SurfaceLook? surfaces) => surfaces?.reflections ?? 0;
const mirrorConstant = 8;

/// The steps of a ray of the short march and of the long one, the constant 0
/// of `post/mirror_trace.frag`.
const mirrorSteps = (32.0, 64.0);
