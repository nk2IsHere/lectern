import 'package:mcsm_look/mcsm_look.dart';

/// One frame's build: its plan (null when no camera shows), the draws of
/// agents new to it for the runner to make ready first, the builder's
/// warnings and CPU time per pass group.
final class BuiltPlan {
  const BuiltPlan(
    this.plan, {
    this.potential = const [],
    this.warnings = const [],
    this.timings = const {},
  });
  final FramePlan? plan;
  final List<DrawPlan> potential;
  final List<String> warnings;
  final Map<String, double> timings;
}

/// What the render host builds its plans with: the exe passes' builder
/// (FramePlanMaker, S2's slices) or the Telltale effects' (TtPlanMaker,
/// S1's), on the same runner.
abstract interface class PlanMaker {
  /// The replica's current frame (FramePlanMaker.make).
  BuiltPlan make(double step, double? aspect, [(int, int)? window]);

  /// What every agent of [scene] could draw (FramePlanMaker.sceneDraws).
  List<DrawPlan> sceneDraws(String scene);

  /// The next of [scene]'s draws to make ready (FramePlanMaker.warmNext).
  (List<DrawPlan>, bool) warmNext(String scene, double budgetMs);

  /// The run's own render settings anew.
  set prefs(RenderPrefs prefs);
}
