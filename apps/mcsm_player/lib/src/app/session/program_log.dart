// MCSM_FRAME_LOG runs with MCSM_FRAME_LOG_PROGRAMS=1: the programs that
// each recorded draw and dispatch of the run took, the cooked forms of the
// pulled draws apart, with the reasons of the mesh draws of pulled passes
// that took their own programs. Every renderer of the process adds to one
// tally, written to `<MCSM_FRAME_LOG>.programs.json` every 600 frames and
// when a renderer closes.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_render/prismarine_render.dart';

// alloc-cold: diagnostic runs only (MCSM_FRAME_LOG_PROGRAMS).
final class ProgramLog {
  ProgramLog._(this._path);

  /// The process's log, when MCSM_FRAME_LOG names a file and
  /// MCSM_FRAME_LOG_PROGRAMS is 1. It is null otherwise.
  static final ProgramLog? shared = switch (Platform.environment) {
    {'MCSM_FRAME_LOG': final String path, 'MCSM_FRAME_LOG_PROGRAMS': '1'}
        when path.isNotEmpty =>
      ProgramLog._('$path.programs.json'),
    _ => null,
  };

  final String _path;
  final _tally = ProgramTally();

  /// Counts the draws that [runner] records from now on.
  void watch(FrameRunner runner) => runner.onProgram = _tally.draw;

  /// Counts a frame of [plan] that a runner records.
  void frame(FramePlan plan) {
    _tally.frame(plan);
    if (_tally.frames % 600 == 0) write();
  }

  /// Writes the tally so far.
  void write() =>
      File(_path).writeAsStringSync(jsonEncode(_tally.toJson()), flush: true);
}
