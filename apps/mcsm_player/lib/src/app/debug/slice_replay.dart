import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;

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
/// capture). With `MCSM_PULLED=<cooked dir>` the layout's passes (S2's
/// G-buffer; S1's mesh passes, its dir `cooked/pulled`) are drawn in pulled
/// form and the targets go to `<dir>/ours_pulled/`.
Future<void> runPlanReplay(
  String dir,
  String slice, {
  required void Function(String) log,
}) async {
  // Our own programs, which both seasons' plans draw some parts with, as
  // the render host loads them (not in a debug build, whose engine cannot
  // parse them).
  if (FramePrograms.loaded == null && !kDebugMode) {
    await FramePrograms.load(rootBundle.load, rootBundle.loadString);
  }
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
  // An S1 slice (no `shaders/`) draws its pulled passes with S1's layout
  // over its own pulled root (`cooked/pulled`).
  final s1 = !Directory('$slice/shaders').existsSync();
  if (cooked != null) {
    runner.pulled = s1 ? ttPulledFrom(cooked) : pulledFrom(cooked);
  }
  return replayPlan(
    dir,
    runner,
    format: planFormat,
    out: cooked == null ? 'ours' : 'ours_pulled',
    log: log,
  );
}
