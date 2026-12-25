// The pass points of a build-time mod's look in the effect passes' frame
// (frame_look.dart).
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../../post/middle_grey.dart';
import '../frame_look.dart';
import '../frame_source.dart';
import '../sky_paint.dart';
import '../surface_look.dart';
import 'effect_look_light.dart';
import 'effect_passes.dart';
import 'frame_context.dart';
import 'frame_targets.dart';
import 'lit_effect.dart' show takesBehind;
import 'look_mirror.dart';
import 'mesh_draws.dart' show forgetMeshDraws;
import 'post_color_draws.dart' show framePostOfExe;
import 'post_draws.dart';
import 'sky_disc.dart' show discMoves;
import 'sky_light.dart';

/// Gives [passes] the surfaces of its look and the light of [source]'s shown
/// scene. Other surfaces than the last frame's make every draw anew.
void takeSurfaces(EffectPasses passes, FrameSource source) {
  final look = passes.look, camera = source.camera;
  if (look != null && camera != null) {
    look.passes.beforeFrame(
      LookInputs.nameOf(sceneFileOf(source)),
      camera,
      source,
    );
  }
  final surfaces = look?.passes.surfaces;
  final other = !identical(surfaces, passes.surfaces);
  if (other) {
    passes.surfaces = surfaces;
    forgetMeshDraws(passes.memory);
  }
  if (surfaces == null) {
    discMoves = false;
    passes
      ..surfaceLight = null
      ..sky = null;
    return;
  }
  final scene = sceneFileOf(source);
  if (!other && scene == _scenes[passes]) return;
  _scenes[passes] = scene;
  final name = LookInputs.nameOf(scene);
  final light = passes.surfaceLight = surfaces.lightOf(name);
  discMoves = light.sunHeight > 0;
  final sky = surfaces.skyOf(name, displayValues: false);
  // The programs of the sky's draws follow whether the look has one.
  if ((sky == null) != (passes.sky == null) ||
      sky?.clouds != passes.sky?.clouds) {
    forgetMeshDraws(passes.memory);
  }
  passes
    ..memory.agentMemo.remove(skyFogSlot)
    ..sky = sky;
}

final _scenes = Expando<String>('scene of the look\'s light');

/// The surfaces of a look with the light and the sky of one scene, which
/// choose the programs of its draws.
typedef SceneSurfaces = (SurfaceLook?, SurfaceLight?, SkyPaint?);

// alloc-cold: once per scene listing.
/// Returns the surfaces with which [passes] will draw the scene of [source],
/// while another scene may be shown.
SceneSurfaces listedSurfaces(EffectPasses passes, FrameSource source) {
  final surfaces = passes.look?.passes.surfaces;
  if (surfaces == null) return (null, null, null);
  final scene = sceneFileOf(source);
  if (identical(surfaces, passes.surfaces) && scene == _scenes[passes]) {
    return (surfaces, passes.surfaceLight, passes.sky);
  }
  final name = LookInputs.nameOf(scene);
  return (
    surfaces,
    surfaces.listedLightOf(name),
    surfaces.skyOf(name, displayValues: false),
  );
}

/// The file of the scene that [source] shows, or null where it has none.
String? sceneFileOf(FrameSource source) =>
    source is SceneFileSource ? (source as SceneFileSource).scene : null;

/// Runs the look's passes before the scene's surfaces draw.
void lookBefore(BuildFrame f, LookSlot look) {
  final i = look.inputs;
  _fill(f, i, f.context.slots?.frame ?? 0);
  fillLookLamps(f, i);
  look.passes.beforeOpaque(i);
}

/// Runs the look's passes over the opaque surfaces and draws the blended
/// draws [over] after them.
void lookOpaque(BuildFrame f, LookSlot look, List<DrawPlan> over) {
  final c = f.context, i = look.inputs;
  i[FrameInput.glowMask] = PostDraws.tex(f.glowMask);
  look.passes.afterOpaque(i);
  if (reflectOf(f.surfaces) > 0) copyMirror(f);
  if (over.isEmpty) return;
  for (var k = 0; k < over.length; k++) {
    if (takesBehind(over[k].pixel)) {
      _copyScene(f);
      break;
    }
  }
  final colors = _overColors[f.glowMask] ?? _newOverColors(f.glowMask);
  final draws = c
      .renderPass(
        'mainOver',
        colors,
        depth: const Attachment(TargetNames.depth),
      )
      .draws;
  for (var k = 0; k < over.length; k++) {
    draws.add(over[k]);
  }
}

/// Copies the scene's colour for the water and the glass.
void _copyScene(BuildFrame f) {
  // alloc: a small wrapper, once a frame that shows water or glass
  final d = PostDraws(f), c = f.context;
  d.target(TargetNames.lookBehind, c.width, c.height, 'R11G11B10_FLOAT');
  c.screenOf(
    TargetNames.lookBehind,
    'post/screen.vert',
    'post/scene_copy.frag',
    colors: _behindColors,
    textures: _behindTextures,
    samplers: _behindSamplers,
  );
}

// alloc: once
final _behindColors = [PostDraws.cleared(TargetNames.lookBehind)];
// alloc: once
final _behindTextures = {'source': PostDraws.tex(TargetNames.hdr)};
const _behindSamplers = {0: linearClamp};

// alloc-cold: once per target of the glow mask.
List<Attachment> _newOverColors(String mask) =>
    _overColors[mask] = [const Attachment(TargetNames.hdr), Attachment(mask)];

// alloc: once
final _overColors = <String, List<Attachment>>{};

