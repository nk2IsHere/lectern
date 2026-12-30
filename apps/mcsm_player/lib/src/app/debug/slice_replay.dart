import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show replacedTextures;
import 'package:prismarine_debug/prismarine_debug.dart';
import 'package:prismarine_render/prismarine_render.dart';

import '../session/plan_maker.dart';
import '../session/program_log.dart';

/// `--plan-replay=<dir> --slice=<slice>`: runs a frame plan (either
/// builder's, from mcsm_game's `route_plan`) in
/// `<dir>/plan.json` (blobs in `<dir>/blob/`) on this GPU and writes every
/// target's first mip and layer as stored to `<dir>/ours/<target>.bin`, for
/// checking the S2 frame's GPU side pass by pass against the exe's targets
/// (the research tool replay_plan.py builds a plan from an oracle
/// capture). The layout's passes are drawn in pulled form from the slice's
/// own cook, as the player draws them, and the targets go to
/// `<dir>/ours_pulled/`; a slice without a cook draws the plan's records
/// into `<dir>/ours/`.
Future<void> runPlanReplay(
  String dir,
  String slice, {
  required void Function(String) log,
}) async {
  // Our own programs, which both seasons' plans draw some parts with, as
  // the render host loads them.
  if (FramePrograms.loaded == null) {
    await FramePrograms.load(rootBundle.load, rootBundle.loadString);
  }
  // S2's plain programs are in the slice's `shaders/`, S1's are the app's.
  final kind = PlanKind.of(slice);
  final index =
      kind.shadersOf(slice) ?? (throw StateError('$slice has no shaders/'));
  final runner = FrameRunner(
    Assets(slice, index, library: sliceLibraryShaders(slice)),
    sliceShaders,
  );
  final cooked = slicePulledSource(slice);
  // An S1 slice draws its pulled passes with S1's layout.
  if (cooked != null) {
    final replaced = replacedTextures(slice);
    runner.pulled = kind == PlanKind.ttEffects
        ? ttPulledFrom(
            withLentMeshes(cooked, await prepareLentMeshes(slice, log: print)),
            replaced: replaced,
          )
        : pulledFrom(cooked, replaced: replaced);
  }
  ProgramLog.shared?.watch(runner);
  // MCSM_REPLAY_PARTS=<pass>,…: the GPU time of the parts of the frame that
  // start at those passes, logged for the last frame.
  final parts = Platform.environment['MCSM_REPLAY_PARTS'];
  if (parts != null) runner.timedParts = parts.split(',');
  try {
    return await replayPlan(
      dir,
      runner,
      format: planFormat,
      out: cooked == null ? 'ours' : 'ours_pulled',
      log: log,
    );
  } finally {
    ProgramLog.shared?.write();
    if (parts != null) {
      final ms = [
        for (var i = 0; i <= runner.timedParts.length; i++)
          runner.lastPartGpuMs[i].toStringAsFixed(3),
      ];
      log('plan replay: GPU ms of the parts before $parts and from each: $ms');
    }
  }
}
