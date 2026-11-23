// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_stalls.dart';
import 'package:prismarine_debug/prismarine_debug.dart';

/// The acceptance stretches (spec "Budgets").
const profileWindows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
  ('all', 0.0, 1e9),
];

/// Opens the recorder of `--profile` in [dir], summed over [profileWindows].
/// It receives the first-use pipeline compiles of flutter_scene P5 as
/// `load.pipe.build` for registered shaders and `load.pipe.draw` for a first
/// draw with a new pass state, each logged with the place where the pipeline
/// was built.
FrameProfiler openProfiler(String dir) {
  final p = FrameProfiler(dir, windows: profileWindows);
  PipelineStalls.track = true;
  PipelineStalls.onStall = p.stall;
  return p;
}

/// Closes [p], which [openProfiler] opened.
Future<void> closeProfiler(FrameProfiler p) {
  PipelineStalls.onStall = null;
  return p.close();
}
