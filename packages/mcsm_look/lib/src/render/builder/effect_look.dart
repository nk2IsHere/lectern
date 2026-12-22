// The pass points of a build-time mod's look in the effect passes' frame
// (frame_look.dart).
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import '../../post/middle_grey.dart';
import '../frame_look.dart';
import '../frame_source.dart';
import 'effect_passes.dart';
import 'frame_targets.dart';
import 'mesh_draws.dart' show forgetMeshDraws;
import 'post_color_draws.dart' show framePostOfExe;
import 'post_draws.dart';

/// Gives [passes] the surfaces of its look and the light of [source]'s shown
/// scene. Other surfaces than the last frame's make every draw anew.
void takeSurfaces(EffectPasses passes, FrameSource source) {
  final surfaces = passes.look?.passes.surfaces;
  final other = !identical(surfaces, passes.surfaces);
  if (other) {
    passes.surfaces = surfaces;
    forgetMeshDraws(passes.memory);
  }
  if (surfaces == null) {
    passes.surfaceLight = null;
    return;
  }
  final scene = source is SceneFileSource
      ? (source as SceneFileSource).scene
      : null;
  if (!other && scene == _scenes[passes]) return;
  _scenes[passes] = scene;
  passes.surfaceLight = surfaces.lightOf(LookInputs.nameOf(scene));
}

final _scenes = Expando<String>('scene of the look\'s light');

/// Runs the look's passes that read the lit scene. Returns the target that
/// the later passes read as the scene.
String lookBeforePost(BuildFrame f, LookSlot look) {
  _fill(f, look.inputs, f.context.slots?.frame ?? 0);
  look.passes.beforePost(look.inputs);
  return TargetNames.hdr;
}

/// Adds the look's grading of the target [colour] to the pass [into], in the
/// place of the grading with [features] and the frame's BufferPost [post].
void lookGrade(
  BuildFrame f,
  LookSlot look,
  String colour,
  RenderPassPlan into,
  List<String> features,
  Uint8List post,
) {
  final i = look.inputs..[FrameInput.sceneColour] = PostDraws.tex(colour);
  // alloc: a view of the frame's post block
  final p = Float32List.sublistView(post);
  final members = f.index.members[13]!;
  if (features.contains('POST_VIGNETTE_TINT')) {
    final tint = members['sVignetteTint']!.offset;
    i.vignette
      ..[0] = p[tint]
      ..[1] = p[tint + 1]
      ..[2] = p[tint + 2]
      ..[3] = p[tint + 3]
      ..[4] = p[members['sVignetteStart']!.offset]
      ..[5] = p[members['sVignetteRange']!.offset]
      ..[6] = p[members['sVignetteFalloff']!.offset];
  }
  // The grading's constants follow the scene's keys, which rarely move.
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
  i.gradingStops = _toneStops;
  i.shadowCast.setAll(0, _shadowCast);
  i.highlightCast.setAll(0, _highlightCast);
  look.passes.grade(i, into);
}

/// The members of BufferPost that shape the brightness of a grey with their
/// counts of floats, and the floats as [lookGrade] last saw them.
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
// alloc: once
final _shadowCast = Float64List(3), _highlightCast = Float64List(3);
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
  final p = framePostOfExe(post, f.index.members[13]!, 1, features);
  castOf(p, darkGrey, _shadowCast, displayValues: false);
  castOf(p, brightGrey, _highlightCast, displayValues: false);
  return middleGreyStops(p, displayValues: false);
}

void _fill(BuildFrame f, LookInputs i, int frame) {
  final source = f.source;
  i
    ..begin(
      f.context,
      frame: frame,
      scene: source is SceneFileSource
          ? (source as SceneFileSource).scene
          : null,
      camera: f.cameraState,
      step: source.step,
    )
    ..displayValues = false
    ..extendedRange = f.prefs.extendedRange
    ..[FrameInput.sceneColour] = PostDraws.tex(TargetNames.hdr)
    ..[FrameInput.depth] = PostDraws.tex(TargetNames.depth)
    ..[FrameInput.linearDepth] = PostDraws.tex(TargetNames.linearDepth)
    ..[FrameInput.glowMask] = PostDraws.tex(f.glowMask);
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
  final inputs = LookInputs();
  _fill(f, inputs, 0);
  look.passes.beforePost(inputs);
  final graded = PostDraws(f).target(
    'postColor',
    c.width,
    c.height,
    TargetNames.colour(extended: f.prefs.extendedRange),
  );
  look.passes.grade(
    inputs,
    c.renderPass('postColor', [PostDraws.cleared(graded, srgb: true)]),
  );
  return c.passes.sublist(at);
}
