import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_render/prismarine_render.dart';

/// `--plan-replay=<dir> --slice=<slice>`: runs a frame plan (either
/// builder's, from mcsm_game's `route_plan`) in
/// `<dir>/plan.json` (blobs in `<dir>/blob/`) on this GPU and writes every
/// target's first mip and layer as stored to `<dir>/ours/<target>.bin`, for
/// checking the S2 frame's GPU side pass by pass against the exe's targets
/// (the research tool replay_plan.py builds a plan from an oracle
/// capture). With `MCSM_PULLED=<cooked dir>` the G-buffer pass is drawn
/// in pulled form and the targets go to `<dir>/ours_pulled/`.
Future<void> runPlanReplay(
  String dir,
  String slice, {
  required void Function(String) log,
}) {
  // S1's programs are cooked into the slice's `cooked/` (plan_maker.dart).
  final index =
      ShaderIndex.load(slice) ??
      ShaderIndex.load('$slice/cooked') ??
      (throw StateError('$slice has no shaders/'));
  final runner = FrameRunner(Assets(slice, index), sliceShaders);
  // MCSM_PULLED=<cooked dir>: the G-buffer pass in our renderer's pulled
  // form (the own-renderer design, R0), its targets to `ours_pulled/`
  // (`off`, as the player reads it: the plan's records).
  final cooked = switch (Platform.environment['MCSM_PULLED']) {
    'off' => null,
    final c => c,
  };
  if (cooked != null) runner.pulled = pulledFrom(cooked);
  return replayPlan(
    dir,
    runner,
    format: planFormat,
    out: cooked == null ? 'ours' : 'ours_pulled',
    log: log,
  );
}