/// Runs the look's passes over the lit scene, which the grading with
/// [features] and the frame's BufferPost [post] follows. Returns the target
/// that the later passes read as the scene.
String lookScene(
  BuildFrame f,
  LookSlot look,
  List<String> features,
  Uint8List post,
) {
  final c = f.context, i = look.inputs;
  i.gradingStops = _gradingStops(f, features, post);
  look.passes.beforePost(i);
  final out = _sceneOf(c);
  look.passes.compose(i, c.renderPass(_scene, _sceneColors));
  return out;
}

const _scene = 'hdrLook';
// alloc: once
final _sceneColors = [PostDraws.cleared(_scene)];

/// Declares the target of the scene's colour with the look.
String _sceneOf(FrameContext c) {
  final w = c.width, h = c.height;
  var spec = _sceneSpec;
  if (spec == null || spec.width != w || spec.height != h) {
    // alloc: once per work size
    spec = _sceneSpec = TargetSpec(w, h, 'R11G11B10_FLOAT');
  }
  return c.target(_scene, spec);
}

TargetSpec? _sceneSpec;

/// The stops by which the grading with [features] and the constants [post]
/// brightens a middle grey. The constants follow the scene's keys, which
/// rarely move.
double _gradingStops(BuildFrame f, List<String> features, Uint8List post) {
  // alloc: a view of the frame's post block
  final p = Float32List.sublistView(post);
  final members = f.index.members[13]!;
  var same = _sameFeatures(features), n = 0;
  for (var k = 0; k < _toneMembers.length; k++) {
    final (name, floats) = _toneMembers[k];
    final at = members[name]!.offset;
    for (var e = 0; e < floats; e++, n++) {
      if (_tone[n] == p[at + e]) continue;
      _tone[n] = p[at + e];
      same = false;
    }
  }
  if (!same) _toneStops = _stopsOf(f, features, post);
  return _toneStops;
}

/// The members of BufferPost that shape the brightness of a grey with their
/// counts of floats, and the floats as [_gradingStops] last saw them.
const _toneMembers = [
  ('sTonemapParams', 4),
  ('sTonemapRGBToeCoeffs', 16),
  ('sTonemapRGBShoulderCoeffs', 16),
  ('sTonemapRGBCutoffs', 3),
  ('sTonemapRGBWhitePoint', 3),
  ('sTonemapToeCoeff', 4),
  ('sTonemapShoulderCoeff', 4),
  ('sTonemapCutoff', 1),
  ('sTonemapWhitePoint', 1),
  ('sLevelScalar', 1),
  ('sLevelAdder', 1),
  ('sLevelIntensity', 1),
];
// alloc: once
final _tone = Float32List(55);
double _toneStops = 0;
List<String> _toneFeatures = const [];

bool _sameFeatures(List<String> features) {
  final had = _toneFeatures;
  if (had.length != features.length) return false;
  for (var i = 0; i < had.length; i++) {
    if (had[i] != features[i]) return false;
  }
  return true;
}

// alloc-cold: a change of the scene's grading.
double _stopsOf(BuildFrame f, List<String> features, Uint8List post) {
  _toneFeatures = features;
  return middleGreyStops(
    framePostOfExe(post, f.index.members[13]!, 1, features),
    displayValues: false,
  );
}

void _fill(BuildFrame f, LookInputs i, int frame, {bool listing = false}) {
  final source = f.source;
  i
    ..begin(
      f.context,
      frame: frame,
      scene: sceneFileOf(source),
      camera: f.cameraState,
      step: source.step,
    )
    ..displayValues = false
    ..displayOutput = false
    ..extendedRange = f.prefs.extendedRange
    ..[FrameInput.sceneColour] = PostDraws.tex(TargetNames.hdr)
    ..[FrameInput.depth] = PostDraws.tex(TargetNames.depth)
    ..[FrameInput.linearDepth] = PostDraws.tex(TargetNames.linearDepth)
    ..[FrameInput.glowMask] = PostDraws.tex(f.glowMask);
  fillLookLight(f, i, listing: listing);
  if (f.builder.sky case final sky?) {
    final l = i.light, d = l.disc;
    final shown = d[0] != 0 || d[1] != 0 || d[2] != 0;
    final to = shown ? d : l.keyDirection;
    if (!listing) takeDomeLight(f, sky);
    sky.aim(to[0], to[1], to[2], shown: shown);
    l.sky = sky;
    i.blockOf(SkyPaint.role, sky.bytes);
  }
  i
    ..folder = f.builder.assets.dir
    ..source = source;
}

// alloc-cold: once per scene listing.
/// Returns the passes that the builder's look adds to a frame of [f]'s
/// scene, for the runner to make their pipelines ready. Returns none without
/// a look.
List<PassPlan> lookListing(BuildFrame f) {
  final look = f.builder.look;
  if (look == null) return const [];
  final c = f.context;
  final at = c.passes.length;
  // Inputs of its own, as the slot's follow the drawn frames.
  final inputs = LookInputs()..listing = true;
  _fill(f, inputs, 0, listing: true);
  look.passes
    ..beforeScene(inputs)
    ..afterOpaque(inputs)
    ..beforePost(inputs);
  _sceneOf(c);
  look.passes.compose(inputs, c.renderPass(_scene, _sceneColors));
  if (reflectOf(f.builder.surfaces) > 0) {
    takeMirror(f, null);
    addMirrorRays(f);
    copyMirror(f);
  }
  return c.passes.sublist(at);
}
