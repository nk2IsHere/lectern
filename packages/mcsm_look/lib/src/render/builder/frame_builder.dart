import 'package:prismarine_frame/prismarine_frame.dart';

import '../constant_block.dart' show RenderPrefs;
import '../frame_source.dart';
import 'effect_passes.dart';
import 'look_passes.dart';

/// A frame's passes in one exe's order, with its own state (the one-builder
/// spec's C1): [EffectPasses], Minecraft2.exe's groups (collect, skinning,
/// shadows, G-buffer, lighting, main, post, UI), or [LookPasses],
/// GameApp.exe's (the shadow atlas and occlusion, the forward main pass,
/// the display chain, outlines, render textures, stage duplicates, each UI
/// scene laid over the frame). Below them the frame context, its kept
/// slots, the pulled path and the runner are one.
abstract class PassSet {
  PassSet({this.width = 1280, this.height = 720});

  /// The 3D view's size.
  int width, height;

  /// The run's own render settings, over the game's prefs.
  RenderPrefs prefs = const RenderPrefs();

  /// Whether the runner has our own programs (the app's program set: a
  /// release build's; a debug build runs Flutter's own engine, which
  /// cannot parse them). Without them a render scale keeps the view's size.
  bool ownPrograms = true;

  /// What the last built frame could not build as the exe does.
  Iterable<String> get warnings;

  /// The plan for [source]'s current frame, or null when nothing shows.
  FramePlan? build(FrameSource source);
}

/// The one frame builder: a frame source's frame through its season's pass
/// set ([passes]).
class FrameBuilder {
  FrameBuilder(this.passes);
  final PassSet passes;

  /// [passes] as Minecraft2.exe's, or as GameApp.exe's.
  EffectPasses get effects => passes as EffectPasses;
  LookPasses get look => passes as LookPasses;

  int get width => passes.width;
  set width(int w) => passes.width = w;
  int get height => passes.height;
  set height(int h) => passes.height = h;
  RenderPrefs get prefs => passes.prefs;
  set prefs(RenderPrefs p) => passes.prefs = p;
  Iterable<String> get warnings => passes.warnings;

  /// The plan for [source]'s current frame, or null when nothing shows.
  FramePlan? build(FrameSource source) => passes.build(source);
}
