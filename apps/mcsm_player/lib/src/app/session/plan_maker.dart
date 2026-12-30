import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show TracedExe, sliceEngine;
import 'package:prismarine_frame/prismarine_frame.dart';

import 'frame_plan_maker.dart';
import 'look_plan_maker.dart';

/// One frame's build: its plan (null when no camera shows), the draws of
/// agents new to it for the runner to make ready first, the builder's
/// warnings and CPU time per pass group.
final class BuiltPlan {
  const BuiltPlan(
    this.plan, {
    this.potential = const [],
    this.warnings = const [],
    this.timings = const {},
    this.message,
    this.lookEntry,
  });
  final FramePlan? plan;

  /// The build isolate's message the plan came in (PlanMessage.index):
  /// once the UI ran it, its writer may free blocks only earlier plans
  /// named. Null for a plan made on the UI.
  final int? message;
  final List<DrawPlan> potential;
  final List<String> warnings;
  final Map<String, double> timings;

  /// The entry of the look's files whose values the frame has
  /// (FrameLookPasses.entry).
  final String? lookEntry;
}

/// A listing's next draws to make ready, whether the scene is listed whole,
/// and, once it is, the compute shaders its frames pick by its keys
/// (SceneWarm.takeComputes).
typedef AheadChunk = (List<DrawPlan>, bool, List<String>);

/// What the render host builds its plans with ([PlanKind]), on the same
/// runner.
abstract interface class PlanMaker {
  /// The replica's current frame (FramePlanMaker.make).
  BuiltPlan make(double step, double? aspect, [(int, int)? window]);

  /// What every agent of [scene] could draw (FramePlanMaker.sceneDraws),
  /// listed until [budgetMs] has passed when given. Returns the draws and
  /// whether the listing is done.
  (List<DrawPlan>, bool) sceneDraws(String scene, {double? budgetMs});

  /// The next of [scene]'s draws to make ready (FramePlanMaker.warmNext).
  AheadChunk warmNext(String scene, double budgetMs);

  /// Drops [scene]'s listing ahead of its open (FramePlanMaker.forgetAhead).
  void forgetAhead(String scene);

  /// Counts [scene]'s agents as seen, so frames list no draws of theirs to
  /// make ready (a background warm-up lists them).
  void markSeen(String scene);

  /// Runs the first-frame reads of [scene]'s hidden agents at its switch
  /// (FramePlanMaker.readHidden). Returns a log line, or null when none ran.
  String? readHidden(String scene);

  /// The run's own render settings anew.
  set prefs(RenderPrefs prefs);

  /// The agents that the screens of play draw in the renderer's place
  /// (RuntimeFrameSource.hostHidden), such as the in-world QTE prompts in
  /// a pad's style other than Xbox's.
  set hostHidden(Set<String> agents);

  /// The offset and the easing of the drawn camera that a mod asks for, null
  /// for the game's own camera.
  set cameraShift(CameraShift? shift);
}

/// The builder a slice's graphics data asks for, chosen once per slice.
enum PlanKind {
  /// The exe's passes over the slice's effect shaders (`shaders/`):
  /// FramePlanMaker. Its frames hold the game's cursor, as the exe draws it,
  /// and its plans carry state from frame to frame (kept draws, warm
  /// scenes), so a capture builds every frame.
  exePasses(drawsCursor: true, everyFrame: true),

  /// The Telltale effects over the app's programs and the slice's cooked
  /// scenes (`mcsm cook <slice> --programs`: `cooked/`): LookPlanMaker. Its
  /// frames hold the game's cursor too, and a capture builds only its shots.
  ttEffects(drawsCursor: true, everyFrame: false);

  const PlanKind({required this.drawsCursor, required this.everyFrame});
  final bool drawsCursor;
  final bool everyFrame;

  /// [slice]'s builder by the traced exe of its manifest's season: a season
  /// on Minecraft2.exe draws with the exe's passes.
  static PlanKind of(String slice) =>
      sliceEngine(slice) == TracedExe.minecraft2 ? exePasses : ttEffects;

  /// The shaders the runner draws [slice] with; null when it has none. The
  /// Telltale effects' programs are all the app's.
  ShaderIndex? shadersOf(String slice) => switch (this) {
    exePasses => ShaderIndex.load(slice),
    ttEffects => ShaderIndex.empty(OverlaySource(slice).at('shaders')),
  };

  /// What the slice lacks when [shadersOf] finds nothing.
  String get missing => switch (this) {
    exePasses => 'effect shaders',
    ttEffects => 'shaders',
  };

  /// A plan maker over [view] on this isolate.
  Future<PlanMaker> open(
    GameView view,
    String slice, {
    RenderPrefs prefs = const RenderPrefs(),
    void Function(String)? log,
  }) async => switch (this) {
    exePasses => () {
      final index = shadersOf(slice);
      if (index == null) throw StateError('$slice has no $missing');
      // The rigs' material props, read ahead: the first scene's warm-up
      // needs them.
      return FramePlanMaker(view, index, prefs: prefs)
        ..passes.assets.warmRigs();
    }(),
    ttEffects => (await LookPlanMaker.open(
      view,
      slice,
      log: log,
    ))..prefs = prefs,
  };
}
